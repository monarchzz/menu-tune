//
//  ArtworkPixelsTests.swift
//  MenuTuneTests
//
//  Pixel sizes of artwork data and images.
//

import AppKit
import Testing

@testable import Menu_Tune

struct ArtworkPixelsTests {

    /// Encodes a blank image of `width`×`height` pixels.
    private func imageData(width: Int, height: Int, type: NSBitmapImageRep.FileType) throws
        -> Data
    {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: type, properties: [:]))
    }

    @Test func readsTheSizeOfJPEGAndPNGData() throws {
        let jpeg = try imageData(width: 150, height: 83, type: .jpeg)
        #expect(ArtworkPixels.size(of: jpeg) == CGSize(width: 150, height: 83))
        let png = try imageData(width: 640, height: 640, type: .png)
        #expect(ArtworkPixels.size(of: png) == CGSize(width: 640, height: 640))
    }

    @Test func dataThatIsNotAnImageHasNoSize() {
        #expect(ArtworkPixels.size(of: Data()) == nil)
        #expect(ArtworkPixels.size(of: Data("not an image".utf8)) == nil)
    }

    @Test func anImageReportsPixelsNotPoints() throws {
        let data = try imageData(width: 300, height: 200, type: .png)
        let rep = try #require(NSBitmapImageRep(data: data))
        rep.size = NSSize(width: 150, height: 100)  // A 2x image.
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        #expect(ArtworkPixels.size(of: image) == CGSize(width: 300, height: 200))
    }

    @Test func describesSizesForLogs() {
        #expect(ArtworkPixels.describe(CGSize(width: 150, height: 83)) == "150×83 px")
        #expect(ArtworkPixels.describe(nil) == "unknown size")
    }
}
