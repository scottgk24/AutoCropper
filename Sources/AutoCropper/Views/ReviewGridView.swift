import SwiftUI
import AppKit

/// Thumbnail grid to star/unstar frames after Select Best, before Crop Selected.
struct ReviewGridView: View {
    @ObservedObject var bestOf: BestOfProcessor
    var onRenameSubject: (Int, String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if bestOf.retakeSubjects.isEmpty == false {
                retakeBanner
                Divider()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(bestOf.subjects) { subject in
                        subjectSection(subject)
                    }
                }
                .padding(16)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Review selection")
                    .font(.headline)
                Text(bestOf.phaseLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Text("Click a thumbnail to star / unstar")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private var retakeBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Retake suggested")
                    .font(.subheadline.weight(.semibold))
                Text(bestOf.retakeSubjects.map(\.displayName).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
    }

    private func subjectSection(_ subject: SubjectGroupSummary) -> some View {
        let subjectItems = bestOf.items.filter { $0.subjectID == subject.id }
        return VStack(alignment: .leading, spacing: 10) {
            SubjectNameRow(subject: subject, onCommit: onRenameSubject)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(subjectItems) { item in
                    ReviewThumbCell(item: item) {
                        bestOf.toggleSelection(item.id)
                    }
                }
            }
        }
    }
}

private struct SubjectNameRow: View {
    let subject: SubjectGroupSummary
    let onCommit: (Int, String) -> Void
    @State private var draft: String = ""

    var body: some View {
        HStack(spacing: 8) {
            TextField("Subject name", text: $draft)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)
                .onAppear { draft = subject.displayName }
                .onChange(of: subject.displayName) { _, newValue in
                    draft = newValue
                }
                .onSubmit { onCommit(subject.id, draft) }

            Button("Rename") { onCommit(subject.id, draft) }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if subject.needsRetake {
                Text("Retake")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.25), in: Capsule())
            }
            if let best = subject.bestScore {
                Text(String(format: "Best %.0f", best))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(subject.selectedCount) starred · \(subject.imageCount) frames")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ReviewThumbCell: View {
    let item: ScoredImageItem
    let onTap: () -> Void
    @State private var image: NSImage?

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.secondary.opacity(0.15)
                        }
                    }
                    .frame(height: 130)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    Image(systemName: item.status == .selected || item.status == .cropped
                          ? "star.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(item.status == .selected || item.status == .cropped ? Color.yellow : Color.white.opacity(0.85))
                        .shadow(radius: 2)
                        .padding(6)
                }

                HStack {
                    Text(item.sourceURL.lastPathComponent)
                        .font(.caption2)
                        .lineLimit(1)
                    Spacer()
                    if let score = item.score {
                        Text(String(format: "%.0f", score))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(score >= 70 ? .green : (score >= 50 ? .orange : .secondary))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(item.status == .notSelected || item.status == .noFace ? 0.72 : 1)
        .task(id: item.sourceURL) {
            image = ImagePipeline.thumbnail(from: item.sourceURL, maxPixelSize: 280)
        }
    }
}
