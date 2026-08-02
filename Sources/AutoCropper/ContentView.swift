import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var processor = BatchProcessor()
    @StateObject private var bestOf = BestOfProcessor()
    @StateObject private var presets = PresetStore()
    @State private var settings = CropSettings()
    @State private var sourceDirectory: URL?
    @State private var showImporter = false
    /// Keeps security-scoped access alive for the selected folder (HD / memory card).
    @State private var isAccessingSource = false
    @Environment(\.openWindow) private var openWindow

    private var isBusy: Bool {
        processor.isRunning || bestOf.isRunning
    }

    private var previewURL: URL? {
        processor.items.first?.sourceURL ?? bestOf.items.first?.sourceURL
    }

    var body: some View {
        NavigationSplitView {
            SettingsSidebar(
                settings: $settings,
                presets: presets,
                previewImageURL: previewURL
            )
                .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 420)
        } detail: {
            VStack(spacing: 0) {
                HeaderBar(
                    sourceDirectory: sourceDirectory,
                    isRunning: isBusy,
                    imageCount: processor.items.count,
                    schoolEnabled: settings.schoolSelectEnabled,
                    hasSelection: bestOf.hasSelection,
                    onChooseFolder: { showImporter = true },
                    onScan: scan,
                    onSelectBest: selectBest,
                    onCropSelected: cropSelected,
                    onRun: runCropAll,
                    onCancel: cancel,
                    onRevealOutput: revealOutput,
                    onRevealSelected: revealSelected,
                    onHelp: { openWindow(id: "help") }
                )

                Divider()

                if sourceDirectory == nil {
                    EmptyStateView(
                        onChooseFolder: { showImporter = true },
                        onHelp: { openWindow(id: "help") }
                    )
                } else {
                    ResultsPane(
                        processor: processor,
                        bestOf: bestOf,
                        showSchoolResults: settings.schoolSelectEnabled
                    )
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
        bestOf.reset()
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
        bestOf.reset()
        processor.scan(sourceDirectory: sourceDirectory, settings: settings)
    }

    private func selectBest() {
        guard let sourceDirectory else { return }
        Task {
            await bestOf.selectBest(sourceDirectory: sourceDirectory, settings: settings)
        }
    }

    private func cropSelected() {
        guard let sourceDirectory else { return }
        Task {
            await bestOf.cropSelected(sourceDirectory: sourceDirectory, settings: settings)
        }
    }

    private func runCropAll() {
        guard let sourceDirectory else { return }
        Task {
            await processor.run(sourceDirectory: sourceDirectory, settings: settings)
        }
    }

    private func cancel() {
        processor.cancel()
        bestOf.cancel()
    }

    private func revealOutput() {
        guard let output = processor.outputDirectory
            ?? sourceDirectory?.appendingPathComponent(settings.resolvedOutputFolderName) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([output])
    }

    private func revealSelected() {
        guard let selected = bestOf.selectedDirectory
            ?? sourceDirectory?.appendingPathComponent(settings.resolvedSelectedFolderName) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([selected])
    }
}

private struct HeaderBar: View {
    let sourceDirectory: URL?
    let isRunning: Bool
    let imageCount: Int
    let schoolEnabled: Bool
    let hasSelection: Bool
    let onChooseFolder: () -> Void
    let onScan: () -> Void
    let onSelectBest: () -> Void
    let onCropSelected: () -> Void
    let onRun: () -> Void
    let onCancel: () -> Void
    let onRevealOutput: () -> Void
    let onRevealSelected: () -> Void
    let onHelp: () -> Void

    var body: some View {
        HStack(spacing: 10) {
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

            if schoolEnabled {
                if isRunning {
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Select Best", action: onSelectBest)
                        .disabled(sourceDirectory == nil || imageCount == 0)
                    Button("Crop Selected", action: onCropSelected)
                        .buttonStyle(.borderedProminent)
                        .disabled(!hasSelection)
                    Button("Crop All", action: onRun)
                        .disabled(sourceDirectory == nil || imageCount == 0)
                }
                Button("Show Selected", action: onRevealSelected)
                    .disabled(sourceDirectory == nil)
            } else if isRunning {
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

            Button(action: onHelp) {
                Image(systemName: "questionmark.circle")
            }
            .help("AutoCropper Help")
        }
        .padding(16)
    }
}

private struct EmptyStateView: View {
    let onChooseFolder: () -> Void
    let onHelp: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Point AutoCropper at a folder of portraits")
                .font(.title3.weight(.medium))
            Text("Originals stay untouched. For school shoots, Select Best groups each kid and keeps your top smiles.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: 12) {
                Button("Choose Folder…", action: onChooseFolder)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button("Help", action: onHelp)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
