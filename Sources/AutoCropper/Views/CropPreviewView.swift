import SwiftUI
import AppKit

/// Live crop overlay preview that updates as framing settings change.
struct CropPreviewView: View {
    let imageURL: URL?
    let settings: CropSettings

    @State private var nsImage: NSImage?
    @State private var imageSize: CGSize = .zero
    @State private var cropRect: CGRect = .zero
    @State private var subjectRect: CGRect?
    private let detector = SubjectDetector()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Crop preview")
                .font(.subheadline.weight(.semibold))

            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12))
                if let nsImage {
                    GeometryReader { geo in
                        let fit = fittedSize(imageSize, in: geo.size)
                        let origin = CGPoint(
                            x: (geo.size.width - fit.width) / 2,
                            y: (geo.size.height - fit.height) / 2
                        )
                        ZStack(alignment: .topLeading) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: fit.width, height: fit.height)
                                .position(x: origin.x + fit.width / 2, y: origin.y + fit.height / 2)

                            if imageSize.width > 0 {
                                let scaleX = fit.width / imageSize.width
                                let scaleY = fit.height / imageSize.height
                                Rectangle()
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                                    .frame(
                                        width: cropRect.width * scaleX,
                                        height: cropRect.height * scaleY
                                    )
                                    .offset(
                                        x: origin.x + cropRect.minX * scaleX,
                                        y: origin.y + cropRect.minY * scaleY
                                    )
                            }
                        }
                    }
                    .padding(4)
                } else {
                    Text(imageURL == nil ? "Choose a folder to preview" : "Loading…")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text("Blue box = crop for current settings")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .task(id: imageURL) { await reload() }
        .onChange(of: settings) { _, _ in
            Task { await recomputeCrop() }
        }
    }

    private func fittedSize(_ image: CGSize, in bounds: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = min(bounds.width / image.width, bounds.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    private func reload() async {
        guard let imageURL else {
            nsImage = nil
            return
        }
        nsImage = ImagePipeline.thumbnail(from: imageURL, maxPixelSize: 900)
        do {
            let (cg, size) = try OrientedImageLoader.loadCGImageThrowing(from: imageURL)
            imageSize = size
            let detection = try? await detector.detect(in: cg, mode: settings.subjectMode)
            subjectRect = detection?.boundingBox
            let result = CropCalculator.cropRect(imageSize: size, subject: detection, settings: settings)
            cropRect = result.rect
        } catch {
            imageSize = .zero
            cropRect = .zero
        }
    }

    private func recomputeCrop() async {
        guard let imageURL, imageSize.width > 0 else { return }
        do {
            let (cg, size) = try OrientedImageLoader.loadCGImageThrowing(from: imageURL)
            imageSize = size
            let detection = try? await detector.detect(in: cg, mode: settings.subjectMode)
            let result = CropCalculator.cropRect(imageSize: size, subject: detection, settings: settings)
            cropRect = result.rect
            // Refresh displayed image if needed is expensive; keep thumbnail.
            _ = cg
        } catch {
            // keep last crop
        }
    }
}
