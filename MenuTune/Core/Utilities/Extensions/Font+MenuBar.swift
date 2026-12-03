//
//  Font+MenuBar.swift
//  MenuTune
//
//  Font extension for menu bar styling.
//

import AppKit
import SwiftUI

// MARK: - NSFont Extension

extension NSFont {
    /// The font the status item's single-line text is drawn with: the system font at the
    /// menu bar font's size, in `weight`, with the system font's default (proportional)
    /// digits. `StatusItemModel` measures with this same font to truncate the text, so
    /// drawing and measuring can't drift apart.
    static func menuBarText(weight: NSFont.Weight) -> NSFont {
        .systemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: weight)
    }
}

// MARK: - Font Extension

extension Font {
    /// SwiftUI version of `NSFont.menuBarText(weight:)`, built from the same `NSFont`.
    static func menuBarText(weight: NSFont.Weight) -> Font {
        Font(NSFont.menuBarText(weight: weight) as CTFont)
    }
}
