//
//  PopoverFrameTests.swift
//  MenuTuneTests
//

import CoreGraphics
import Testing

@testable import Menu_Tune

struct PopoverFrameTests {

    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    private let size = CGSize(width: 300, height: 400)

    private func frame(midX: CGFloat, top: CGFloat = 870, size: CGSize? = nil, within bounds: CGRect? = nil)
        -> CGRect
    {
        PopoverManager.popoverFrame(
            size: size ?? self.size, centeredOn: midX, top: top, within: bounds ?? screen)
    }

    @Test func centersBelowTheTop() {
        #expect(frame(midX: 700) == CGRect(x: 550, y: 470, width: 300, height: 400))
    }

    @Test func clampsToTheLeftEdge() {
        #expect(frame(midX: 50).minX == 0)
    }

    @Test func clampsToTheRightEdge() {
        #expect(frame(midX: 1420).maxX == 1440)
    }

    @Test func capsTheWidthAtTheScreenWidth() {
        let narrow = CGRect(x: 0, y: 0, width: 250, height: 875)
        let result = frame(midX: 100, within: narrow)
        #expect(result == CGRect(x: 0, y: 470, width: 250, height: 400))
    }

    @Test func keepsTheBottomOnScreen() {
        let tall = CGSize(width: 300, height: 1000)
        let result = frame(midX: 700, size: tall)
        #expect(result.minY == 0)
        #expect(result.height == 1000)
    }

    @Test func worksOnASecondaryScreenWithNegativeOrigin() {
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1055)
        #expect(frame(midX: -1900, top: 850, within: left).minX == -1920)
        #expect(frame(midX: -10, top: 850, within: left).maxX == 0)
        #expect(frame(midX: -960, top: 850, within: left) == CGRect(x: -1110, y: 450, width: 300, height: 400))
    }
}
