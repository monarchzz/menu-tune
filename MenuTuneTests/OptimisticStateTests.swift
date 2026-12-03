//
//  OptimisticStateTests.swift
//  MenuTuneTests
//
//  The state NowPlayingService shows right after a playback command. Only the pure
//  function is tested; `perform(_:)` itself sends the command to a player.
//

import AppKit
import Foundation
import Testing

@testable import Menu_Tune

struct OptimisticStateTests {

    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let artwork = NSImage(size: NSSize(width: 1, height: 1))

    private func state(isPlaying: Bool) -> NowPlayingState {
        NowPlayingState(
            title: "Song", artist: "Artist", album: "Album", isPlaying: isPlaying,
            sourceAppBundleID: "com.spotify.client", artwork: artwork, totalTime: 200,
            position: PlaybackPosition(elapsed: 30, timestamp: start, rate: isPlaying ? 1 : 0))
    }

    @Test func pauseFreezesTheCurrentPosition() {
        let now = start.addingTimeInterval(10)
        let paused = NowPlayingService.optimisticState(
            for: .togglePlayPause, from: state(isPlaying: true), at: now)
        #expect(!paused.isPlaying)
        #expect(paused.position == PlaybackPosition(elapsed: 40, timestamp: now, rate: 0))
        #expect(paused.title == "Song")
    }

    @Test func playStartsAdvancingFromThePausedPosition() {
        let now = start.addingTimeInterval(10)
        let playing = NowPlayingService.optimisticState(
            for: .togglePlayPause, from: state(isPlaying: false), at: now)
        #expect(playing.isPlaying)
        #expect(playing.position == PlaybackPosition(elapsed: 30, timestamp: now, rate: 1))
    }

    @Test(arguments: [PlaybackAction.next, .previous])
    func trackChangeShowsAPlaceholderButKeepsArtworkAndSource(action: PlaybackAction) {
        let now = start.addingTimeInterval(10)
        let changing = NowPlayingService.optimisticState(
            for: action, from: state(isPlaying: true), at: now)
        #expect(changing.title == "…")
        #expect(changing.artist == "")
        #expect(changing.album == nil)
        #expect(changing.totalTime == 0)
        #expect(changing.position == PlaybackPosition(elapsed: 0, timestamp: now, rate: 0))
        #expect(changing.artwork === artwork)
        #expect(changing.sourceAppBundleID == "com.spotify.client")
        #expect(changing.isPlaying)
    }

    @Test func seekKeepsTheRate() {
        let now = start.addingTimeInterval(10)
        let playing = NowPlayingService.optimisticState(
            for: .seek(seconds: 120), from: state(isPlaying: true), at: now)
        #expect(playing.position == PlaybackPosition(elapsed: 120, timestamp: now, rate: 1))

        let paused = NowPlayingService.optimisticState(
            for: .seek(seconds: 5), from: state(isPlaying: false), at: now)
        #expect(paused.position == PlaybackPosition(elapsed: 5, timestamp: now, rate: 0))
        #expect(!paused.isPlaying)
    }
}
