import Foundation
import CoreGraphics
import ImageIO

enum OrientedImageLoader {
    /// Loads pixel data already rotated/flipped to match how Preview / Photos display the file.
    /// Without this, portrait shots (EXIF orientation 5–8) are cropped and saved sideways.
    static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pixelWidth = props?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let pixelHeight = props?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let maxEdge = max(pixelWidth, pixelHeight, 1)

        // Applies EXIF/TIFF orientation so upright pixels match on-screen preview.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: true
        ]

        if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return oriented
        }

        // Last resort: raw pixels (may be sideways if orientation metadata exists).
        return CGImageSourceCreateImageAtIndex(
            source,
            0,
            [kCGImageSourceShouldCache: true] as CFDictionary
        )
    }

    static func loadCGImageThrowing(from url: URL) throws -> (CGImage, CGSize) {
        guard let image = loadCGImage(from: url) else {
            throw ImageIOError.cannotRead
        }
        return (image, CGSize(width: image.width, height: image.height))
    }
}
