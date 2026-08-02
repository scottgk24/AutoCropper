import Foundation
import CoreGraphics
@preconcurrency import Vision
import ImageIO

struct FaceScoreBreakdown: Equatable {
    var captureQuality: Double // 0...1
    var eyesOpen: Double       // 0...1
    var smile: Double          // 0...1
    var sharpness: Double      // 0...1
    var faceSize: Double       // 0...1 (face area vs image)

    /// Weighted composite in 0...100 for display.
    var composite: Double {
        let raw =
            captureQuality * 0.30 +
            eyesOpen * 0.30 +
            smile * 0.20 +
            sharpness * 0.15 +
            faceSize * 0.05
        return (raw * 100).clamped(to: 0...100)
    }
}

struct FaceAnalysis: Equatable {
    var faceRect: CGRect // image pixels, top-left origin
    var scores: FaceScoreBreakdown
    /// Optional embedding used for same-person checks (not Equatable via print — stored separately).
}

enum FaceAnalyzerError: LocalizedError {
    case cannotLoadImage
    case visionFailed(String)

    var errorDescription: String? {
        switch self {
        case .cannotLoadImage: return "Could not load image for face analysis."
        case .visionFailed(let m): return "Face analysis failed: \(m)"
        }
    }
}

/// Scores a primary face for school “best of” selection using Vision landmarks + capture quality.
final class FaceAnalyzer {
    func analyze(url: URL) async throws -> (analysis: FaceAnalysis?, featurePrint: VNFeaturePrintObservation?) {
        guard let cgImage = loadCGImage(from: url) else {
            throw FaceAnalyzerError.cannotLoadImage
        }
        return try await analyze(cgImage: cgImage)
    }

    func analyze(cgImage: CGImage) async throws -> (analysis: FaceAnalysis?, featurePrint: VNFeaturePrintObservation?) {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        guard width > 1, height > 1 else { return (nil, nil) }

        let landmarkRequest = VNDetectFaceLandmarksRequest()
        let qualityRequest = VNDetectFaceCaptureQualityRequest()

        try await perform([landmarkRequest, qualityRequest], on: cgImage)

        let landmarkFaces = landmarkRequest.results ?? []
        guard !landmarkFaces.isEmpty else { return (nil, nil) }

        // Primary = largest face.
        let primary = landmarkFaces.max(by: {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        })!

        let faceRect = visionBoxToImage(primary.boundingBox, width: width, height: height)
        let qualityFaces = qualityRequest.results ?? []
        let matchedQuality = qualityFaces.first(where: {
            visionBoxToImage($0.boundingBox, width: width, height: height)
                .intersects(faceRect.insetBy(dx: -2, dy: -2))
        }) ?? qualityFaces.max(by: {
            ($0.faceCaptureQuality ?? 0) < ($1.faceCaptureQuality ?? 0)
        })

        let captureQuality = Double(matchedQuality?.faceCaptureQuality ?? primary.faceCaptureQuality ?? 0.5)
        let eyesOpen = estimateEyesOpen(primary)
        let smile = estimateSmile(primary)
        let sharpness = estimateSharpness(cgImage, faceRect: faceRect)
        let faceSize = Double((faceRect.width * faceRect.height) / (width * height)).clamped(to: 0...1)
        // Soft-normalize face size: typical headshot face ~5–20% of frame.
        let faceSizeScore = smoothFaceSize(faceSize)

        let scores = FaceScoreBreakdown(
            captureQuality: captureQuality.clamped(to: 0...1),
            eyesOpen: eyesOpen,
            smile: smile,
            sharpness: sharpness,
            faceSize: faceSizeScore
        )

        let analysis = FaceAnalysis(faceRect: faceRect, scores: scores)
        let printObs = try await featurePrint(for: cgImage, faceRect: faceRect)
        return (analysis, printObs)
    }

    func distance(_ a: VNFeaturePrintObservation, _ b: VNFeaturePrintObservation) -> Float {
        var d: Float = 0
        try? a.computeDistance(&d, to: b)
        return d
    }

    // MARK: - Heuristics

    private func estimateEyesOpen(_ face: VNFaceObservation) -> Double {
        guard let landmarks = face.landmarks else { return 0.5 }
        let left = eyeOpenness(landmarks.leftEye)
        let right = eyeOpenness(landmarks.rightEye)
        // Both eyes matter; take the worse eye so blinks are penalized.
        return min(left, right)
    }

