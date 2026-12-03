//
//  StatusItemLayout.swift
//  MenuTune
//
//  Sizes of the status item's parts, and the width left for its text so the whole
//  item stays within Max Width.
//

import AppKit

// MARK: - Status Item Layout

/// The status item is an `HStack` of up to three parts, `spacing` apart:
/// `[player icon] [♫] [text]`. The text is either one line (with `textPadding` on each
/// side) or, in compact view, two stacked lines with no padding.
///
/// `StatusItemView` is laid out under `.fixedSize()`, so SwiftUI never truncates its
/// text: every part is drawn at its ideal width. The text is therefore truncated up
/// front to `textWidthBudget(...)`, which leaves room for the other parts, so that
/// `contentWidth(...)` never exceeds Max Width.
enum StatusItemLayout {

    static let iconSize: CGFloat = 16
    static let spacing: CGFloat = 4
    /// Horizontal padding on each side of the single-line text (not used in compact view).
    static let textPadding: CGFloat = 4

    static let musicNote = "♫"

    // MARK: - Fonts

    /// Font of the music note.
    static var musicNoteFont: NSFont { .systemFont(ofSize: 12) }

    /// Font of the compact view's top line (artist).
    static func compactTopFont(weight: NSFont.Weight) -> NSFont {
        .systemFont(ofSize: 10, weight: weight)
    }

    /// Font of the compact view's bottom line (title).
    static func compactBottomFont(weight: NSFont.Weight) -> NSFont {
        .systemFont(ofSize: 9, weight: weight)
    }

    // MARK: - Measuring

    /// Width of `text` drawn in `font`, rounded up to whole points like SwiftUI's `Text`.
    static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        let attributes = [NSAttributedString.Key.font: font]
        return ceil((text as NSString).size(withAttributes: attributes).width)
    }

    static var musicNoteWidth: CGFloat { textWidth(musicNote, font: musicNoteFont) }

    // MARK: - Widths

    /// The widest the text may be (each line, in compact view) so that the whole item,
    /// with the icon, the music note, the spacing between them and the text padding,
    /// fits in `maxWidth`. Pass `nil` for `musicNoteWidth` when the note isn't shown.
    static func textWidthBudget(
        maxWidth: CGFloat, showIcon: Bool, musicNoteWidth: CGFloat?, compact: Bool
    ) -> CGFloat {
        var taken: CGFloat = 0
        if showIcon { taken += iconSize + spacing }
        if let musicNoteWidth { taken += musicNoteWidth + spacing }
        if !compact { taken += 2 * textPadding }
        return max(0, maxWidth - taken)
    }

    /// Width of the item's content, as `StatusItemView` lays it out. Pass `nil` for a
    /// part that isn't shown (for `textWidth`, also when the text is empty).
    static func contentWidth(
        showIcon: Bool, musicNoteWidth: CGFloat?, textWidth: CGFloat?, compact: Bool
    ) -> CGFloat {
        var parts: [CGFloat] = []
        if showIcon { parts.append(iconSize) }
        if let musicNoteWidth { parts.append(musicNoteWidth) }
        if let textWidth { parts.append(compact ? textWidth : textWidth + 2 * textPadding) }
        return parts.reduce(0, +) + spacing * CGFloat(max(0, parts.count - 1))
    }

    /// The status item's length for content `contentWidth` wide: never more than
    /// `maxWidth`, even if the icon and music note alone don't fit (Max Width set below
    /// the slider's range).
    static func itemLength(contentWidth: CGFloat, maxWidth: CGFloat) -> CGFloat {
        min(contentWidth, maxWidth)
    }
}
