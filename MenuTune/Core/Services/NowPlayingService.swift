//
//  NowPlayingService.swift
//  MenuTune
//
//  Centralized now-playing service that owns change detection and publishes state.
//

import AppKit
import Combine
import Foundation

/// Small typed snapshot of now-playing state. Created on MainActor.
struct NowPlayingState {
    let title: String
    let artist: String
    let album: String?
    let isPlaying: Bool
    let sourceAppBundleID: String?
    let artwork: NSImage?
    let totalTime: Double
    /// Self-advancing playback position; use `position.value(at:duration:)` for "now".
    let position: PlaybackPosition

    var playerIcon: PlayerIcon {
        PlayerType.from(bundleID: sourceAppBundleID).icon
    }

    /// The playback position at `date`.
    func currentTime(at date: Date = Date()) -> Double {
        position.value(at: date, duration: totalTime)
    }

    /// Returns a copy with specified fields overridden.
    func copy(
        title: String? = nil,
        artist: String? = nil,
        album: String?? = nil,
        isPlaying: Bool? = nil,
        sourceAppBundleID: String?? = nil,
        artwork: NSImage?? = nil,
        totalTime: Double? = nil,
        position: PlaybackPosition? = nil
    ) -> NowPlayingState {
        NowPlayingState(
            title: title ?? self.title,
            artist: artist ?? self.artist,
            album: album ?? self.album,
            isPlaying: isPlaying ?? self.isPlaying,
            sourceAppBundleID: sourceAppBundleID ?? self.sourceAppBundleID,
            artwork: artwork ?? self.artwork,
            totalTime: totalTime ?? self.totalTime,
            position: position ?? self.position
        )
    }
}

/// Owns now-playing detection and publishes the current state.
///
/// Detection runs in one of two modes:
/// - **Streaming** (preferred): a long-lived `MediaRemoteStream` helper pushes changes.
/// - **Polling** (fallback): when the helper is missing or keeps failing, the service
///   asks `NowPlayingProvider` every 2 s while playing, less often otherwise.
///
/// MediaRemote is private API. Whenever it reports nothing (or, when polling, fails),
/// Spotify and Apple Music are asked directly, so they are still detected if a future
/// macOS hides them from MediaRemote.
@MainActor
final class NowPlayingService {
    static let shared = NowPlayingService()

    private let dependencies: Dependencies
    private var timing: Timing { dependencies.timing }

    /// `dependencies` replaces the scripts, the stream and the delays (tests use fakes).
    init(dependencies: Dependencies = .live) {
        self.dependencies = dependencies
    }

    /// Current state; `nil` means nothing is playing.
    private let subject = CurrentValueSubject<NowPlayingState?, Never>(nil)

    /// Emits the current state, or `nil` when nothing is playing (subscribers should reset).
    var publisher: AnyPublisher<NowPlayingState?, Never> {
        subject.eraseToAnyPublisher()
    }

    // MARK: - Mode

    private enum Mode {
        case stopped
        case streaming(any NowPlayingStream)
        case polling
    }

    private var mode: Mode = .stopped

    var isRunning: Bool {
        if case .stopped = mode { return false }
        return true
    }

    // MARK: - Polling State

    private var pollTask: Task<Void, Never>?

    // MARK: - Player Activity

    /// Stops watching Spotify / Apple Music; set while the service runs.
    private var stopObservingPlayers: (() -> Void)?
    /// Pending re-read of the players after they announced a change (streaming mode).
    private var playerActivityTask: Task<Void, Never>?

    // MARK: - Streaming State

    /// The latest info pushed by the stream: the player's real state.
    private var latestStreamInfo: NowPlayingInfo?

    /// The real state in streaming mode: the stream's latest info or, when MediaRemote
    /// reports nothing, Spotify / Apple Music asked directly.
    private func currentStreamingInfo() async -> NowPlayingInfo? {
        if let latestStreamInfo { return latestStreamInfo }
        return await dependencies.fetchFromRunningPlayers()
    }

    /// After a command in streaming mode, restores the real state if the player never
    /// reported a change (e.g. it ignored the command), so an optimistic state can't stick.
    private var reconcileTask: Task<Void, Never>?
    /// When the pending reconcile fires. A later command never moves it earlier.
    private var reconcileDeadline: ContinuousClock.Instant?
    /// The play state the pending command's optimistic state shows, while that command
    /// waits for the stream; `nil` after Next / Previous (any update ends those).
    private var pendingExpectation: PlayStateExpectation?

    /// Pending publish of a stream update that only flips play / pause.
    private var settleTask: Task<Void, Never>?

