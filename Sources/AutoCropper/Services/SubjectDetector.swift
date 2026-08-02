import Foundation
import CoreGraphics
@preconcurrency import Vision
import ImageIO

struct SubjectDetection {
    let boundingBox: CGRect // image pixel coordinates, origin top-left
    let kind: Kind
    let confidence: Float

    enum Kind {
        case face
        case person
    }
}

enum SubjectDetectorError: LocalizedError {
    case cannotLoadImage
    case visionFailed(String)

    var errorDescription: String? {
        switch self {
        case .cannotLoadImage:
            return "Could not load image for analysis."
        case .visionFailed(let message):
            return "Subject detection failed: \(message)"
        }
    }
}

/// Uses Apple Vision to find faces / people so crops stay centered on the subject.
final class SubjectDetector {
    func detect(in imageURL: URL, mode: SubjectMode) async throws -> SubjectDetection? {
        guard let cgImage = loadCGImage(from: imageURL) else {
            throw SubjectDetectorError.cannotLoadImage
        }
        return try await detect(in: cgImage, mode: mode)
    }

    func detect(in cgImage: CGImage, mode: SubjectMode) async throws -> SubjectDetection? {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)

        switch mode {
        case .faces:
            return try await detectFaces(in: cgImage, width: width, height: height)
        case .people:
            return try await detectPeople(in: cgImage, width: width, height: height)
        case .facesThenPeople:
            if let face = try await detectFaces(in: cgImage, width: width, height: height) {
                return face
            }
            return try await detectPeople(in: cgImage, width: width, height: height)
        }
    }

    private func detectFaces(in cgImage: CGImage, width: CGFloat, height: CGFloat) async throws -> SubjectDetection? {
        let request = VNDetectFaceRectanglesRequest()
        request.revision = VNDetectFaceRectanglesRequestRevision3

        let results = try await perform(request, on: cgImage)
        guard let observations = results as? [VNFaceObservation], !observations.isEmpty else {
            return nil
        }

        // Prefer the largest face (primary subject in group shots).
        let boxes = observations.map { visionBoxToImage($0.boundingBox, width: width, height: height) }
        let union = boxes.reduce(boxes[0]) { $0.union($1) }

        // If faces are spread far apart, fall back to the largest single face
        // so we don't create an awkward multi-person crop for portrait presets.
        let largest = boxes.max(by: { $0.width * $0.height < $1.width * $1.height })!
        let spread = max(union.width / largest.width, union.height / largest.height)
        let chosen = spread > 2.4 ? largest : union

        let confidence = observations.map(\.confidence).max() ?? 0
        return SubjectDetection(boundingBox: chosen, kind: .face, confidence: confidence)
    }

    private func detectPeople(in cgImage: CGImage, width: CGFloat, height: CGFloat) async throws -> SubjectDetection? {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false

        let results = try await perform(request, on: cgImage)
        guard let observations = results as? [VNHumanObservation], !observations.isEmpty else {
            return nil
        }

        let boxes = observations.map { visionBoxToImage($0.boundingBox, width: width, height: height) }
        let largest = boxes.max(by: { $0.width * $0.height < $1.width * $1.height })!
        let confidence = observations.map(\.confidence).max() ?? 0
        return SubjectDetection(boundingBox: largest, kind: .person, confidence: confidence)
    }

    private func perform(_ request: VNRequest, on cgImage: CGImage) async throws -> [Any] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[Any], Error>) in
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
            do {
                try handler.perform([request])
                continuation.resume(returning: request.results ?? [])
            } catch {
                continuation.resume(throwing: SubjectDetectorError.visionFailed(error.localizedDescription))
            }
        }
    }

    /// Vision uses normalized coordinates with origin at bottom-left.
    private func visionBoxToImage(_ box: CGRect, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(
            x: box.origin.x * width,
            y: (1 - box.origin.y - box.height) * height,
            width: box.width * width,
            height: box.height * height
        )
    }

    private func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldAllowFloat: true
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
    }
}
