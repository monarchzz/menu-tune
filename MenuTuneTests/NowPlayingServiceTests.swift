//
//  NowPlayingServiceTests.swift
//  MenuTuneTests
//
//  NowPlayingService end to end, through its public surface: update ordering, optimistic
//  states, reconciling after a command, and holding / settling stream updates. Scripts,
//  the stream and player notifications are fakes, and every delay is shortened.
//

import AppKit
import Combine
import Foundation
import Testing

@testable import Menu_Tune

// MARK: - Fakes

/// Suspends callers until opened.
private final class Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    var waiting: Int { waiters.count }

    func wait() async {
        await withCheckedContinuation { self.waiters.append($0) }
    }

    func open() {
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }
}

private final class FakeStream: NowPlayingStream {
    var onUpdate: (@MainActor (NowPlayingInfo?) -> Void)?
    var onFailure: (@MainActor () -> Void)?
    private(set) var isStarted = false

    func start() { isStarted = true }
    func stop() { isStarted = false }

    func send(_ info: NowPlayingInfo?) { onUpdate?(info) }
}

/// Stands in for the players, MediaRemote and the stream. Never runs a script.
private final class FakeWorld {
    /// Commands sent, as "player: action".
    private(set) var commands: [String] = []

    /// What a poll returns (read when the poll starts).
    var polledInfo: NowPlayingInfo?
    /// When set, polls wait for it to open.
    var pollGate: Gate?
    private(set) var pollCount = 0

    /// What asking Spotify / Apple Music directly returns.
    var runningPlayerInfo: NowPlayingInfo?

    /// Artwork fetches for these titles wait for their gate to open.
    var artworkGates: [String: Gate] = [:]
    private(set) var artworkRequests: [String] = []

    /// `nil` makes the service fall back to polling.
    var stream: FakeStream? = FakeStream()
    /// The service's player-activity handler, while it observes.
    private(set) var playerActivityHandler: (() -> Void)?

    func dependencies(timing: NowPlayingService.Timing) -> NowPlayingService.Dependencies {
        NowPlayingService.Dependencies(
            sendCommand: { [unowned self] action, player in
                self.commands.append("\(player.displayName): \(action)")
            },
            fetchNowPlayingInfo: { [unowned self] in
                self.pollCount += 1
                let info = self.polledInfo
                if let gate = self.pollGate { await gate.wait() }
                return info
            },
            fetchFromRunningPlayers: { [unowned self] in self.runningPlayerInfo },
            fetchArtworkData: { [unowned self] info in
                self.artworkRequests.append(info.title)
                if let gate = self.artworkGates[info.title] { await gate.wait() }
                return .notAvailable
            },
            makeStream: { [unowned self] in self.stream },
            observePlayerActivity: { [unowned self] onChange in
                self.playerActivityHandler = onChange
                return { [unowned self] in self.playerActivityHandler = nil }
            },
            timing: timing
        )
    }

    func announcePlayerChange() { playerActivityHandler?() }
}

/// Records everything the service publishes.
private final class Recorder {
    private(set) var states: [NowPlayingState?] = []
    private var subscription: AnyCancellable?

    init(_ service: NowPlayingService) {
        subscription = service.publisher.sink { [unowned self] in self.states.append($0) }
    }

    var latest: NowPlayingState? { states.last ?? nil }
    var titles: [String?] { states.map { $0?.title } }
}

// MARK: - Tests

@Suite(.serialized)
struct NowPlayingServiceTests {

    /// Short stand-ins for the real delays, far enough apart to tell them apart.
    private let timing = NowPlayingService.Timing(
        playingPollInterval: .seconds(60),
        pausedPollInterval: .seconds(60),
        idlePollInterval: .seconds(60),
        commandSettleDelay: .milliseconds(100),
        playerActivityDelay: .milliseconds(20),
        playStateSettleDelay: .milliseconds(150),
        trackChangeReconcileDelay: .milliseconds(900),
        playStateReconcileDelay: .milliseconds(300),
        artworkRetryDelay: .milliseconds(20)
    )

    private let world = FakeWorld()
    private let service: NowPlayingService
    private let recorder: Recorder
    private let clock = ContinuousClock()

    init() {
        service = NowPlayingService(dependencies: world.dependencies(timing: timing))
        recorder = Recorder(service)
    }