    /// How long to wait for the stream to report `action` before reconciling.
    private func reconcileDelay(for action: PlaybackAction) -> Duration {
        switch action {
        case .next, .previous: timing.trackChangeReconcileDelay
        case .togglePlayPause, .seek: timing.playStateReconcileDelay
        }
    }

    // MARK: - Ordering

    // Applying a state suspends while artwork loads, so several updates can overlap
    // (stream events, polls, manual refresh, commands). Each update takes a token; a result
    // is published only if no newer update or optimistic state was published meanwhile.
    private var lastIssuedToken = 0
    private var lastPublishedToken = 0

    /// Artwork of the most recently seen track, reused while the track doesn't change.
    private var artworkCache: CachedArtwork?

    /// Cached artwork older than this is re-fetched by a non-forced refresh.
    private let artworkMaxAge: TimeInterval = 10 * 60

    /// When an update re-fetches artwork the cache already has for the track.
    private enum ArtworkPolicy {
        /// Use the cache.
        case cached
        /// Re-fetch only if the cached artwork is missing or older than `artworkMaxAge`.
        case refreshIfStale
        /// Always re-fetch.
        case force
    }

    // MARK: - Start / Stop

    func start() {
        guard !isRunning else { return }

        stopObservingPlayers = dependencies.observePlayerActivity { [weak self] in
            self?.handlePlayerActivity()
        }

        guard let stream = dependencies.makeStream() else {
            startPollingMode()
            return
        }

        Log.info("Starting NowPlayingService in streaming mode", category: .playback)
        stream.onUpdate = { [weak self] info in
            self?.handleStreamUpdate(info)
        }
        stream.onFailure = { [weak self] in
            Log.warning("Falling back to polling mode", category: .playback)
            self?.startPollingMode()
        }
        mode = .streaming(stream)
        stream.start()
    }

    func stop() {
        if case .streaming(let stream) = mode {
            stream.stop()
        }
        mode = .stopped
        pollTask?.cancel()
        pollTask = nil
        stopObservingPlayers?()
        stopObservingPlayers = nil
        playerActivityTask?.cancel()
        playerActivityTask = nil
        cancelReconcile()
        cancelSettle()
        invalidateInFlightUpdates()
    }

    private func startPollingMode() {
        Log.info("Starting NowPlayingService in polling mode", category: .playback)
        mode = .polling
        startPolling(after: .zero)
    }

