//
//  NowPlayingInfo.swift
//  MenuTune
//
//  Model representing the current "Now Playing" metadata.
//

import Foundation

/// Represents metadata about the currently playing media.
/// This is a value type that can be safely passed across concurrency boundaries.
struct NowPlayingInfo: Equatable, Sendable {

    // MARK: - Properties

    /// The title of the current track.
    let title: String

    /// The artist of the current track.
    let artist: String

    /// The album name (optional).
    let album: String?

    /// Whether media is currently playing.
    let isPlaying: Bool

    /// The bundle identifier of the source app (e.g., "com.spotify.client").
    let sourceAppBundleID: String?

    /// Total duration of the track in seconds.
    let totalTime: Double

    /// Playback position in seconds at `positionTimestamp`.
    let currentTime: Double

    /// When `currentTime` was sampled.
    let positionTimestamp: Date

    /// Media seconds per wall-clock second; 0 when paused.
    let playbackRate: Double

    // MARK: - Initialization

    nonisolated init(
        title: String,
        artist: String = "",
        album: String? = nil,
        isPlaying: Bool = false,
        sourceAppBundleID: String? = nil,
        totalTime: Double = 0,
        currentTime: Double = 0,
        positionTimestamp: Date? = nil,
        playbackRate: Double? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.sourceAppBundleID = sourceAppBundleID
        self.totalTime = totalTime
        self.currentTime = currentTime
        // Sources that report a live position (AppleScript) sample it "now".
        self.positionTimestamp = positionTimestamp ?? Date()
        let rate = playbackRate ?? 1
        // Some players report a rate of 0 while playing; assume normal speed then.
        self.playbackRate = isPlaying ? (rate > 0 ? rate : 1) : 0
    }

    // MARK: - Track Matching

    /// Whether a player's current track, read separately (e.g. together with its artwork),
    /// is the track this info describes.
    ///
    /// The titles must match, and so must the albums when both sides have one: that tells
    /// apart consecutive tracks with the same title, and artwork belongs to the album
    /// anyway. Artists aren't compared, because players and MediaRemote format several
    /// artists differently ("A, B" vs "A & B"). Case and surrounding whitespace are
    /// ignored, so formatting differences don't cost the artwork.
    nonisolated func isSameTrack(title otherTitle: String, album otherAlbum: String?) -> Bool {
        guard Self.matches(title, otherTitle) else { return false }
        guard let album = Self.nonEmpty(album), let otherAlbum = Self.nonEmpty(otherAlbum) else {
            return true
        }
        return Self.matches(album, otherAlbum)
    }

    private nonisolated static func matches(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(b.trimmingCharacters(in: .whitespacesAndNewlines))
            == .orderedSame
    }

    private nonisolated static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return s
    }
}

// MARK: - Playback Position

/// A playback position that advances on its own: `elapsed` seconds at `timestamp`,
/// moving at `rate` media seconds per second (0 when paused).
///
/// Lets the UI show a live progress bar without polling the player every second.
struct PlaybackPosition: Equatable, Sendable {
    var elapsed: Double
    var timestamp: Date
    var rate: Double

    static let zero = PlaybackPosition(elapsed: 0, timestamp: .distantPast, rate: 0)

    /// The position at `date`, clamped to `0...duration` when the duration is known.
    func value(at date: Date, duration: Double) -> Double {
        let raw = elapsed + max(0, date.timeIntervalSince(timestamp)) * rate
        return duration > 0 ? min(max(0, raw), duration) : max(0, raw)
    }
}

// MARK: - CustomStringConvertible

extension NowPlayingInfo: CustomStringConvertible {
    nonisolated var description: String {
        "NowPlayingInfo(title: \"\(title)\", artist: \"\(artist)\", isPlaying: \(isPlaying))"
    }
}
