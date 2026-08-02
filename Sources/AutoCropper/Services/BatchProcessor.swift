import Foundation
import Combine

@MainActor
final class BatchProcessor: ObservableObject {
    @Published var items: [ProcessItem] = []
    @Published var isRunning = false
    @Published var processedCount = 0
    @Published var successCount = 0
    @Published var failureCount = 0
    @Published var skippedCount = 0
    @Published var currentFileName: String?
    @Published var outputDirectory: URL?

    private var cancelRequested = false
    private let detector = SubjectDetector()

    var progress: Double {
        guard !items.isEmpty else { return 0 }
        return Double(processedCount) / Double(items.count)
    }

    func scan(sourceDirectory: URL, settings: CropSettings) {
        cancelRequested = false
        let folder = settings.outputFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = folder.isEmpty ? "AutoCropped" : folder
        outputDirectory = sourceDirectory.appendingPathComponent(name, isDirectory: true)
        let urls = collectImages(
            in: sourceDirectory,
            recursive: settings.includeSubdirectories,
            skipFolderName: name
        )
        items = urls.map { ProcessItem(id: $0, sourceURL: $0) }
        processedCount = 0
        successCount = 0
        failureCount = 0
        skippedCount = 0
        currentFileName = nil
    }

    func cancel() {
        cancelRequested = true
    }

    func run(sourceDirectory: URL, settings: CropSettings) async {
        guard !isRunning else { return }
        isRunning = true
        cancelRequested = false
        defer {
            isRunning = false
            currentFileName = nil
        }

        scan(sourceDirectory: sourceDirectory, settings: settings)
        guard let outputRoot = outputDirectory else { return }

        do {
            try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        } catch {
            for index in items.indices {
                items[index].status = .failed
                items[index].message = "Could not create output folder: \(error.localizedDescription)"
            }
            failureCount = items.count
            processedCount = items.count
            return
        }

        for index in items.indices {
            if cancelRequested {
                for j in index..<items.count where items[j].status == .pending {
                    items[j].status = .skipped
                    items[j].message = "Cancelled"
                    skippedCount += 1
                    processedCount += 1
                }
                break
            }

            let source = items[index].sourceURL
            currentFileName = source.lastPathComponent
            items[index].status = .processing

            let relative = relativePath(for: source, under: sourceDirectory)
            let destName = source.deletingPathExtension().lastPathComponent
                + "_cropped."
                + settings.outputFormat.fileExtension
            let destination = outputRoot
                .appendingPathComponent(relative)
                .deletingLastPathComponent()
                .appendingPathComponent(destName)

            // Never write into / overwrite originals.
            if destination.path == source.path {
                items[index].status = .failed
                items[index].message = "Refused to overwrite original"
                failureCount += 1
                processedCount += 1
                continue
            }

            do {
                let result = try await ImagePipeline.cropAndWrite(
                    sourceURL: source,
                    destinationURL: destination,
                    settings: settings,
                    detector: detector
                )
                items[index].status = .succeeded
                items[index].outputURL = destination
                items[index].subjectFound = result.subjectFound
                items[index].message = result.subjectFound ? "Subject locked" : "No subject — center crop"
                successCount += 1
            } catch {
                items[index].status = .failed
                items[index].message = error.localizedDescription
                failureCount += 1
            }
            processedCount += 1
        }
    }

    private func collectImages(in directory: URL, recursive: Bool, skipFolderName: String) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []

        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let url as URL in enumerator {
            if !recursive {
                // Only top-level files.
                let parent = url.deletingLastPathComponent().standardizedFileURL
                if parent != directory.standardizedFileURL {
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        enumerator.skipDescendants()
                    }
                    continue
                }
            }

            // Skip anything already inside the output folder to avoid re-processing outputs.
            if url.pathComponents.contains(where: { $0.caseInsensitiveCompare(skipFolderName) == .orderedSame }) {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                continue
            }

            if ImagePipeline.isSupportedImage(url) {
                results.append(url)
            }
        }

        return results.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func relativePath(for file: URL, under root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        if filePath.hasPrefix(rootPath) {
            let slice = String(filePath.dropFirst(rootPath.count))
            return slice.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        return file.lastPathComponent
    }
}
