//
//  PlayerScriptingTests.swift
//  MenuTuneTests
//
//  Pure parts of the Spotify / Apple Music scripting. Nothing here runs a script.
//

import Foundation
import Testing

@testable import Menu_Tune

struct TrackInfoParsingTests {

    @Test func parsesSpotifyOutputWithDurationInMilliseconds() throws {
        let output = "Song\tArtist\tAlbum\ttrue\t170912\t12.5"
        let info = try #require(ScriptService.parseTrackInfo(output, from: .spotify))
        #expect(info.title == "Song")
        #expect(info.artist == "Artist")
        #expect(info.album == "Album")
        #expect(info.isPlaying)
        #expect(info.sourceAppBundleID == "com.spotify.client")
        #expect(info.totalTime == 170.912)
        #expect(info.currentTime == 12.5)
    }

    @Test func parsesMusicOutputWithDurationInSeconds() throws {
        let output = "Song\tArtist\tAlbum\tfalse\t170.912002563477\t42.25"
        let info = try #require(ScriptService.parseTrackInfo(output, from: .appleMusic))
        #expect(!info.isPlaying)
        #expect(info.sourceAppBundleID == "com.apple.Music")
        #expect(info.totalTime == 170.912002563477)
        #expect(info.currentTime == 42.25)
    }

    @Test func acceptsDecimalCommas() throws {
        let music = try #require(
            ScriptService.parseTrackInfo("S\tA\tB\ttrue\t170,912002563477\t12,5", from: .appleMusic))
        #expect(music.totalTime == 170.912002563477)
        #expect(music.currentTime == 12.5)

        let spotify = try #require(
            ScriptService.parseTrackInfo("S\tA\tB\ttrue\t200000\t3,25", from: .spotify))
        #expect(spotify.totalTime == 200)
        #expect(spotify.currentTime == 3.25)
    }

    @Test func keepsEmptyFields() throws {
        let info = try #require(ScriptService.parseTrackInfo("Song\t\t\ttrue\t1000\t0", from: .spotify))
        #expect(info.artist == "")
        #expect(info.album == "")
    }

    @Test(arguments: ScriptablePlayer.allCases)
    func unreadableNumbersFallBack(player: ScriptablePlayer) throws {
        let info = try #require(ScriptService.parseTrackInfo("S\tA\tB\ttrue\tmissing value\t?", from: player))
        // An unreadable duration counts as one second, an unreadable position as zero.
        #expect(info.totalTime == 1)
        #expect(info.currentTime == 0)
    }

    @Test func clampsThePositionToTheDuration() throws {
        let info = try #require(ScriptService.parseTrackInfo("S\tA\tB\ttrue\t10\t25", from: .appleMusic))
        #expect(info.currentTime == 10)
    }

    @Test func onlyTrueIsPlaying() throws {
        let info = try #require(ScriptService.parseTrackInfo("S\tA\tB\tTRUE\t10\t1", from: .appleMusic))
        #expect(!info.isPlaying)
    }

    @Test(arguments: ["", "Song", "Song\tArtist\tAlbum\ttrue\t1000"])
    func rejectsEmptyOrShortOutput(output: String) {
        #expect(ScriptService.parseTrackInfo(output, from: .spotify) == nil)
    }
}

struct CommandScriptTests {

    @Test func buildsCommandsForEachPlayer() {
        #expect(
            ScriptService.commandScript(for: .togglePlayPause, on: .spotify)
                == #"tell application "Spotify" to playpause"#)
        #expect(
            ScriptService.commandScript(for: .next, on: .appleMusic)
                == #"tell application "Music" to next track"#)
        #expect(
            ScriptService.commandScript(for: .previous, on: .spotify)
                == #"tell application "Spotify" to previous track"#)
        #expect(
            ScriptService.commandScript(for: .seek(seconds: 42.5), on: .appleMusic)
                == #"tell application "Music" to set player position to 42.5"#)
    }
}

struct PlayerTypeTests {

    @Test func mapsBundleIDs() {
        #expect(PlayerType.from(bundleID: "com.spotify.client") == .spotify)
        #expect(PlayerType.from(bundleID: "com.apple.Music") == .appleMusic)
        #expect(PlayerType.from(bundleID: "com.apple.Safari") == .browser(bundleID: "com.apple.Safari"))
        #expect(PlayerType.from(bundleID: "com.example.App") == .generic(bundleID: "com.example.App"))
        #expect(PlayerType.from(bundleID: "") == .none)
        #expect(PlayerType.from(bundleID: nil) == .none)
    }

    @Test(arguments: ScriptablePlayer.allCases)
    func scriptablePlayersRoundTrip(player: ScriptablePlayer) {
        #expect(ScriptablePlayer(bundleID: player.bundleID) == player)
        let type = PlayerType.from(bundleID: player.bundleID)
        #expect(type.scriptablePlayer == player)
        #expect(type.supportsControl)
    }

    @Test func onlyScriptablePlayersSupportControl() {
        #expect(ScriptablePlayer(bundleID: "com.google.Chrome") == nil)
        #expect(!PlayerType.browser(bundleID: "com.google.Chrome").supportsControl)
        #expect(!PlayerType.generic(bundleID: "com.example.App").supportsControl)
        #expect(!PlayerType.none.supportsControl)
    }

    @Test func iconsAreAssetsForKnownPlayersAndASymbolOtherwise() {
        #expect(PlayerType.spotify.icon == .asset("SpotifyIcon"))
        #expect(PlayerType.appleMusic.icon == .asset("AppleMusicIcon"))
        #expect(PlayerType.browser(bundleID: "com.google.Chrome").icon == .symbol("music.note"))
        #expect(PlayerType.generic(bundleID: "com.example.App").icon == .symbol("music.note"))
        #expect(PlayerType.none.icon == .symbol("music.note"))
    }
}
