import SwiftUI
import AppKit

struct ResultsPane: View {
    @ObservedObject var processor: BatchProcessor

    var body: some View {
        VStack(spacing: 0) {
            if processor.isRunning || processor.processedCount > 0 {
                ProgressHeader(processor: processor)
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
                    ResultRow(item: item)
                }
                .listStyle(.inset)
            }
        }
    }
}

private struct ProgressHeader: View {
    @ObservedObject var processor: BatchProcessor

    var body: some View {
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
    }
}

private struct ResultRow: View {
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