    /// (Re)starts the poll loop: first refresh after `delay`, then every poll interval.
    private func startPolling(after delay: Duration) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce(artwork: .cached)
                try? await Task.sleep(for: self.nextPollInterval())
            }
        }
    }

    /// Short while playing; longer while paused or when nothing is playing.
    private func nextPollInterval() -> Duration {
        guard let state = subject.value else { return timing.idlePollInterval }
        return state.isPlaying ? timing.playingPollInterval : timing.pausedPollInterval
    }

    // MARK: - Public API

    /// Sends `action` to the player of the current track, publishes an optimistic state
    /// for it and schedules an authoritative update. Does nothing when nothing is playing
    /// or the source can't be controlled (browsers, other apps).
    func perform(_ action: PlaybackAction) {
        guard let current = subject.value,
            let player = PlayerType.from(bundleID: current.sourceAppBundleID).scriptablePlayer
        else {
            Log.debug(
                "Playback control not supported for \(subject.value?.sourceAppBundleID ?? "no source")",
                category: .playback)
            return
        }

        Log.debug("\(player.displayName): \(action)", category: player.logCategory)
        // Queued in order behind any script already submitted (AppleScriptRunner).
        dependencies.sendCommand(action, player)

        // Results of updates started before the command are now stale.
        invalidateInFlightUpdates()
        cancelSettle()
        let optimistic = Self.optimisticState(for: action, from: current, at: Date())
        subject.send(optimistic)

        switch mode {
        case .streaming:
            // The stream reports the player's change; reconcile in case it never does.
            switch action {
            case .next, .previous:
                pendingExpectation = nil
            case .togglePlayPause, .seek:
                pendingExpectation = PlayStateExpectation(optimistic)
            }
            scheduleReconcile(after: reconcileDelay(for: action))
        case .polling:
            // Rapid commands keep pushing the next poll back instead of piling up tasks.
            startPolling(after: timing.commandSettleDelay)
        case .stopped:
            break
        }
    }

    /// The state to show right after sending `action` while `current` is shown, until
    /// the player reports the real one.
    static func optimisticState(
        for action: PlaybackAction, from current: NowPlayingState, at now: Date
    ) -> NowPlayingState {
        switch action {
        case .togglePlayPause:
            let playing = !current.isPlaying
            return current.copy(
                isPlaying: playing,
                position: PlaybackPosition(
                    elapsed: current.currentTime(at: now), timestamp: now,
                    rate: playing ? 1 : 0)
            )
        case .next, .previous:
            // Keep the current artwork: clearing it would shrink the popover to the
            // fallback size and grow it back once the next track's artwork arrives.
            // The new state is published only after its artwork has loaded.
            return current.copy(
                title: "…", artist: "", album: .some(nil),
                totalTime: 0,
                position: PlaybackPosition(elapsed: 0, timestamp: now, rate: 0)
            )
        case .seek(let seconds):
            return current.copy(
                position: PlaybackPosition(
                    elapsed: seconds, timestamp: now, rate: current.position.rate)
            )
        }
    }

    /// Re-reads the current state. Artwork for the same track is re-fetched only if it is
    /// missing or old, or always when `forceArtwork` is set (e.g. a manual refresh).
    func refresh(forceArtwork: Bool = false) async {
        let policy: ArtworkPolicy = forceArtwork ? .force : .refreshIfStale
        switch mode {
        case .streaming:
            // The stream is already up to date; only the artwork may need a refresh.
            // Skip while a command is pending so its optimistic state isn't overwritten.
            guard reconcileTask == nil else { return }
            let token = issueToken()
            await apply(await currentStreamingInfo(), token: token, artwork: policy)
        case .polling:
            await pollOnce(artwork: policy)
        case .stopped:
            break
        }
    }

    // MARK: - Updates

    /// What to do with a stream update.
    enum StreamUpdateHandling: Equatable {
        /// Publish it now (ending a pending command's wait).
        case apply
        /// Publish it after `playStateSettleDelay`, unless a newer update replaces it.
        case settle
        /// Keep the optimistic state: the update contradicts the pending command, most
        /// likely a snapshot taken before the player applied it. The reconcile still runs,
        /// so if the player really ignored the command, the update is shown then.
        case hold
    }

    /// How to handle stream update `info` while `shown` is published and a command
    /// expecting `pending` waits for the stream (`nil` when none does, or for Next /
    /// Previous, which any update ends).
    static func handling(
        of info: NowPlayingInfo?, shown: NowPlayingState?, pending: PlayStateExpectation?
    ) -> StreamUpdateHandling {
        guard let info else { return .apply }
        if let pending, pending.isContradicted(by: info) { return .hold }
        // Only flips of the track already shown wait; anything else is shown right away.
        if let shown, PlayStateExpectation(shown).isContradicted(by: info) { return .settle }
        return .apply
    }

    private func handleStreamUpdate(_ info: NowPlayingInfo?) {
        Log.debug("Stream update: \(info?.description ?? "nothing playing")", category: .playback)
        latestStreamInfo = info
        cancelSettle()

        switch Self.handling(of: info, shown: subject.value, pending: pendingExpectation) {
        case .hold:
            Log.debug("Keeping the optimistic state until the command settles", category: .playback)
        case .settle:
            // Take the token now: a newer update (or a command) supersedes this one.
            let token = issueToken()
            let delay = timing.playStateSettleDelay
            settleTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard let self, !Task.isCancelled else { return }
                self.settleTask = nil
                await self.apply(
                    await self.currentStreamingInfo(), token: token, artwork: .cached)
            }
        case .apply:
            cancelReconcile()
            // Take the token now so stream events keep their order even if artwork loads
            // slowly.
            let token = issueToken()
            Task {
                await self.apply(await self.currentStreamingInfo(), token: token, artwork: .cached)
            }
        }
    }

    private func cancelSettle() {
        settleTask?.cancel()
        settleTask = nil
    }

    /// Spotify or Apple Music announced a change or quit.
    private func handlePlayerActivity() {
        switch mode {
        case .polling:
            // Poll now instead of waiting for a (possibly backed-off) cycle.
            startPolling(after: timing.playerActivityDelay)
        case .streaming:
            // The stream reports MediaRemote's changes itself. Only when it reports nothing
            // is the shown state read from the players directly, so re-read them.
            guard latestStreamInfo == nil else { return }
            playerActivityTask?.cancel()
            let delay = timing.playerActivityDelay
            playerActivityTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard let self, !Task.isCancelled, case .streaming = self.mode,
                    self.latestStreamInfo == nil
                else { return }
                // The player reported its change; a pending reconcile is no longer needed.
                self.cancelReconcile()
                let token = self.issueToken()
                let info = await self.dependencies.fetchFromRunningPlayers()
                await self.apply(info, token: token, artwork: .cached)
            }
        case .stopped:
            break
        }
    }

    /// Reconciles after `delay`, or later if a pending reconcile is already due later
    /// (e.g. a play/pause right after Next keeps Next's longer wait).
    private func scheduleReconcile(after delay: Duration) {
        var deadline = ContinuousClock.now + delay
        if let pending = reconcileDeadline, pending > deadline {
            deadline = pending
        }
        reconcileTask?.cancel()
        reconcileDeadline = deadline
        reconcileTask = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.reconcileTask = nil
            self.reconcileDeadline = nil
            self.pendingExpectation = nil
            let token = self.issueToken()
            await self.apply(await self.currentStreamingInfo(), token: token, artwork: .cached)
        }
    }

    private func cancelReconcile() {
        reconcileTask?.cancel()
        reconcileTask = nil
        reconcileDeadline = nil
        pendingExpectation = nil
    }

    private func pollOnce(artwork policy: ArtworkPolicy) async {
        let token = issueToken()
        let info = await dependencies.fetchNowPlayingInfo()
        Log.debug("Poll: \(info?.description ?? "nothing playing")", category: .playback)
        guard token > lastPublishedToken else { return }
        await apply(info, token: token, artwork: policy)
    }

    /// Builds the state for `info` (loading artwork if needed) and publishes it, unless a
    /// newer update was published in the meantime.
    private func apply(_ info: NowPlayingInfo?, token: Int, artwork policy: ArtworkPolicy) async {
        guard token > lastPublishedToken else { return }

        guard let info else {
            publish(nil, token: token)
            return
        }

        let key = TrackKey(info)
        let cached = artworkCache?.key == key ? artworkCache : nil
        let artwork: NSImage?

        if let cached, !shouldRefetch(cached, policy: policy) {
            artwork = cached.image
        } else {
            var result = await dependencies.fetchArtworkData(info)
            if case .otherTrack = result {
                // The player and the info disagree on the track (one of them is a moment
                // behind a track change). Give the player a moment, then try once more.
                try? await Task.sleep(for: timing.artworkRetryDelay)
                guard token > lastPublishedToken else { return }
                result = await dependencies.fetchArtworkData(info)
            }
            guard token > lastPublishedToken else { return }

            switch result {
            case .found(let data):
                // A failed re-fetch keeps the artwork we already have for this track.
                artwork = NSImage(data: data) ?? cached?.image
                artworkCache = CachedArtwork(key: key, image: artwork, fetchedAt: Date())
            case .notAvailable:
                artwork = cached?.image
                artworkCache = CachedArtwork(key: key, image: artwork, fetchedAt: Date())
            case .otherTrack:
                // Not cached, so the next update for this track fetches again.
                artwork = cached?.image
            }
        }

        let state = NowPlayingState(
            title: info.title,
            artist: info.artist,
            album: info.album,
            isPlaying: info.isPlaying,
            sourceAppBundleID: info.sourceAppBundleID,
            artwork: artwork,
            totalTime: info.totalTime,
            position: PlaybackPosition(
                elapsed: info.currentTime,
                timestamp: info.positionTimestamp,
                rate: info.playbackRate
            )
        )
        publish(state, token: token)
    }

    private func shouldRefetch(_ cached: CachedArtwork, policy: ArtworkPolicy) -> Bool {
        switch policy {
        case .cached: false
        case .refreshIfStale:
            cached.image == nil || Date().timeIntervalSince(cached.fetchedAt) > artworkMaxAge
        case .force: true
        }
    }

    private func publish(_ state: NowPlayingState?, token: Int) {
        lastPublishedToken = token
        subject.send(state)
    }

    private func issueToken() -> Int {
        lastIssuedToken += 1
        return lastIssuedToken
    }

    /// Makes every update currently in flight drop its result.
    private func invalidateInFlightUpdates() {
        lastPublishedToken = issueToken()
    }

}

/// A track and whether it is playing: what the shown state, or a pending command's
/// optimistic state, says.
struct PlayStateExpectation: Equatable {
    let sourceAppBundleID: String?
    let title: String
    let album: String?
    let isPlaying: Bool

    init(_ state: NowPlayingState) {
        sourceAppBundleID = state.sourceAppBundleID
        title = state.title
        album = state.album
        isPlaying = state.isPlaying
    }

    /// Whether `info` is the same track from the same app, but playing when this expects
    /// it paused or the other way round.
    func isContradicted(by info: NowPlayingInfo) -> Bool {
        info.isPlaying != isPlaying
            && info.sourceAppBundleID == sourceAppBundleID
            && info.isSameTrack(title: title, album: album)
    }
}

/// Identity of a track, used to decide whether cached artwork still applies.
private struct TrackKey: Equatable {
    let title: String
    let artist: String
    let album: String?
    let sourceAppBundleID: String?

    init(_ info: NowPlayingInfo) {
        title = info.title
        artist = info.artist
        album = info.album
        sourceAppBundleID = info.sourceAppBundleID
    }
}

/// Artwork fetched for a track.
private struct CachedArtwork {
    let key: TrackKey
    let image: NSImage?
    let fetchedAt: Date
}
