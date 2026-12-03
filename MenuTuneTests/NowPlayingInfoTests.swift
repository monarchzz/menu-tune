//
//  NowPlayingInfoTests.swift
//  MenuTuneTests
//

import Foundation
import Testing

@testable import Menu_Tune

struct NowPlayingInfoTests {

    private let info = NowPlayingInfo(title: "Song", artist: "Artist", album: "Album")

    @Test func sameTitleAndAlbumMatch() {
        #expect(info.isSameTrack(title: "Song", album: "Album"))
    }

    @Test func ignoresCaseAndSurroundingWhitespace() {
        #expect(info.isSameTrack(title: "  song\n", album: "ALBUM "))
    }

    @Test func differentTitleDoesNotMatch() {
        #expect(!info.isSameTrack(title: "Other Song", album: "Album"))
        #expect(!info.isSameTrack(title: "", album: "Album"))
    }

    @Test func differentAlbumDoesNotMatch() {
        #expect(!info.isSameTrack(title: "Song", album: "Other Album"))
    }

    @Test(arguments: [nil, "", "   "] as [String?])
    func missingAlbumOnEitherSideMatchesByTitle(album: String?) {
        #expect(info.isSameTrack(title: "Song", album: album))
        let noAlbum = NowPlayingInfo(title: "Song", album: album)
        #expect(noAlbum.isSameTrack(title: "Song", album: "Album"))
        #expect(!noAlbum.isSameTrack(title: "Other", album: "Album"))
    }

    @Test func playingWithRateZeroAssumesNormalSpeed() {
        #expect(NowPlayingInfo(title: "S", isPlaying: true, playbackRate: 0).playbackRate == 1)
        #expect(NowPlayingInfo(title: "S", isPlaying: true).playbackRate == 1)
        #expect(NowPlayingInfo(title: "S", isPlaying: false, playbackRate: 1).playbackRate == 0)
    }
}

struct PlaybackPositionTests {

    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func pausedPositionStaysPut() {
        let position = PlaybackPosition(elapsed: 30, timestamp: start, rate: 0)
        #expect(position.value(at: start.addingTimeInterval(60), duration: 200) == 30)
    }

    @Test func playingPositionAdvancesWithTheRate() {
        let normal = PlaybackPosition(elapsed: 30, timestamp: start, rate: 1)
        #expect(normal.value(at: start.addingTimeInterval(10), duration: 200) == 40)
        let fast = PlaybackPosition(elapsed: 30, timestamp: start, rate: 2)
        #expect(fast.value(at: start.addingTimeInterval(10), duration: 200) == 50)
    }

    @Test func clampsToTheDuration() {
        let position = PlaybackPosition(elapsed: 190, timestamp: start, rate: 1)
        #expect(position.value(at: start.addingTimeInterval(60), duration: 200) == 200)
    }

    @Test func unknownDurationOnlyClampsAtZero() {
        let position = PlaybackPosition(elapsed: 190, timestamp: start, rate: 1)
        #expect(position.value(at: start.addingTimeInterval(60), duration: 0) == 250)
        let negative = PlaybackPosition(elapsed: -5, timestamp: start, rate: 0)
        #expect(negative.value(at: start, duration: 0) == 0)
    }

    @Test func neverRunsBackwardsBeforeTheTimestamp() {
        let position = PlaybackPosition(elapsed: 30, timestamp: start, rate: 1)
        #expect(position.value(at: start.addingTimeInterval(-10), duration: 200) == 30)
    }

    @Test func zeroIsZero() {
        #expect(PlaybackPosition.zero.value(at: Date(), duration: 100) == 0)
    }
}
