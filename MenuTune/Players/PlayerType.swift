//
//  PlayerType.swift
//  MenuTune
//
//  Defines the types of music players and their capabilities.
//

import Foundation

// MARK: - Known Browser Bundle IDs

/// List of known browser bundle identifiers for music playback detection.
enum KnownBrowsers {
    static let bundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",   // Arc
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "app.zen-browser.zen",          // Zen Browser
    ]

    /// Checks if a bundle ID belongs to a known browser.
    static func isBrowser(_ bundleID: String) -> Bool {
        bundleIDs.contains(bundleID)
    }
}

// MARK: - Scriptable Player

/// A player Menu Tune reads and controls through AppleScript.
///
/// The single source of the players' bundle IDs and scripting names.
nonisolated enum ScriptablePlayer: CaseIterable, Sendable {
    case spotify
    case appleMusic

    /// The player matching `bundleID`, if it is a scriptable one.
    init?(bundleID: String) {
        guard let player = Self.allCases.first(where: { $0.bundleID == bundleID }) else {
            return nil
        }
        self = player
    }

    var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .appleMusic: "com.apple.Music"
        }
    }

    /// The name AppleScript addresses the app by (`tell application "…"`).
    var scriptingName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Music"
        }
    }

    /// The name used in logs.
    var displayName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }

    /// Distributed notification the player posts on play, pause and track changes.
    var playbackChangeNotification: Notification.Name {
        switch self {
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        case .appleMusic: Notification.Name("com.apple.Music.playerInfo")
        }
    }

    /// Track durations are reported in milliseconds by Spotify, in seconds by Music.
    var durationUnitsPerSecond: Double {
        switch self {
        case .spotify: 1000
        case .appleMusic: 1
        }
    }
}

extension ScriptablePlayer {
    /// The log category for this player's commands.
    var logCategory: LogCategory {
        switch self {
        case .spotify: .spotify
        case .appleMusic: .appleMusic
        }
    }
}

// MARK: - Player Icon

/// A player's icon: an image asset for the players Menu Tune knows, an SF Symbol otherwise.
enum PlayerIcon: Equatable, Sendable {
    case asset(String)
    case symbol(String)
}

// MARK: - Player Type

/// Represents the type of music player currently active.
enum PlayerType: Sendable, Equatable {
    case spotify
    case appleMusic
    case browser(bundleID: String)  // Chrome, Safari, Arc, Zen, etc.
    case generic(bundleID: String)  // Any other app
    case none

    // MARK: - Capabilities

    /// Returns true if this player type supports playback controls.
    var supportsControl: Bool {
        scriptablePlayer != nil
    }

    /// The player to script for this type; `nil` for sources that can't be scripted.
    var scriptablePlayer: ScriptablePlayer? {
        switch self {
        case .spotify:
            return .spotify
        case .appleMusic:
            return .appleMusic
        case .browser, .generic, .none:
            return nil
        }
    }

    // MARK: - Icon

    /// The icon shown for this player type.
    var icon: PlayerIcon {
        switch self {
        case .spotify: .asset("SpotifyIcon")
        case .appleMusic: .asset("AppleMusicIcon")
        case .browser, .generic, .none: .symbol("music.note")
        }
    }

    // MARK: - Factory

    /// Creates a PlayerType from a bundle identifier.
    static func from(bundleID: String?) -> PlayerType {
        guard let bundleID = bundleID, !bundleID.isEmpty else {
            return .none
        }

        switch ScriptablePlayer(bundleID: bundleID) {
        case .spotify:
            return .spotify
        case .appleMusic:
            return .appleMusic
        case nil where KnownBrowsers.isBrowser(bundleID):
            return .browser(bundleID: bundleID)
        case nil:
            return .generic(bundleID: bundleID)
        }
    }
}
