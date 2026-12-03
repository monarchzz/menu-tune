//
//  ArtworkLayout.swift
//  MenuTune
//
//  How the popover draws artwork, depending on how many pixels it has.
//

import CoreGraphics

/// How the popover draws artwork of a given pixel size.
///
/// Some sources only publish a thumbnail (a Facebook video in Chrome gives 150×83 px).
/// Filling a 361×200 pt popover with it stretches each pixel over ~5×5 screen pixels on a
/// Retina display, which looks smeared. Such artwork is drawn smaller instead, at no more
/// than `maxInsetUpscale` screen pixels per image pixel, over a blurred copy of itself
/// that still fills the popover. The popover keeps the size the artwork's aspect ratio
/// gives it, so it doesn't jump when the artwork changes.
enum ArtworkLayout: Equatable {
    /// Fill the popover, cropping to its aspect ratio.
    case fill
    /// Draw the artwork at this size (in points), centered over a blurred backdrop.
    case inset(CGSize)

    /// Artwork stretched by more than this (screen pixels per image pixel) to fill the
    /// popover is drawn inset instead.
    nonisolated static let maxFillUpscale: CGFloat = 2.5
    /// Inset artwork is drawn at up to this many screen pixels per image pixel.
    nonisolated static let maxInsetUpscale: CGFloat = 2
    /// The smallest gap between inset artwork and the popover's edges, in points.
    nonisolated static let insetMargin: CGFloat = 24

    /// - Parameters:
    ///   - pixelSize: The artwork's size in pixels.
    ///   - frame: The popover's size in points.
    ///   - displayScale: Screen pixels per point (2 on Retina displays).
    nonisolated static func layout(pixelSize: CGSize, in frame: CGSize, displayScale: CGFloat)
        -> ArtworkLayout
    {
        guard pixelSize.width > 0, pixelSize.height > 0, frame.width > 0, frame.height > 0,
            displayScale > 0
        else {
            return .fill
        }
        // `scaledToFill` stretches the artwork until it covers both sides.
        let fillScale = max(frame.width / pixelSize.width, frame.height / pixelSize.height)
        guard fillScale * displayScale > maxFillUpscale else { return .fill }

        // As large as stays sharp, and no larger than fits inside the margins.
        let sharpScale = maxInsetUpscale / displayScale
        let fitScale = min(
            (frame.width - 2 * insetMargin) / pixelSize.width,
            (frame.height - 2 * insetMargin) / pixelSize.height)
        let scale = min(sharpScale, fitScale)
        guard scale > 0 else { return .fill }
        return .inset(
            CGSize(
                width: (pixelSize.width * scale).rounded(),
                height: (pixelSize.height * scale).rounded()))
    }
}
