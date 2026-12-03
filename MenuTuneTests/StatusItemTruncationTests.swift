//
//  StatusItemTruncationTests.swift
//  MenuTuneTests
//
//  Truncation measured with fake widths, so results don't depend on installed fonts.
//

import Foundation
import Testing

@testable import Menu_Tune

struct StatusItemTruncationTests {

    /// Every character is 10 pt wide.
    private func monospaced(_ text: String) -> CGFloat { CGFloat(text.count * 10) }

    private func truncate(_ text: String, _ maxWidth: CGFloat) -> String {
        StatusItemModel.truncate(text, toFit: maxWidth, width: monospaced)
    }

    @Test func keepsTextThatFits() {
        #expect(truncate("Artist - Title", 140) == "Artist - Title")
        #expect(truncate("Artist - Title", 1000) == "Artist - Title")
        #expect(truncate("", 0) == "")
    }

    @Test func truncatesWithAnEllipsis() {
        #expect(truncate("Hello World", 60) == "Hello…")
        #expect(truncate("Hello World", 109) == "Hello Wor…")
    }

    @Test func dropsADanglingSeparator() {
        // "Artist -" + "…" fits in 90 pt; the separator is removed.
        #expect(truncate("Artist - Title", 90) == "Artist…")
        // "Artist " + "…": trailing whitespace is removed.
        #expect(truncate("Artist - Title", 80) == "Artist…")
        // "Artist - " + "…" fits in 100 pt.
        #expect(truncate("Artist - Title", 100) == "Artist…")
        #expect(truncate("Artist - Title", 110) == "Artist - T…")
    }

    @Test func keepsOnlyTheEllipsisWhenNothingElseFits() {
        #expect(truncate("Hello", 10) == "…")
        #expect(truncate("Hello", 19) == "…")
    }

    /// The result never exceeds `maxWidth`: when not even the ellipsis fits, it's empty.
    @Test func isEmptyWhenNotEvenTheEllipsisFits() {
        #expect(truncate("Hello", 9) == "")
        #expect(truncate("Hello", 0) == "")
    }

    /// The binary search must find the same prefix as dropping one character at a time.
    @Test(arguments: ["Hello World", "Artist - Title", "iiiiWWWW mixed widths", "A - B - C"])
    func matchesALinearSearch(text: String) {
        // Narrow and wide characters, so prefix widths aren't uniform.
        func width(_ s: String) -> CGFloat {
            s.reduce(0) { $0 + ($1 == "i" ? 3 : $1 == "W" ? 14 : $1 == "…" ? 8 : 9) }
        }
        func linear(_ maxWidth: CGFloat) -> String {
            if width(text) <= maxWidth { return text }
            if width("…") > maxWidth { return "" }
            var prefix = String(text.dropLast())
            while !prefix.isEmpty, width(prefix + "…") > maxWidth { prefix.removeLast() }
            var trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasSuffix("-") {
                trimmed = String(trimmed.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return trimmed + "…"
        }
        for maxWidth in stride(from: CGFloat(0), through: width(text) + 10, by: 1) {
            let truncated = StatusItemModel.truncate(text, toFit: maxWidth, width: width)
            #expect(truncated == linear(maxWidth), "maxWidth \(maxWidth)")
            #expect(width(truncated) <= maxWidth, "maxWidth \(maxWidth)")
        }
    }
}
