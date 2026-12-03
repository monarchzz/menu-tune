//
//  ArtworkLayoutTests.swift
//  MenuTuneTests
//
//  Whether artwork fills the popover or is drawn inset.
//

import CoreGraphics
import Testing

@testable import Menu_Tune

struct ArtworkLayoutTests {

    private func layout(_ pixels: CGSize, in frame: CGSize, scale: CGFloat = 2) -> ArtworkLayout {
        ArtworkLayout.layout(pixelSize: pixels, in: frame, displayScale: scale)
    }

    @Test func largeArtworkFills() {
        // Spotify's 640 px cover in the 300 pt square popover.
        #expect(layout(CGSize(width: 640, height: 640), in: CGSize(width: 300, height: 300)) == .fill)
        // 1024 px video artwork in the widest popover.
        #expect(layout(CGSize(width: 1024, height: 567), in: CGSize(width: 361, height: 200)) == .fill)
    }

    @Test func slightlyUpscaledArtworkStillFills() {
        // A 320×180 thumbnail is stretched 2.26× on Retina, under the limit.
        #expect(layout(CGSize(width: 320, height: 180), in: CGSize(width: 361, height: 200)) == .fill)
    }

    @Test func aThumbnailIsDrawnAtTwiceItsPixelSizeOnRetina() {
        // A Facebook video's 150×83 thumbnail: 150×83 pt is 300×166 screen pixels.
        #expect(
            layout(CGSize(width: 150, height: 83), in: CGSize(width: 361, height: 200))
                == .inset(CGSize(width: 150, height: 83)))
    }

    @Test func aThumbnailFillsOnANonRetinaScreen() {
        // Filling stretches it only 2.4× there.
        #expect(
            layout(CGSize(width: 150, height: 83), in: CGSize(width: 361, height: 200), scale: 1)
                == .fill)
    }

    @Test func insetArtworkStaysInsideTheMargins() {
        // Wide and short: filling the height would stretch it 6.7×, but at full sharpness
        // it would be wider than the popover allows.
        #expect(
            layout(CGSize(width: 380, height: 60), in: CGSize(width: 400, height: 200))
                == .inset(CGSize(width: 352, height: 56)))
    }

    @Test func emptySizesFill() {
        #expect(layout(.zero, in: CGSize(width: 300, height: 300)) == .fill)
        #expect(layout(CGSize(width: 10, height: 10), in: .zero) == .fill)
        #expect(layout(CGSize(width: 10, height: 10), in: CGSize(width: 300, height: 300), scale: 0) == .fill)
    }
}
