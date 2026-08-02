import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var processor = BatchProcessor()
    @State private var settings = CropSettings()
    @State private var sourceDirectory: URL?
    @State private var showImporter = false
    /// Keeps security-scoped access alive for the selected folder (HD / memory card).
    @State private var isAccessingSource = false

    var body: some View {
        NavigationSplitView {
            SettingsSidebar(settings: $settings)
                .navigationSplitViewColumnWidth(min: 280, ideal: 300, max: 360)
        } detail: {
            VStack(spacing: 0) {
                HeaderBar(
                    sourceDirectory: sourceDirectory,
                    isRunning: processor.isRunning,
                    imageCount: processor.items.count,
                    onChooseFolder: { showImporter = true },
                    onScan: scan,
                    onRun: run,
                    onCancel: { processor.cancel() },
                    onRevealOutput: revealOutput
                )

                Divider()

                if sourceDirectory == nil {
                    EmptyStateView(onChooseFolder: { showImporter = true })
                } else {
                    ResultsPane(processor: processor)
                }
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .onAppear {
            restoreBookmark()
        }
        .onDisappear {
            releaseSourceAccess()
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        adoptSourceDirectory(url)
    }

    private func adoptSourceDirectory(_ url: URL) {
        releaseSourceAccess()
        isAccessingSource = url.startAccessingSecurityScopedResource()

        if let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(bookmark, forKey: "sourceBookmark")
        }

        sourceDirectory = url
        processor.scan(sourceDirectory: url, settings: settings)
    }

    private func restoreBookmark() {
        guard let data = UserDefaults.standard.data(forKey: "sourceBookmark") else { return }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return }
        adoptSourceDirectory(url)
    }

    private func releaseSourceAccess() {
        if isAccessingSource, let sourceDirectory {
            sourceDirectory.stopAccessingSecurityScopedResource()
        }
        isAccessingSource = false
    }

    private func scan() {
        guard let sourceDirectory else { return }
        processor.scan(sourceDirectory: sourceDirectory, settings: settings)
    }

    private func run() {
        guard let sourceDirectory else { return }
        Task {
            await processor.run(sourceDirectory: sourceDirectory, settings: settings)
        }
    }

    private func revealOutput() {
        guard let output = processor.outputDirectory else { return }
        NSWorkspace.shared.activateFileViewerSelecting([output])
    }
}

private struct HeaderBar: View {
    let sourceDirectory: URL?
    let isRunning: Bool
    let imageCount: Int
    let onChooseFolder: () -> Void
    let onScan: () -> Void
    let onRun: () -> Void
    let onCancel: () -> Void
    let onRevealOutput: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("AutoCropper")
                    .font(.title2.weight(.semibold))
                Text(sourceDirectory?.path ?? "Choose a folder of portraits to begin")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Text(AppVersion.displayName)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.5), in: Capsule())

            Spacer()

            if imageCount > 0 {
                Text("\(imageCount) images")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.5), in: Capsule())
            }

            Button("Choose Folder…", action: onChooseFolder)
                .disabled(isRunning)

            Button("Rescan", action: onScan)
                .disabled(sourceDirectory == nil || isRunning)

            if isRunning {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            } else {
                Button("Crop All") {
                    onRun()
                }
                .buttonStyle(.borderedProminent)
                .disabled(sourceDirectory == nil || imageCount == 0)
                .keyboardShortcut(.defaultAction)
            }

            Button("Show Output", action: onRevealOutput)
                .disabled(sourceDirectory == nil)
        }
        .padding(16)
    }
}

private struct EmptyStateView: View {
    let onChooseFolder: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Point AutoCropper at a folder of portraits")
                .font(.title3.weight(.medium))
            Text("Originals stay untouched. Cropped images are written to a new nested folder.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Choose Folder…", action: onChooseFolder)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
