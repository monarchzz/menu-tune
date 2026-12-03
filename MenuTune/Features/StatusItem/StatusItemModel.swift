//
//  StatusItemModel.swift
//  MenuTune
//
//  Model for the status bar item display state.
//

import AppKit
import Combine
import Foundation

// MARK: - Display Options

/// Options controlling what to display in the status bar.
struct StatusItemDisplayOptions {
    let showIcon: Bool
    let showMusicIcon: Bool
    let showText: Bool
    let showArtist: Bool
    let showTitle: Bool
    let maxWidth: CGFloat
}

// MARK: - Status Item Model

/// Observable model for status bar item display state.
@Observable
@MainActor
final class StatusItemModel {

    // MARK: - Observable Properties

    var artist: String = ""
    var title: String = ""
    var isPlaying: Bool = false
    var playerIcon: PlayerIcon = PlayerType.none.icon

    private var cancellables = Set<AnyCancellable>()

    init() {
        // Subscribe to NowPlayingService publisher
        NowPlayingService.shared.publisher
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                // `nil` means nothing is playing: fall back to the idle icon.
                self.artist = state?.artist ?? ""
                self.title = state?.title ?? ""
                self.isPlaying = state?.isPlaying ?? false
                self.playerIcon = state?.playerIcon ?? PlayerType.none.icon
            }
            .store(in: &cancellables)
    }

    // MARK: - Display Logic

    /// Computes display options based on preferences and current state.
    func computeDisplayOptions(preferences: PreferencesModel) -> StatusItemDisplayOptions {
        let showMusicIcon = preferences.showMusicIcon && isPlaying

        // Hide text if paused and preference is set
        let performHideArtist = !isPlaying && preferences.hideArtistWhenPaused
        let performHideTitle = !isPlaying && preferences.hideTitleWhenPaused

        let showArtist = preferences.showArtist && !artist.isEmpty && !performHideArtist
        let showTitle = preferences.showTitle && !title.isEmpty && !performHideTitle

        let hasTextContent = !artist.isEmpty || !title.isEmpty
        let isTextDisplayEnabled = showArtist || showTitle
        let showText = hasTextContent && isTextDisplayEnabled

        // Show icon if preference enabled, or if nothing else to show
        let showIcon = preferences.showAppIcon || (!showMusicIcon && !showText)

        return StatusItemDisplayOptions(
            showIcon: showIcon,
            showMusicIcon: showMusicIcon,
            showText: showText,
            showArtist: showArtist,
            showTitle: showTitle,
            maxWidth: preferences.maxStatusItemWidth
        )
    }

    /// Builds the single-line display text ("Artist - Title"), truncated to fit `maxWidth`
    /// when drawn in `font` (pass the font the text is drawn with,
    /// `NSFont.menuBarText(weight:)`). Empty if not even the ellipsis fits.
    func buildText(
        displayOptions: StatusItemDisplayOptions, preferences: PreferencesModel, font: NSFont,
        maxWidth: CGFloat
    ) -> String {
        let artistText = displayOptions.showArtist ? artist : nil
        let titleText = displayOptions.showTitle ? title : nil

        let label = [artistText, titleText]
            .compactMap { $0 }
            .joined(
                separator: (artistText != nil && titleText != nil)
                    ? preferences.customSeparator : "")

        return Self.truncate(label, toFit: maxWidth) {
            StatusItemLayout.textWidth($0, font: font)
        }
    }

    /// Builds the compact view's two lines, each truncated to fit `maxWidth` in its own
    /// font. A line is empty when it isn't shown, or when not even the ellipsis fits.
    func buildCompactLines(
        displayOptions: StatusItemDisplayOptions, topFont: NSFont, bottomFont: NSFont,
        maxWidth: CGFloat
    ) -> (artist: String, title: String) {
        func line(_ text: String, shown: Bool, font: NSFont) -> String {
            guard shown else { return "" }
            return Self.truncate(text, toFit: maxWidth) {
                StatusItemLayout.textWidth($0, font: font)
            }
        }
        return (
            line(artist, shown: displayOptions.showArtist, font: topFont),
            line(title, shown: displayOptions.showTitle, font: bottomFont)
        )
    }

    // MARK: - Truncation

    /// Truncates `text` with a trailing ellipsis so it fits in `maxWidth` as measured by
    /// `width`, dropping a dangling separator (" -") before the ellipsis. Returns an empty
    /// string when not even the ellipsis fits, so the result never exceeds `maxWidth`.
    static func truncate(
        _ text: String, toFit maxWidth: CGFloat, width measureTextWidth: (String) -> CGFloat
    ) -> String {
        let ellipsis = "…"
        if measureTextWidth(text) <= maxWidth {
            return text
        }
        if measureTextWidth(ellipsis) > maxWidth {
            return ""
        }

        // Binary search for the longest prefix (in characters) that fits with the ellipsis.
        // The width grows with the prefix length, so this finds the same prefix as dropping
        // one character at a time, in O(log n) measurements instead of O(n).
        let characters = Array(text)
        var low = 0  // longest length known to fit (the ellipsis alone fits, checked above)
        var high = characters.count - 1  // the full text doesn't fit
        while low < high {
            let mid = (low + high + 1) / 2
            if measureTextWidth(String(characters[..<mid]) + ellipsis) <= maxWidth {
                low = mid
            } else {
                high = mid - 1
            }
        }

        var truncated = String(characters[..<low]).trimmingCharacters(in: .whitespacesAndNewlines)
        if truncated.hasSuffix("-") {
            truncated = String(truncated.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return truncated + ellipsis
    }
}
