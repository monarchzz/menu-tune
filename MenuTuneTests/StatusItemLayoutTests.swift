//
//  StatusItemLayoutTests.swift
//  MenuTuneTests
//
//  The whole status item (icon, music note, text and the spacing/padding between them)
//  never exceeds Max Width, in the single-line and the compact layout.
//

import AppKit
import Testing

@testable import Menu_Tune

struct StatusItemLayoutTests {

    /// Every character is 7 pt wide.
    private func fakeWidth(_ text: String) -> CGFloat { CGFloat(text.count * 7) }

    private let longText = "A Very Long Artist Name - An Even Longer Track Title (Extended Remix)"

    // MARK: - Budget

    @Test func budgetLeavesRoomForTheOtherParts() {
        // Single line: icon 16 + 4, note 12 + 4, padding 4 + 4.
        #expect(
            StatusItemLayout.textWidthBudget(
                maxWidth: 300, showIcon: true, musicNoteWidth: 12, compact: false) == 256)
        // Compact: no text padding.
        #expect(
            StatusItemLayout.textWidthBudget(
                maxWidth: 300, showIcon: true, musicNoteWidth: 12, compact: true) == 264)
        #expect(
            StatusItemLayout.textWidthBudget(
                maxWidth: 300, showIcon: false, musicNoteWidth: nil, compact: true) == 300)
        #expect(
            StatusItemLayout.textWidthBudget(
                maxWidth: 10, showIcon: true, musicNoteWidth: 12, compact: false) == 0)
    }

    /// The budget isn't over-reserved: text exactly as wide as the budget fills the item
    /// to exactly Max Width.
    @Test(arguments: [false, true], [false, true])
    func textFillingTheBudgetFillsMaxWidth(showIcon: Bool, compact: Bool) {
        for musicNoteWidth in [nil, CGFloat(12)] {
            let budget = StatusItemLayout.textWidthBudget(
                maxWidth: 300, showIcon: showIcon, musicNoteWidth: musicNoteWidth,
                compact: compact)
            let width = StatusItemLayout.contentWidth(
                showIcon: showIcon, musicNoteWidth: musicNoteWidth, textWidth: budget,
                compact: compact)
            #expect(width == 300)
        }
    }

    // MARK: - The Guarantee

    /// Truncating to the budget keeps the whole item within Max Width, for every Max Width
    /// the slider offers (and odd ones), with and without the icon and the music note.
    @Test(arguments: [false, true], [false, true])
    func truncatedContentNeverExceedsMaxWidth(showIcon: Bool, compact: Bool) {
        let maxWidths = Array(stride(from: CGFloat(50), through: 500, by: 50)) + [51, 77, 333.5]
        for maxWidth in maxWidths {
            for musicNoteWidth in [nil, CGFloat(12)] {
                for text in ["", "Hi", "Artist - Title", longText] {
                    let budget = StatusItemLayout.textWidthBudget(
                        maxWidth: maxWidth, showIcon: showIcon, musicNoteWidth: musicNoteWidth,
                        compact: compact)
                    let shown = StatusItemModel.truncate(text, toFit: budget, width: fakeWidth)
                    let width = StatusItemLayout.contentWidth(
                        showIcon: showIcon, musicNoteWidth: musicNoteWidth,
                        textWidth: shown.isEmpty ? nil : fakeWidth(shown), compact: compact)
                    #expect(
                        width <= maxWidth,
                        "maxWidth \(maxWidth), note \(String(describing: musicNoteWidth)), \"\(text)\" → \"\(shown)\"")
                }
            }
        }
    }

    /// Same guarantee, measured with the fonts the status item actually draws with.
    @Test(arguments: [false, true])
    func truncatedContentNeverExceedsMaxWidthWithRealFonts(compact: Bool) {
        let fonts =
            compact
            ? [
                StatusItemLayout.compactTopFont(weight: .bold),
                StatusItemLayout.compactBottomFont(weight: .bold),
            ]
            : [NSFont.menuBarText(weight: .bold)]
        let noteWidth = StatusItemLayout.musicNoteWidth
        for maxWidth in stride(from: CGFloat(50), through: 500, by: 50) {
            let budget = StatusItemLayout.textWidthBudget(
                maxWidth: maxWidth, showIcon: true, musicNoteWidth: noteWidth, compact: compact)
            // In compact view the text is as wide as its widest line.
            let textWidth = fonts.map { font in
                let shown = StatusItemModel.truncate(longText, toFit: budget) {
                    StatusItemLayout.textWidth($0, font: font)
                }
                return StatusItemLayout.textWidth(shown, font: font)
            }.max()!
            let width = StatusItemLayout.contentWidth(
                showIcon: true, musicNoteWidth: noteWidth, textWidth: textWidth, compact: compact)
            #expect(width <= maxWidth, "maxWidth \(maxWidth)")
        }
    }

    // MARK: - Content Width

    @Test func contentWidthAddsSpacingOnlyBetweenShownParts() {
        #expect(
            StatusItemLayout.contentWidth(
                showIcon: true, musicNoteWidth: nil, textWidth: nil, compact: false) == 16)
        #expect(
            StatusItemLayout.contentWidth(
                showIcon: false, musicNoteWidth: nil, textWidth: nil, compact: false) == 0)
        // 16 + 4 + 12 + 4 + (100 + 8)
        #expect(
            StatusItemLayout.contentWidth(
                showIcon: true, musicNoteWidth: 12, textWidth: 100, compact: false) == 144)
        // 16 + 4 + 100
        #expect(
            StatusItemLayout.contentWidth(
                showIcon: true, musicNoteWidth: nil, textWidth: 100, compact: true) == 120)
    }

    // MARK: - Item Length

    @Test func itemLengthIsCappedAtMaxWidth() {
        #expect(StatusItemLayout.itemLength(contentWidth: 120, maxWidth: 300) == 120)
        #expect(StatusItemLayout.itemLength(contentWidth: 300, maxWidth: 300) == 300)
        #expect(StatusItemLayout.itemLength(contentWidth: 320.5, maxWidth: 300) == 300)
    }
}
