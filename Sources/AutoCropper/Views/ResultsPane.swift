import SwiftUI
import AppKit

struct ResultsPane: View {
    @ObservedObject var processor: BatchProcessor
    @ObservedObject var bestOf: BestOfProcessor
    var showSchoolResults: Bool

    var body: some View {
        if showSchoolResults && bestOf.reviewReady {
            ReviewGridView(bestOf: bestOf) { id, name in
                bestOf.renameSubject(id: id, to: name)
            }
        } else if showSchoolResults && (bestOf.isRunning || !bestOf.items.isEmpty) {
            SchoolProgressPane(bestOf: bestOf)
        } else {
            CropResultsPane(processor: processor)
        }
    }
}

private struct SchoolProgressPane: View {
    @ObservedObject var bestOf: BestOfProcessor

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if bestOf.isRunning {
                        ProgressView().controlSize(.small)
                        Text(bestOf.phaseLabel.isEmpty ? "Working…" : bestOf.phaseLabel)
                            .font(.callout)
                            .lineLimit(1)
                    } else {
                        Text(bestOf.phaseLabel.isEmpty ? "Ready" : bestOf.phaseLabel)
                            .font(.callout.weight(.semibold))
                    }
                    Spacer()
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
                    description: Text("Scores eyes and smiles, groups people by face, and keeps your top N for review.")
                )
            } else {
                List(bestOf.items) { item in
                    HStack {
                        Text(item.sourceURL.lastPathComponent)
                        Spacer()
                        if let score = item.score {
                            Text(String(format: "%.0f", score)).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
            }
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
                            ProgressView().controlSize(.small)
                            Text(processor.currentFileName.map { "Cropping \($0)…" } ?? "Working…")
                                .font(.callout)
                        } else {
                            Text("Done").font(.callout.weight(.semibold))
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
                    HStack {
                        statusIcon(item)
                        VStack(alignment: .leading) {
                            Text(item.sourceURL.lastPathComponent).lineLimit(1)
                            if let message = item.message {
                                Text(message).font(.caption).foregroundStyle(.secondary)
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
                }
                .listStyle(.inset)
            }
        }
    }

    @ViewBuilder
    private func statusIcon(_ item: ProcessItem) -> some View {
        switch item.status {
        case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .processing: ProgressView().controlSize(.small)
        case .succeeded:
            Image(systemName: item.subjectFound ? "checkmark.circle.fill" : "checkmark.circle")
                .foregroundStyle(item.subjectFound ? .green : .orange)
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }
}