    private func info(
        _ title: String = "Song", isPlaying: Bool = true, source: String = "com.spotify.client"
    ) -> NowPlayingInfo {
        NowPlayingInfo(
            title: title, artist: "Artist", album: "Album", isPlaying: isPlaying,
            sourceAppBundleID: source, totalTime: 200, currentTime: 30,
            positionTimestamp: Date())
    }

    /// Waits until `condition` holds, for up to `timeout`.
    private func eventually(
        timeout: Duration = .seconds(3), _ condition: () -> Bool
    ) async -> Bool {
        let deadline = clock.now + timeout
        while !condition() {
            guard clock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return true
    }

    /// Lets pending work run for `duration`.
    private func wait(_ duration: Duration) async {
        try? await Task.sleep(for: duration)
    }

    /// Starts streaming and shows "Song" (playing unless told otherwise).
    private func startStreaming(showing shown: NowPlayingInfo? = nil) async throws {
        service.start()
        let stream = try #require(world.stream)
        #expect(stream.isStarted)
        let shown = shown ?? info()
        stream.send(shown)
        try #require(await eventually { recorder.latest?.title == shown.title })
    }

    private var stream: FakeStream { world.stream! }

    // MARK: - Ordering

    @Test func staleUpdateNeverOverwritesANewerOne() async throws {
        defer { service.stop() }
        try await startStreaming()

        // "Slow" waits on its artwork; "Fast" arrives later and is shown first.
        let slowArtwork = Gate()
        world.artworkGates["Slow"] = slowArtwork
        stream.send(info("Slow"))
        try #require(await eventually { slowArtwork.waiting == 1 })
        stream.send(info("Fast"))
        try #require(await eventually { recorder.latest?.title == "Fast" })

        slowArtwork.open()
        await wait(.milliseconds(50))
        #expect(recorder.latest?.title == "Fast")
        #expect(!recorder.titles.contains("Slow"))
    }

    @Test func commandDropsUpdatesStartedBeforeIt() async throws {
        defer { service.stop() }
        try await startStreaming()

        let slowArtwork = Gate()
        world.artworkGates["Slow"] = slowArtwork
        stream.send(info("Slow"))
        try #require(await eventually { slowArtwork.waiting == 1 })
        // Still "Song" on screen; the command acts on it.
        service.perform(.togglePlayPause)

        slowArtwork.open()
        await wait(.milliseconds(50))
        #expect(recorder.latest?.title == "Song")
        #expect(recorder.latest?.isPlaying == false)
        #expect(!recorder.titles.contains("Slow"))
    }

    @Test func pollingDropsAPollStartedBeforeACommand() async throws {
        defer { service.stop() }
        world.stream = nil
        world.polledInfo = info()
        service.start()
        try #require(await eventually { recorder.latest?.title == "Song" })

        // A poll that read "playing" is still in flight when the user pauses.
        let gate = Gate()
        world.pollGate = gate
        let refresh = Task { await service.refresh() }
        try #require(await eventually { gate.waiting == 1 })
        service.perform(.togglePlayPause)
        #expect(recorder.latest?.isPlaying == false)

        // The player applied the pause; the stale poll finishes first.
        world.pollGate = nil
        world.polledInfo = info(isPlaying: false)
        let pollsBefore = world.pollCount
        gate.open()
        await refresh.value
        #expect(recorder.latest?.isPlaying == false)

        // The re-poll after the command shows the player's state.
        let published = recorder.states.count
        try #require(await eventually { world.pollCount > pollsBefore })
        try #require(await eventually { recorder.states.count > published })
        #expect(recorder.latest?.isPlaying == false)
        #expect(!recorder.states.dropFirst(published - 1).contains { $0?.isPlaying == true })
    }

    // MARK: - Optimistic state

    @Test func performShowsTheOptimisticStateAndSendsTheCommand() async throws {
        defer { service.stop() }
        try await startStreaming()

        service.perform(.togglePlayPause)
        #expect(recorder.latest?.title == "Song")
        #expect(recorder.latest?.isPlaying == false)

        service.perform(.next)
        #expect(recorder.latest?.title == "…")
        #expect(recorder.latest?.artist == "")

        #expect(world.commands == ["Spotify: togglePlayPause", "Spotify: next"])
    }

    @Test func performIgnoresSourcesItCannotControl() async throws {
        defer { service.stop() }
        try await startStreaming(showing: info(source: "com.google.Chrome"))
        let published = recorder.states.count

        service.perform(.togglePlayPause)
        #expect(world.commands.isEmpty)
        #expect(recorder.states.count == published)
    }

    @Test func performDoesNothingWhenNothingIsShown() {
        service.perform(.togglePlayPause)
        #expect(world.commands.isEmpty)
        #expect(recorder.titles == [nil])
    }

    // MARK: - Reconcile

    @Test func playPauseReconcilesAtItsDeadline() async throws {
        defer { service.stop() }
        try await startStreaming()

        // The player ignores the pause; the stream never reports a change.
        let start = clock.now
        service.perform(.togglePlayPause)
        await wait(.milliseconds(50))
        #expect(recorder.latest?.isPlaying == false)

        try #require(await eventually { recorder.latest?.isPlaying == true })
        #expect(clock.now - start >= timing.playStateReconcileDelay)
        #expect(recorder.latest?.title == "Song")
    }

    @Test(arguments: [PlaybackAction.next, .previous])
    func trackChangeWaitsLongerBeforeReconciling(action: PlaybackAction) async throws {
        defer { service.stop() }
        try await startStreaming()

        let start = clock.now
        service.perform(action)
        // Past the play / pause deadline, the placeholder is still shown.
        await wait(timing.playStateReconcileDelay + .milliseconds(150))
        #expect(recorder.latest?.title == "…")

        try #require(await eventually { recorder.latest?.title == "Song" })
        #expect(clock.now - start >= timing.trackChangeReconcileDelay)
    }

    @Test func reconcileShowsWhatThePlayersReportWhenTheStreamHasNothing() async throws {
        defer { service.stop() }
        service.start()
        // MediaRemote reports nothing; Spotify is asked directly.
        world.runningPlayerInfo = info()
        stream.send(nil)
        try #require(await eventually { recorder.latest?.title == "Song" })

        // The player skipped to the next track without announcing it.
        world.runningPlayerInfo = info("Next Song")
        let start = clock.now
        service.perform(.next)
        try #require(await eventually { recorder.latest?.title == "Next Song" })
        #expect(clock.now - start >= timing.trackChangeReconcileDelay)
    }

    @Test func streamUpdateEndsThePendingCommand() async throws {
        defer { service.stop() }
        try await startStreaming()

        service.perform(.togglePlayPause)
        stream.send(info(isPlaying: false))
        try #require(await eventually { recorder.states.count >= 4 })
        let published = recorder.states.count

        // No reconcile follows.
        await wait(timing.playStateReconcileDelay + .milliseconds(100))
        #expect(recorder.states.count == published)
        #expect(recorder.latest?.isPlaying == false)
    }

    @Test func refreshDoesNotOverwriteAPendingCommand() async throws {
        defer { service.stop() }
        try await startStreaming()

        service.perform(.togglePlayPause)
        await service.refresh(forceArtwork: true)
        #expect(recorder.latest?.isPlaying == false)
    }

    @Test func playerAnnouncementEndsThePendingCommand() async throws {
        defer { service.stop() }
        service.start()
        world.runningPlayerInfo = info()
        stream.send(nil)
        try #require(await eventually { recorder.latest?.title == "Song" })

        let start = clock.now
        service.perform(.next)
        world.runningPlayerInfo = info("Next Song")
        world.announcePlayerChange()
        try #require(await eventually { recorder.latest?.title == "Next Song" })
        #expect(clock.now - start < timing.trackChangeReconcileDelay)

        // The reconcile was cancelled: nothing else is published at its deadline.
        let published = recorder.states.count
        await wait(timing.trackChangeReconcileDelay)
        #expect(recorder.states.count == published)
    }

    // MARK: - Newer commands

    @Test func newerCommandReplacesThePendingReconcile() async throws {
        defer { service.stop() }
        try await startStreaming()

        let start = clock.now
        service.perform(.togglePlayPause)
        await wait(.milliseconds(150))
        service.perform(.seek(seconds: 120))
        let seekTime = clock.now

        // The first command's deadline (300 ms) passes without a reconcile; the seek's
        // (450 ms) hasn't come yet.
        await wait(.milliseconds(225))
        #expect(recorder.latest?.position.elapsed == 120)
        #expect(recorder.latest?.isPlaying == false)

        try #require(await eventually { recorder.latest?.isPlaying == true })
        #expect(clock.now - seekTime >= timing.playStateReconcileDelay)
        #expect(clock.now - start >= timing.playStateReconcileDelay + .milliseconds(150))
    }

    @Test func laterCommandNeverMovesTheReconcileEarlier() async throws {
        defer { service.stop() }
        try await startStreaming()

        let start = clock.now
        service.perform(.next)
        service.perform(.togglePlayPause)
        await wait(timing.playStateReconcileDelay + .milliseconds(150))
        #expect(recorder.latest?.title == "…")

        try #require(await eventually { recorder.latest?.title == "Song" })
        #expect(clock.now - start >= timing.trackChangeReconcileDelay)
    }

    @Test func newerCommandReplacesThePendingExpectation() async throws {
        defer { service.stop() }
        try await startStreaming()

        // Pause, then play again: a "paused" snapshot now contradicts the second command.
        service.perform(.togglePlayPause)
        service.perform(.togglePlayPause)
        #expect(recorder.latest?.isPlaying == true)
        stream.send(info(isPlaying: false))
        // Held, not just settling: still not shown after the settle delay.
        await wait(timing.playStateSettleDelay + .milliseconds(50))
        #expect(recorder.latest?.isPlaying == true)

        // A "playing" snapshot confirms it.
        let published = recorder.states.count
        stream.send(info(isPlaying: true))
        try #require(await eventually { recorder.states.count > published })
        #expect(recorder.latest?.isPlaying == true)
    }

    // MARK: - Hold / settle

    @Test func contradictingUpdateIsHeldUntilTheReconcile() async throws {
        defer { service.stop() }
        try await startStreaming()

        let start = clock.now
        service.perform(.togglePlayPause)
        // A snapshot from before the player paused.
        stream.send(info(isPlaying: true))
        await wait(timing.playStateSettleDelay + .milliseconds(50))
        #expect(recorder.latest?.isPlaying == false)

        // The player really ignored the pause: the held update is shown at the deadline.
        try #require(await eventually { recorder.latest?.isPlaying == true })
        #expect(clock.now - start >= timing.playStateReconcileDelay)
    }

    @Test func playStateFlipIsShownAfterItSettles() async throws {
        defer { service.stop() }
        try await startStreaming()

        let start = clock.now
        stream.send(info(isPlaying: false))
        await wait(.milliseconds(50))
        #expect(recorder.latest?.isPlaying == true)

        try #require(await eventually { recorder.latest?.isPlaying == false })
        #expect(clock.now - start >= timing.playStateSettleDelay)
    }

    @Test func blipThatRevertsBeforeSettlingIsNeverShown() async throws {
        defer { service.stop() }
        try await startStreaming()

        stream.send(info(isPlaying: false))
        await wait(.milliseconds(30))
        stream.send(info(isPlaying: true))
        await wait(timing.playStateSettleDelay + .milliseconds(100))
        #expect(!recorder.states.contains { $0?.isPlaying == false })
    }

    @Test func commandCancelsASettlingUpdate() async throws {
        defer { service.stop() }
        try await startStreaming()

        stream.send(info(isPlaying: false))
        service.perform(.next)
        await wait(timing.playStateSettleDelay + .milliseconds(100))
        #expect(recorder.latest?.title == "…")
        #expect(!recorder.states.contains { $0?.isPlaying == false })
    }

    // MARK: - Lifecycle

    @Test func streamFailureFallsBackToPolling() async throws {
        defer { service.stop() }
        world.polledInfo = info("Polled")
        service.start()
        stream.onFailure?()
        try #require(await eventually { recorder.latest?.title == "Polled" })
        #expect(world.pollCount >= 1)
    }

    @Test func stopEndsObservingAndDropsPendingWork() async throws {
        try await startStreaming()
        service.perform(.togglePlayPause)
        let published = recorder.states.count

        service.stop()
        #expect(!stream.isStarted)
        #expect(world.playerActivityHandler == nil)
        #expect(!service.isRunning)
        await wait(timing.playStateReconcileDelay + .milliseconds(100))
        #expect(recorder.states.count == published)
    }
}
