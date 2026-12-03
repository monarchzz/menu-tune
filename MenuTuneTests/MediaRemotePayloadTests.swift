//
//  MediaRemotePayloadTests.swift
//  MenuTuneTests
//
//  The JSON written by MediaRemoteStream.js and the polling fallback's one-shot query.
//

import Foundation
import Testing

@testable import Menu_Tune

struct MediaRemotePayloadTests {

    private func info(_ json: String) throws -> NowPlayingInfo? {
        try #require(MediaRemotePayload.decode(json)).nowPlayingInfo
    }

    @Test func decodesAFullSnapshot() throws {
        let json = """
            {"bundleID":"com.spotify.client","title":"Song","artist":"Artist","album":"Album",\
            "duration":256.2,"elapsed":12.5,"timestamp":1764397978.1,"rate":1}
            """
        let info = try #require(try info(json))
        #expect(info.title == "Song")
        #expect(info.artist == "Artist")
        #expect(info.album == "Album")
        #expect(info.sourceAppBundleID == "com.spotify.client")
        #expect(info.isPlaying)
        #expect(info.totalTime == 256.2)
        #expect(info.currentTime == 12.5)
        #expect(info.playbackRate == 1)
        #expect(info.positionTimestamp == Date(timeIntervalSince1970: 1764397978.1))
    }

    @Test func missingFieldsGetDefaults() throws {
        let before = Date()
        let info = try #require(try info(#"{"title":"Only a title"}"#))
        #expect(info.artist == "")
        #expect(info.album == nil)
        #expect(info.sourceAppBundleID == nil)
        #expect(info.totalTime == 0)
        #expect(info.currentTime == 0)
        // No rate: paused.
        #expect(!info.isPlaying)
        #expect(info.playbackRate == 0)
        // No timestamp: sampled "now".
        #expect(info.positionTimestamp >= before)
        #expect(info.positionTimestamp <= Date())
    }

    @Test func emptyStringsBecomeNil() throws {
        let info = try #require(try info(#"{"title":"Song","album":"","bundleID":""}"#))
        #expect(info.album == nil)
        #expect(info.sourceAppBundleID == nil)
    }

    @Test(arguments: [
        #"{"bundleID":"com.spotify.client","title":""}"#,
        #"{"bundleID":"com.spotify.client"}"#,
        #"{}"#,
    ])
    func noTitleMeansNothingPlaying(json: String) throws {
        #expect(try info(json) == nil)
    }

    @Test func rateZeroIsPaused() throws {
        let info = try #require(try info(#"{"title":"Song","elapsed":30,"rate":0}"#))
        #expect(!info.isPlaying)
        #expect(info.playbackRate == 0)
        #expect(info.currentTime == 30)
    }

    @Test func keepsAFasterRate() throws {
        let info = try #require(try info(#"{"title":"Song","rate":2}"#))
        #expect(info.isPlaying)
        #expect(info.playbackRate == 2)
    }

    @Test func ignoresUnknownKeys() throws {
        let info = try #require(try info(#"{"title":"Song","somethingNew":[1,2]}"#))
        #expect(info.title == "Song")
    }

    @Test(arguments: ["", "not json", #"{"title":"#, #"{"title":42}"#])
    func rejectsInvalidJSON(text: String) {
        #expect(MediaRemotePayload.decode(text) == nil)
    }

    // MARK: - Snapshot

    @Test func errorIsUnavailable() throws {
        let payload = try #require(
            MediaRemotePayload.decode(#"{"error":"MRNowPlayingRequest unavailable"}"#))
        #expect(payload.error == "MRNowPlayingRequest unavailable")
        guard case .unavailable = payload.snapshot else {
            Issue.record("expected .unavailable, got \(payload.snapshot)")
            return
        }
    }

    @Test(arguments: [#"{}"#, #"{"bundleID":""}"#, #"{"title":"Song"}"#])
    func noAppIsNothingPlaying(json: String) throws {
        let payload = try #require(MediaRemotePayload.decode(json))
        guard case .nothingPlaying = payload.snapshot else {
            Issue.record("expected .nothingPlaying, got \(payload.snapshot)")
            return
        }
    }

    @Test func appWithoutTitleHasNoInfo() throws {
        let payload = try #require(MediaRemotePayload.decode(#"{"bundleID":"com.apple.Music"}"#))
        guard case .app(let bundleID, let info) = payload.snapshot else {
            Issue.record("expected .app, got \(payload.snapshot)")
            return
        }
        #expect(bundleID == "com.apple.Music")
        #expect(info == nil)
    }

    @Test func appWithTrack() throws {
        let payload = try #require(
            MediaRemotePayload.decode(#"{"bundleID":"com.google.Chrome","title":"Video","rate":1}"#))
        guard case .app(let bundleID, let info) = payload.snapshot else {
            Issue.record("expected .app, got \(payload.snapshot)")
            return
        }
        #expect(bundleID == "com.google.Chrome")
        #expect(info?.title == "Video")
        #expect(info?.isPlaying == true)
    }
}
