//
//  NowPlayingProvider.swift
//  MenuTune
//
//  Provider for system-wide Now Playing info.
//

import AppKit
import Foundation

// MARK: - Now Playing Provider

/// Provider for fetching system-wide now playing info.
/// Uses ScriptService to query MediaRemote, Spotify and Apple Music.
enum NowPlayingProvider {

    // MARK: - Public Methods

    /// Fetches now playing info from the system (polling mode).
    ///
    /// One `osascript` launch asks MediaRemote for the now-playing app and its metadata.
    /// Spotify and Apple Music are then read through their own AppleScript, which reports
    /// the player's live state (the same names the artwork check compares against);
    /// MediaRemote's metadata is the fallback if that fails, e.g. when the Automation
    /// permission was denied. Other sources (browsers, other apps) use MediaRemote's.
    ///
    /// MediaRemote is private API and may stop working on a future macOS. When it fails or
    /// reports nothing, Spotify and Apple Music are asked directly instead.
    /// - Returns: NowPlayingInfo if media is playing, nil otherwise.
    static func fetchNowPlayingInfo() async -> NowPlayingInfo? {
        let snapshot = await ScriptService.shared.fetchMediaRemoteNowPlaying()
        logAvailabilityChange(of: snapshot)

        switch snapshot {
        case .unavailable, .nothingPlaying:
            return await fetchFromRunningPlayers()
        case .app(let bundleID, let info):
            guard let player = ScriptablePlayer(bundleID: bundleID) else { return info }
            return await ScriptService.shared.fetchInfo(from: player) ?? info
        }
    }

    /// Asks Spotify and Apple Music directly, without MediaRemote.
    ///
    /// Only players that are already running are scripted, so this never launches an app
    /// (or asks where a player that isn't installed is). When both have a track, the one
    /// that is playing wins, then the one that is paused; Spotify goes first on a tie.
    static func fetchFromRunningPlayers() async -> NowPlayingInfo? {
        let info = await pickRunningPlayer()
        Log.debug(
            "Asked players directly: \(info.map { "\($0) from \($0.sourceAppBundleID ?? "?")" } ?? "nothing playing")",
            category: .services)
        return info
    }

    private static func pickRunningPlayer() async -> NowPlayingInfo? {
        // `allCases` lists Spotify first.
        var paused: NowPlayingInfo?
        for player in ScriptablePlayer.allCases where isRunning(player.bundleID) {
            guard let info = await ScriptService.shared.fetchInfo(from: player) else { continue }
            if info.isPlaying { return info }
            if paused == nil { paused = info }
        }
        return paused
    }

    /// Fetches artwork for `info`, the track currently shown, as raw Data.
    static func fetchArtworkData(for info: NowPlayingInfo) async -> ArtworkFetchResult {
        let playerType = PlayerType.from(bundleID: info.sourceAppBundleID)
        let result: ArtworkFetchResult
        switch playerType {
        case .spotify:
            result = await ScriptService.shared.fetchArtwork(from: .spotify, for: info)
        case .appleMusic:
            result = await ScriptService.shared.fetchArtwork(from: .appleMusic, for: info)
        case .browser, .generic:
            result = await ScriptService.shared.fetchMediaRemoteArtwork(for: info)
        case .none:
            result = .notAvailable
        }
        Log.debug(
            "Artwork for \"\(info.title)\" from \(playerType): \(result)", category: .services)
        return result
    }

    // MARK: - Private

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Whether the last MediaRemote query worked; `nil` before the first one.
    private static var isMediaRemoteAvailable: Bool?

    /// Logs when MediaRemote stops (or starts again) answering, not on every poll.
    private static func logAvailabilityChange(of snapshot: MediaRemoteSnapshot) {
        let available: Bool
        if case .unavailable = snapshot { available = false } else { available = true }
        guard available != isMediaRemoteAvailable else { return }
        isMediaRemoteAvailable = available
        if available {
            Log.info("MediaRemote query works", category: .services)
        } else {
            Log.warning(
                "MediaRemote query failed; asking Spotify / Apple Music directly",
                category: .services)
        }
    }
}
