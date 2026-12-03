//
//  StreamUpdateHandlingTests.swift
//  MenuTuneTests
//
//  How NowPlayingService treats a stream update while a command is pending and when an
//  update only flips play / pause. Only the pure decision is tested.
//

import Foundation
import Testing

@testable import Menu_Tune

struct StreamUpdateHandlingTests {

    private let spotify = "com.spotify.client"
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func state(
        _ title: String = "Song", album: String? = "Album", isPlaying: Bool,
        source: String? = "com.spotify.client"
    ) -> NowPlayingState {
        NowPlayingState(
            title: title, artist: "Artist", album: album, isPlaying: isPlaying,
            sourceAppBundleID: source, artwork: nil, totalTime: 200,
            position: PlaybackPosition(elapsed: 30, timestamp: now, rate: isPlaying ? 1 : 0))
    }

    private func info(
        _ title: String = "Song", album: String? = "Album", isPlaying: Bool,
        source: String? = "com.spotify.client"
    ) -> NowPlayingInfo {
        NowPlayingInfo(
            title: title, artist: "Artist", album: album, isPlaying: isPlaying,
            sourceAppBundleID: source, totalTime: 200, currentTime: 31, positionTimestamp: now)
    }

    /// The shown state and pending expectation right after play/pause turned `wasPlaying`
    /// into its opposite.
    private func afterToggle(wasPlaying: Bool) -> (NowPlayingState, PlayStateExpectation) {
        let optimistic = NowPlayingService.optimisticState(
            for: .togglePlayPause, from: state(isPlaying: wasPlaying), at: now)
        return (optimistic, PlayStateExpectation(optimistic))
    }

    // MARK: - Pending command

    @Test(arguments: [true, false])
    func staleSnapshotOfTheSameTrackKeepsTheOptimisticState(wasPlaying: Bool) {
        let (shown, pending) = afterToggle(wasPlaying: wasPlaying)
        let stale = info(isPlaying: wasPlaying)
        #expect(NowPlayingService.handling(of: stale, shown: shown, pending: pending) == .hold)
    }

    @Test(arguments: [true, false])
    func updateThatAgreesWithTheCommandIsApplied(wasPlaying: Bool) {
        let (shown, pending) = afterToggle(wasPlaying: wasPlaying)
        let confirmed = info(isPlaying: !wasPlaying)
        #expect(NowPlayingService.handling(of: confirmed, shown: shown, pending: pending) == .apply)
    }

    @Test func otherTrackEndsThePendingCommand() {
        let (shown, pending) = afterToggle(wasPlaying: true)
        let other = info("Other Song", album: "Other Album", isPlaying: true)
        #expect(NowPlayingService.handling(of: other, shown: shown, pending: pending) == .apply)
    }

    @Test func otherAppEndsThePendingCommand() {
        let (shown, pending) = afterToggle(wasPlaying: true)
        let browser = info(isPlaying: true, source: "com.google.Chrome")
        #expect(NowPlayingService.handling(of: browser, shown: shown, pending: pending) == .apply)
    }

    @Test func nothingPlayingEndsThePendingCommand() {
        let (shown, pending) = afterToggle(wasPlaying: true)
        #expect(NowPlayingService.handling(of: nil, shown: shown, pending: pending) == .apply)
    }

    @Test func trackMatchingIgnoresCaseAndWhitespace() {
        let (shown, pending) = afterToggle(wasPlaying: true)
        let stale = info(" song ", album: "ALBUM", isPlaying: true)
        #expect(NowPlayingService.handling(of: stale, shown: shown, pending: pending) == .hold)
    }

    @Test(arguments: [PlaybackAction.next, .previous])
    func trackChangeAppliesAnyUpdate(action: PlaybackAction) {
        // Next / Previous wait without an expectation, and the placeholder they show
        // matches no real track, so even the old track is shown again (as before).
        let placeholder = NowPlayingService.optimisticState(
            for: action, from: state(isPlaying: true), at: now)
        for update in [info(isPlaying: true), info(isPlaying: false), info("Next", isPlaying: true)]
        {
            #expect(NowPlayingService.handling(of: update, shown: placeholder, pending: nil) == .apply)
        }
    }

    @Test func seekHoldsAContradictingPlayState() {
        let optimistic = NowPlayingService.optimisticState(
            for: .seek(seconds: 100), from: state(isPlaying: true), at: now)
        let pending = PlayStateExpectation(optimistic)
        #expect(
            NowPlayingService.handling(of: info(isPlaying: false), shown: optimistic, pending: pending)
                == .hold)
        #expect(
            NowPlayingService.handling(of: info(isPlaying: true), shown: optimistic, pending: pending)
                == .apply)
    }

    // MARK: - Settling play / pause flips

    @Test(arguments: [true, false])
    func playStateFlipOfTheShownTrackSettles(isPlaying: Bool) {
        let shown = state(isPlaying: isPlaying)
        let flipped = info(isPlaying: !isPlaying)
        #expect(NowPlayingService.handling(of: flipped, shown: shown, pending: nil) == .settle)
    }

    @Test func unchangedPlayStateIsAppliedRightAway() {
        // E.g. a new position, or the update that reverts a blip that was settling.
        let shown = state(isPlaying: true)
        #expect(NowPlayingService.handling(of: info(isPlaying: true), shown: shown, pending: nil) == .apply)
    }

    @Test func otherTrackOrAppIsAppliedRightAway() {
        let shown = state(isPlaying: true)
        let otherTrack = info("Other Song", isPlaying: false)
        let otherApp = info(isPlaying: false, source: "com.apple.Music")
        #expect(NowPlayingService.handling(of: otherTrack, shown: shown, pending: nil) == .apply)
        #expect(NowPlayingService.handling(of: otherApp, shown: shown, pending: nil) == .apply)
    }

    @Test func firstUpdateAndNothingPlayingAreAppliedRightAway() {
        #expect(NowPlayingService.handling(of: info(isPlaying: true), shown: nil, pending: nil) == .apply)
        #expect(NowPlayingService.handling(of: nil, shown: state(isPlaying: true), pending: nil) == .apply)
    }

    @Test func browserSnapshotWithoutARateSettles() throws {
        // Chrome sometimes writes lines without duration / elapsed / rate; a missing rate
        // reads as paused.
        let shown = state(isPlaying: true, source: "com.google.Chrome")
        let line = #"{"bundleID":"com.google.Chrome","title":"Song","artist":"Artist","album":"Album"}"#
        let partial = try #require(MediaRemotePayload.decode(line)?.nowPlayingInfo)
        #expect(!partial.isPlaying)
        #expect(NowPlayingService.handling(of: partial, shown: shown, pending: nil) == .settle)
    }
}
