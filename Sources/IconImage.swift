// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
// Minimal image helpers used by the custom app-icon editor and theme reader.
import UIKit

enum IconImage {
    static func normalize(_ image: UIImage, maxDimension: CGFloat = 2560) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return fixedOrientation(image) }

        let scale = maxDimension / longest
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        return pngImage(from: image, size: target)
    }

    /// Bakes the EXIF orientation into pixels.
    static func fixedOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        return pngImage(from: image, size: image.size)
    }

    /// Aspect-fills the target size and returns an opaque image.
    static func pngImage(from image: UIImage, size: CGSize) -> UIImage {
        guard image.size.width > 0, image.size.height > 0, size.width > 0, size.height > 0 else { return image }
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let scaled = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (size.width - scaled.width) / 2,
                             y: (size.height - scaled.height) / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: scaled))
        }
    }

    static func png(from image: UIImage, size: CGSize) -> Data? {
        pngImage(from: image, size: size).pngData()
    }

    /// Renders the visible region from the interactive aspect-fill crop viewport.
    /// `image` should already be orientation-normalized (`.up`).
    static func cropAndRender(_ image: UIImage, zoom: CGFloat, offset: CGSize,
                              viewportSize: CGSize, outputSize: CGSize) -> Data? {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0,
              outputSize.width > 0, outputSize.height > 0 else {
            return png(from: image, size: outputSize)
        }
        let baseScale = max(viewportSize.width / imgSize.width, viewportSize.height / imgSize.height)
        let displayed = CGSize(width: imgSize.width * baseScale * zoom,
                               height: imgSize.height * baseScale * zoom)
        let ratioX = outputSize.width / viewportSize.width
        let ratioY = outputSize.height / viewportSize.height
        let drawSize = CGSize(width: displayed.width * ratioX, height: displayed.height * ratioY)
        let drawOrigin = CGPoint(
            x: ((viewportSize.width - displayed.width) / 2 + offset.width) * ratioX,
            y: ((viewportSize.height - displayed.height) / 2 + offset.height) * ratioY
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { _ in
            image.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }.pngData()
    }
}
