//
//  PreferencesModel.swift
//  MenuTune
//
//  Model for storing user preferences with @AppStorage persistence.
//

import Combine
import ServiceManagement
import SwiftUI

// MARK: - Enums

enum MenuBarFontWeight: String, CaseIterable, Identifiable {
    case light, regular, medium, semibold, bold

    var id: String { rawValue }

    var weight: Font.Weight {
        switch self {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    var nsWeight: NSFont.Weight {
        switch self {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

/// A separator the user can pick between Artist and Title. `value` is what's stored in
/// the `customSeparator` default and drawn in the menu bar; `label` is what the picker
/// shows, since leading/trailing spaces (and a separator made only of spaces) are
/// invisible in a picker row.
struct SeparatorOption: Hashable, Identifiable {
    let value: String
    let label: String

    var id: String { value }

    /// Every built-in separator, in picker order. The values must never change: they're
    /// the strings existing users have stored.
    static let all: [SeparatorOption] = [
        SeparatorOption(value: " - ", label: "Hyphen ( - )"),
        SeparatorOption(value: " · ", label: "Middle Dot ( · )"),
        SeparatorOption(value: " | ", label: "Vertical Bar ( | )"),
        SeparatorOption(value: " / ", label: "Slash ( / )"),
        SeparatorOption(value: "  ", label: "Two Spaces"),
    ]

    static let defaultValue = all[0].value

    /// The picker's options: `all`, plus `current` if it's a value set outside the picker
    /// (so the picker shows it instead of a blank selection).
    static func options(including current: String) -> [SeparatorOption] {
        if all.contains(where: { $0.value == current }) {
            return all
        }
        return all + [SeparatorOption(value: current, label: "Custom (“\(current)”)")]
    }
}

// MARK: - Preferences Model

/// Observable model for user preferences, backed by UserDefaults.
@MainActor
final class PreferencesModel: ObservableObject {

    // MARK: - Status Bar Display Settings

    /// Show the player app icon in the status bar.
    @AppStorage("showAppIcon") var showAppIcon: Bool = true

    /// Show a music note (♫) when playing.
    @AppStorage("showMusicIcon") var showMusicIcon: Bool = true

    /// Show the artist name in the status bar.
    @AppStorage("showArtist") var showArtist: Bool = true

    /// Show the track title in the status bar.
    @AppStorage("showTitle") var showTitle: Bool = true

    /// Hide the artist name when playback is paused.
    @AppStorage("hideArtistWhenPaused") var hideArtistWhenPaused: Bool = false

    /// Hide the track title when playback is paused.
    @AppStorage("hideTitleWhenPaused") var hideTitleWhenPaused: Bool = false

    /// Use a compact view (smaller padding/layout).
    @AppStorage("compactView") var compactView: Bool = false

    /// Font weight for the menu bar text (Normal Mode).
    @AppStorage("fontWeightNormal") var fontWeightNormal: MenuBarFontWeight = .medium

    /// Font weight for the top line (Artist) in compact view.
    @AppStorage("fontWeightCompactTop") var fontWeightCompactTop: MenuBarFontWeight = .medium

    /// Font weight for the bottom line (Title) in compact view.
    @AppStorage("fontWeightCompactBottom") var fontWeightCompactBottom: MenuBarFontWeight = .medium

    /// Maximum width of the whole status item (icon, music note and text), in points.
    @AppStorage("maxStatusItemWidth") var maxStatusItemWidth: Double = 300

    /// Separator between Artist and Title, one of `SeparatorOption.all` (stored as is).
    @AppStorage("customSeparator") var customSeparator: String = SeparatorOption.defaultValue

    // MARK: - Appearance Settings

    /// Blur intensity for the player window background (0.0 - 1.0).
    @AppStorage("blurIntensity") var blurIntensity: Double = 0.5

    /// Hover tint color as Hex string. Empty means `defaultHoverTintColor`.
    @AppStorage("hoverTintColorHex") var hoverTintColorHex: String = ""

    /// Tint used when no (valid) custom color is set.
    static let defaultHoverTintColor = Color.black

    /// The hover tint color, shared by the player window and the color picker.
    var hoverTintColor: Color {
        Color(hex: hoverTintColorHex) ?? Self.defaultHoverTintColor
    }

    /// Opacity for the tint color (0.0 - 1.0).
    @AppStorage("hoverTintOpacity") var hoverTintOpacity: Double = 0.3

    // MARK: - General Settings

    /// Hide the app icon from the Dock.
    @AppStorage("hideDockIcon") var hideDockIcon: Bool = true

    // MARK: - Launch at Login

    /// The login item state from `SMAppService`, refreshed after every change and
    /// whenever the app becomes active (the user may have changed it in System Settings).
    @Published private var launchAtLoginStatus: SMAppService.Status = LaunchAtLogin.status

    /// The last error from turning Launch at Login on or off, shown in Preferences.
    @Published private(set) var launchAtLoginError: String?

    /// Whether the Launch at Login toggle is on. Also on while the registration waits
    /// for the user's approval in System Settings.
    var launchAtLogin: Bool {
        launchAtLoginStatus == .enabled || launchAtLoginNeedsApproval
    }

    /// The app is registered, but the user has to allow it in System Settings › Login Items.
    var launchAtLoginNeedsApproval: Bool {
        launchAtLoginStatus == .requiresApproval
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            launchAtLoginError = nil
        } catch {
            Log.error(
                "Failed to \(enabled ? "enable" : "disable") Launch at Login: \(error)",
                category: .app)
            launchAtLoginError = error.localizedDescription
        }
        // On failure this flips the toggle back to the real state.
        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        let status = LaunchAtLogin.status
        if status != launchAtLoginStatus {
            launchAtLoginStatus = status
        }
    }
}
