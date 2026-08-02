import SwiftUI
import AppKit

struct ResultsPane: View {
    @ObservedObject var processor: BatchProcessor
    @ObservedObject var bestOf: BestOfProcessor
    var showSchoolResults: Bool

    var body: some View {
        if showSchoolResults && (!bestOf.items.isEmpty || bestOf.isRunning) {
            SchoolResultsPane(bestOf: bestOf)
        } else {
            CropResultsPane(processor: processor)
        }
    }
}

private struct CropResultsPane: View {
    @ObservedObject var processor: BatchProcessor

    var body: some View {
        VStack(spacing: 0) {
            if processor.isRunning || processor.processedCount > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        if processor.isRunning {
                            ProgressView()
                                .controlSize(.small)
                            Text(processor.currentFileName.map { "Cropping \($0)…" } ?? "Working…")
                                .font(.callout)
                        } else {
                            Text("Done")
                                .font(.callout.weight(.semibold))
                        }
                        Spacer()
                        Text("\(processor.successCount) ok · \(processor.failureCount) failed · \(processor.skippedCount) skipped")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: processor.progress)
                }
                .padding(16)
                Divider()
            }

            if processor.items.isEmpty {
                ContentUnavailableView(
                    "No images found",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("This folder has no supported images, or they are nested in subfolders.")
                )
            } else {
                List(processor.items) { item in
                    CropResultRow(item: item)
                }
                .listStyle(.inset)
            }
        }
    }
}

struct SchoolResultsPane: View {
    @ObservedObject var bestOf: BestOfProcessor

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if bestOf.isRunning {
                        ProgressView()
                            .controlSize(.small)
                        Text(bestOf.phaseLabel.isEmpty ? "Working…" : bestOf.phaseLabel)
                            .font(.callout)
                            .lineLimit(1)
                    } else if !bestOf.phaseLabel.isEmpty {
                        Text(bestOf.phaseLabel)
                            .font(.callout.weight(.semibold))
                            .lineLimit(2)
                    } else {
                        Text("School selection")
                            .font(.callout.weight(.semibold))
                    }
                    Spacer()
                    if bestOf.subjectCount > 0 {
                        Text("\(bestOf.subjectCount) subjects · \(bestOf.selectedCount) selected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if bestOf.isRunning || bestOf.totalCount > 0 {
                    ProgressView(value: bestOf.progress)
                }
            }
            .padding(16)
            Divider()

            if bestOf.items.isEmpty {
                ContentUnavailableView(
                    "Run Select Best",
                    systemImage: "person.3.sequence",
                    description: Text("Scores eyes and smiles, keeps your top N, and (for multiple subjects) groups each person into their own folder.")
                )
            } else {
                List {
                    ForEach(groupedSections, id: \.id) { section in
                        Section(section.title) {
                            ForEach(section.items) { item in
                                SchoolResultRow(item: item)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var groupedSections: [(id: Int, title: String, items: [ScoredImageItem])] {
        let grouped = Dictionary(grouping: bestOf.items, by: \.subjectID)
        return grouped.keys.sorted().compactMap { id in
            guard let items = grouped[id] else { return nil }
            let label = items.first?.subjectLabel ?? String(format: "Subject_%03d", id)
            let selected = items.filter { $0.status == .selected || $0.status == .cropped }.count
            let title: String
            if id == 0 {
                title = "Ungrouped"
            } else if label == "Session" {
                title = "Session · \(items.count) frames · \(selected) kept"
            } else {
                title = "\(label) · \(items.count) frames · \(selected) kept"
            }
            return (id, title, items)
        }
    }
}

private struct CropResultRow: View {
    let item: ProcessItem

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.sourceURL.lastPathComponent)
                    .lineLimit(1)
                if let message = item.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if let output = item.outputURL {
                Button("Reveal") {
                    NSWorkspace.shared.activateFileViewerSelecting([output])
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .pending:
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
        case .processing:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: item.subjectFound ? "checkmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(item.subjectFound ? .green : .orange)
        case .skipped:
            Image(systemName: "minus.circle")
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }
}

private struct SchoolResultRow: View {
    let item: ScoredImageItem

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(item.sourceURL.lastPathComponent)
                        .lineLimit(1)
                    if let score = item.score {
                        Text(String(format: "%.0f", score))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(scoreColor(score).opacity(0.2), in: Capsule())
                            .foregroundStyle(scoreColor(score))
                    }
                }
                if let message = item.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if let output = item.croppedURL ?? item.selectedCopyURL {
                Button("Reveal") {
                    NSWorkspace.shared.activateFileViewerSelecting([output])
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    private func scoreColor(_ score: Double) -> Color {
        if score >= 70 { return .green }
        if score >= 50 { return .orange }
        return .secondary
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .pending, .analyzing:
            ProgressView()
                .controlSize(.small)
        case .selected:
            Image(systemName: "star.circle.fill")
                .foregroundStyle(.yellow)
        case .cropped:
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
        case .notSelected:
            Image(systemName: "circle")
                .foregroundStyle(.tertiary)
        case .noFace:
            Image(systemName: "eye.slash")
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }
}
