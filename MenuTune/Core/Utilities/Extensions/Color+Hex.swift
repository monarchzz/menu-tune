//
//  Color+Hex.swift
//  MenuTune
//
//  Extensions for Color <-> Hex conversion.
//

import AppKit
import SwiftUI

extension Color {
    /// Creates an sRGB color from `RRGGBB` or `RRGGBBAA`, with an optional leading `#`.
    /// Returns `nil` unless every character is a hex digit.
    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexSanitized.hasPrefix("#") {
            hexSanitized.removeFirst()
        }

        guard hexSanitized.count == 6 || hexSanitized.count == 8,
            hexSanitized.allSatisfy({ $0.isASCII && $0.isHexDigit }),
            let value = UInt64(hexSanitized, radix: 16)
        else { return nil }

        let rgba = hexSanitized.count == 6 ? (value << 8) | 0xFF : value
        self.init(
            .sRGB,
            red: Double((rgba >> 24) & 0xFF) / 255,
            green: Double((rgba >> 16) & 0xFF) / 255,
            blue: Double((rgba >> 8) & 0xFF) / 255,
            opacity: Double(rgba & 0xFF) / 255
        )
    }

    /// The color as sRGB `RRGGBB`, or `RRGGBBAA` when it isn't opaque.
    /// Colors in other spaces (Display P3, grayscale, …) are converted to sRGB first.
    func toHex() -> String? {
        guard let srgb = NSColor(self).usingColorSpace(.sRGB) else { return nil }

        func byte(_ component: CGFloat) -> Int {
            Int((min(max(component, 0), 1) * 255).rounded())
        }
        let (r, g, b, a) = (
            byte(srgb.redComponent), byte(srgb.greenComponent), byte(srgb.blueComponent),
            byte(srgb.alphaComponent)
        )

        return a == 255
            ? String(format: "%02X%02X%02X", r, g, b)
            : String(format: "%02X%02X%02X%02X", r, g, b, a)
    }
}
