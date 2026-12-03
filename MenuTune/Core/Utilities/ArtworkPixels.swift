//
//  ArtworkPixels.swift
//  MenuTune
//
//  Pixel dimensions of artwork, which `NSImage.size` (in points) doesn't give.
//

import AppKit
import ImageIO

enum ArtworkPixels {
    /// The pixel size of encoded image data, read from its header without decoding it.
    /// - Returns: `nil` if the data isn't an image ImageIO can read.
    nonisolated static func size(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    /// The pixel size of the image's largest representation, or its point size if no
    /// representation reports one.
    nonisolated static func size(of image: NSImage) -> CGSize {
        let largest = image.representations
            .filter { $0.pixelsWide > 0 && $0.pixelsHigh > 0 }
            .max { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }
        guard let largest else { return image.size }
        return CGSize(width: largest.pixelsWide, height: largest.pixelsHigh)
    }

    /// `width×height px`, for logs.
    nonisolated static func describe(_ size: CGSize?) -> String {
        guard let size else { return "unknown size" }
        return "\(Int(size.width))×\(Int(size.height)) px"
    }
}
