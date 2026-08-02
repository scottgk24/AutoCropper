import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import AppKit

enum ImageIOError: LocalizedError {
    case cannotRead
    case cannotCreateDestination
    case writeFailed
    case emptyCrop

    var errorDescription: String? {
        switch self {
        case .cannotRead: return "Could not read the image file."
        case .cannotCreateDestination: return "Could not create the output file."
        case .writeFailed: return "Failed writing the cropped image."
        case .emptyCrop: return "Computed crop region was empty."
        }
    }
}

enum ImagePipeline {
    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp", "bmp"
    ]

    static func isSupportedImage(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func loadCGImage(from url: URL) throws -> (CGImage, CGSize) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [
                  kCGImageSourceShouldCache: true
              ] as CFDictionary) else {
            throw ImageIOError.cannotRead
        }
        return (cgImage, CGSize(width: cgImage.width, height: cgImage.height))
    }

    static func cropAndWrite(
        sourceURL: URL,
        destinationURL: URL,
        settings: CropSettings,
        detector: SubjectDetector
    ) async throws -> (subjectFound: Bool, cropRect: CGRect) {
        let (cgImage, size) = try loadCGImage(from: sourceURL)
        let detection = try await detector.detect(in: cgImage, mode: settings.subjectMode)
        let (crop, usedSubject) = CropCalculator.cropRect(
            imageSize: size,
            subject: detection,
            settings: settings
        )

        guard crop.width >= 1, crop.height >= 1 else {
            throw ImageIOError.emptyCrop
        }

        guard let cropped = cgImage.cropping(to: crop) else {
            throw ImageIOError.emptyCrop
        }

        let outputImage = try resizeIfNeeded(cropped, maxLongEdge: settings.maxLongEdge)
        try write(outputImage, to: destinationURL, settings: settings)
        return (usedSubject, crop)
    }

    private static func resizeIfNeeded(_ image: CGImage, maxLongEdge: Int) throws -> CGImage {
        guard maxLongEdge > 0 else { return image }
        let w = image.width
        let h = image.height
        let longest = max(w, h)
        guard longest > maxLongEdge else { return image }

        let scale = CGFloat(maxLongEdge) / CGFloat(longest)
        let newW = max(1, Int((CGFloat(w) * scale).rounded()))
        let newH = max(1, Int((CGFloat(h) * scale).rounded()))

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? image
    }

    static func write(_ image: CGImage, to url: URL, settings: CropSettings) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }

        let utType: UTType
        switch settings.outputFormat {
        case .jpeg: utType = .jpeg
        case .png: utType = .png
        case .heic: utType = .heic
        }

        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageIOError.cannotCreateDestination
        }

        var props: [CFString: Any] = [:]
        if settings.outputFormat == .jpeg {
            props[kCGImageDestinationLossyCompressionQuality] = settings.jpegQuality
        } else if settings.outputFormat == .heic {
            props[kCGImageDestinationLossyCompressionQuality] = settings.jpegQuality
        }

        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ImageIOError.writeFailed
        }
    }

    /// Quick thumbnail for UI preview (decoded at reduced size).
    static func thumbnail(from url: URL, maxPixelSize: Int = 512) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
    }
}