    private func eyeOpenness(_ region: VNFaceLandmarkRegion2D?) -> Double {
        guard let region, region.pointCount >= 4 else { return 0.5 }
        let pts = (0..<region.pointCount).map { region.normalizedPoints[$0] }
        let xs = pts.map(\.x)
        let ys = pts.map(\.y)
        let width = (xs.max() ?? 0) - (xs.min() ?? 0)
        let height = (ys.max() ?? 0) - (ys.min() ?? 0)
        guard width > 0.001 else { return 0.5 }
        let ratio = Double(height / width)
        // Closed ~0.05–0.15, open ~0.25–0.45 of eye width.
        return ((ratio - 0.08) / 0.30).clamped(to: 0...1)
    }

    private func estimateSmile(_ face: VNFaceObservation) -> Double {
        guard let landmarks = face.landmarks else { return 0.4 }
        // Prefer outer lips span + mouth openness.
        guard let outer = landmarks.outerLips, outer.pointCount >= 4 else { return 0.4 }
        let pts = (0..<outer.pointCount).map { outer.normalizedPoints[$0] }
        let xs = pts.map(\.x)
        let ys = pts.map(\.y)
        let width = Double((xs.max() ?? 0) - (xs.min() ?? 0))
        let height = Double((ys.max() ?? 0) - (ys.min() ?? 0))
        guard width > 0.001 else { return 0.4 }

        // Wider mouth relative to face box ≈ bigger smile; open mouth helps.
        let faceW = Double(face.boundingBox.width)
        let relativeWidth = (width / max(faceW, 0.001)).clamped(to: 0...1)
        let openness = (height / width).clamped(to: 0...1)

        // Mouth corners higher than center ≈ smile (Vision coords: y up in normalized landmark space).
        var cornerLift: Double = 0.5
        if pts.count >= 6 {
            let left = pts.min(by: { $0.x < $1.x })!
            let right = pts.max(by: { $0.x < $1.x })!
            let midY = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
            let lift = Double(((left.y + right.y) / 2) - midY)
            cornerLift = ((lift + 0.02) / 0.06).clamped(to: 0...1)
        }

        return (relativeWidth * 0.35 + openness * 0.25 + cornerLift * 0.40).clamped(to: 0...1)
    }

    private func smoothFaceSize(_ areaFraction: Double) -> Double {
        // Peak around 8% of frame; fall off if tiny or huge.
        let peak = 0.08
        let dist = abs(areaFraction - peak)
        return (1.0 - dist / 0.15).clamped(to: 0...1)
    }

    private func estimateSharpness(_ image: CGImage, faceRect: CGRect) -> Double {
        let padded = faceRect.insetBy(dx: -faceRect.width * 0.05, dy: -faceRect.height * 0.05)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let crop = padded.intersection(bounds).integral
        guard crop.width >= 8, crop.height >= 8,
              let face = image.cropping(to: crop) else {
            return 0.5
        }

        // Downscale for speed.
        let maxEdge = 128
        let scale = min(1, CGFloat(maxEdge) / CGFloat(max(face.width, face.height)))
        let w = max(8, Int(CGFloat(face.width) * scale))
        let h = max(8, Int(CGFloat(face.height) * scale))

        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0.5 }

        ctx.interpolationQuality = .low
        ctx.draw(face, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return 0.5 }

        let buffer = data.bindMemory(to: UInt8.self, capacity: w * h)
        // Laplacian-ish: variance of pixel minus neighbor average.
        var sum: Double = 0
        var sumSq: Double = 0
        var count: Double = 0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                let c = Int(buffer[i])
                let lap = abs(
                    4 * c
                    - Int(buffer[i - 1])
                    - Int(buffer[i + 1])
                    - Int(buffer[i - w])
                    - Int(buffer[i + w])
                )
                let v = Double(lap)
                sum += v
                sumSq += v * v
                count += 1
            }
        }
        guard count > 0 else { return 0.5 }
        let mean = sum / count
        let variance = max(0, sumSq / count - mean * mean)
        // Empirically map variance into 0...1.
        return (variance / 800.0).clamped(to: 0...1)
    }

    private func featurePrint(for image: CGImage, faceRect: CGRect) async throws -> VNFeaturePrintObservation? {
        let padded = faceRect.insetBy(dx: -faceRect.width * 0.15, dy: -faceRect.height * 0.15)
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let crop = padded.intersection(bounds).integral
        guard crop.width >= 16, crop.height >= 16,
              let face = image.cropping(to: crop) else {
            return nil
        }
        let request = VNGenerateImageFeaturePrintRequest()
        try await perform([request], on: face)
        return request.results?.first as? VNFeaturePrintObservation
    }

    private func perform(_ requests: [VNRequest], on cgImage: CGImage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
            do {
                try handler.perform(requests)
                continuation.resume()
            } catch {
                continuation.resume(throwing: FaceAnalyzerError.visionFailed(error.localizedDescription))
            }
        }
    }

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
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: true] as CFDictionary)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
