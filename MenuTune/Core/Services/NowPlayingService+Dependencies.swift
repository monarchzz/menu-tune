//
//  NowPlayingService+Dependencies.swift
//  MenuTune
//
//  What NowPlayingService does outside itself (scripts, the stream, player
//  notifications) and how long it waits, so tests can substitute fakes and short delays.
//

import Foundation

/// A source of now-playing changes pushed as they happen (`MediaRemoteStream`).
protocol NowPlayingStream: AnyObject {
    /// Called for every state change; `nil` means nothing is playing.
    var onUpdate: (@MainActor (NowPlayingInfo?) -> Void)? { get set }
    /// Called once when the stream is unusable and has stopped retrying.
    var onFailure: (@MainActor () -> Void)? { get set }
    func start()
    func stop()
}

extension MediaRemoteStream: NowPlayingStream {}

extension NowPlayingService {

    /// The side effects the service relies on. `.live` talks to the real players.
    struct Dependencies {
        /// Sends a playback command to a player (queued behind earlier scripts).
        var sendCommand: (PlaybackAction, ScriptablePlayer) -> Void
        /// Reads the current state (polling mode).
        var fetchNowPlayingInfo: () async -> NowPlayingInfo?
        /// Asks Spotify and Apple Music directly, without MediaRemote.
        var fetchFromRunningPlayers: () async -> NowPlayingInfo?
        /// Fetches the artwork of `info`'s track.
        var fetchArtworkData: (NowPlayingInfo) async -> ArtworkFetchResult
        /// Creates the stream; `nil` falls back to polling.
        var makeStream: () -> (any NowPlayingStream)?
        /// Starts watching Spotify and Apple Music for announced changes, calling
        /// `onChange` for each. Returns a function that stops watching.
        var observePlayerActivity: (_ onChange: @escaping () -> Void) -> () -> Void
        var timing = Timing()

        static let live = Dependencies(
            sendCommand: { action, player in ScriptService.shared.execute(action, on: player) },
            fetchNowPlayingInfo: { await NowPlayingProvider.fetchNowPlayingInfo() },
            fetchFromRunningPlayers: { await NowPlayingProvider.fetchFromRunningPlayers() },
            fetchArtworkData: { info in await NowPlayingProvider.fetchArtworkData(for: info) },
            makeStream: { MediaRemoteStream() },
            observePlayerActivity: { onChange in
                let observer = PlayerActivityObserver(onChange: onChange)
                return { observer.invalidate() }
            }
        )
    }

    /// How long the service waits for things.
    struct Timing {
        /// Poll interval while playing.
        var playingPollInterval: Duration = .seconds(2)
        /// Poll intervals while paused and while nothing is playing. Players announce their
        /// changes (see `PlayerActivityObserver`), so slower polls mostly cost browsers
        /// latency.
        var pausedPollInterval: Duration = .seconds(5)
        var idlePollInterval: Duration = .seconds(10)

        /// Delay before re-polling after a playback command, giving the player time to
        /// apply it.
        var commandSettleDelay: Duration = .milliseconds(500)

        /// Players often announce a change several times in a row; read them once.
        var playerActivityDelay: Duration = .milliseconds(250)

        /// How long a play / pause flip of the shown track must last before it is shown.
        /// Long enough to drop single-snapshot blips (e.g. a line without a rate, or a stale
        /// snapshot between two real ones), short enough not to delay a real change
        /// noticeably.
        var playStateSettleDelay: Duration = .milliseconds(300)

        /// How long to wait for the stream to report a command before reconciling.
        /// Track changes get longer: a player may buffer the next track for a few seconds,
        /// and reconciling sooner would briefly show the old track again.
        var trackChangeReconcileDelay: Duration = .seconds(5)
        var playStateReconcileDelay: Duration = .seconds(2)

        /// Wait before re-fetching artwork the player returned for a different track.
        var artworkRetryDelay: Duration = .milliseconds(500)
    }
}
