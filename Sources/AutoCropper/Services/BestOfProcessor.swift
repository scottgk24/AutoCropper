import Foundation
import Combine
@preconcurrency import Vision

@MainActor
final class BestOfProcessor: ObservableObject {
    @Published var items: [ScoredImageItem] = []
    @Published var subjects: [SubjectGroupSummary] = []
    @Published var isRunning = false
    @Published var phaseLabel: String = ""
    @Published var processedCount = 0
    @Published var totalCount = 0
    @Published var selectedDirectory: URL?
    @Published var selectedCount = 0
    @Published var subjectCount = 0
    @Published var reviewReady = false

    private var cancelRequested = false
    private let analyzer = FaceAnalyzer()
    private let detector = SubjectDetector()
    private var sourceDirectory: URL?
    private var lastSettings: CropSettings?

    var progress: Double {
        guard totalCount > 0 else { return 0 }
        return Double(processedCount) / Double(totalCount)
    }

    var hasSelection: Bool {
        items.contains { $0.status == .selected }
    }

    var retakeSubjects: [SubjectGroupSummary] {
        subjects.filter(\.needsRetake)
    }

    func cancel() {
        cancelRequested = true
    }

    func reset() {
        cancelRequested = false
        items = []
        subjects = []
        processedCount = 0
        totalCount = 0
        selectedCount = 0
        subjectCount = 0
        selectedDirectory = nil
        phaseLabel = ""
        reviewReady = false
        sourceDirectory = nil
        lastSettings = nil
    }

    func selectBest(sourceDirectory: URL, settings: CropSettings) async {
        guard !isRunning else { return }
        isRunning = true
        cancelRequested = false
        defer {
            isRunning = false
            if !cancelRequested { phaseLabel = phaseLabel.isEmpty ? "" : phaseLabel }
        }

        reset()
        self.sourceDirectory = sourceDirectory
        self.lastSettings = settings
        let selectedRoot = sourceDirectory.appendingPathComponent(settings.resolvedSelectedFolderName, isDirectory: true)
        selectedDirectory = selectedRoot
        let isSingle = settings.sessionSubjectCount == .single

        let urls = ImageCatalog.collectImages(
            in: sourceDirectory,
            recursive: settings.includeSubdirectories,
            skipFolderNames: settings.skipFolderNames
        )
        totalCount = urls.count
        guard !urls.isEmpty else {
            phaseLabel = "No images found"
            return
        }

        phaseLabel = "Analyzing faces…"
        var analyses: [URL: FaceAnalysis] = [:]
        var prints: [URL: VNFeaturePrintObservation] = [:]
        var draftItems: [ScoredImageItem] = []

        for (index, url) in urls.enumerated() {
            if cancelRequested { break }
            phaseLabel = "Analyzing \(url.lastPathComponent)…"
            processedCount = index
            do {
                let result = try await analyzer.analyze(url: url)
                if let analysis = result.analysis {
                    analyses[url] = analysis
                    if let p = result.featurePrint { prints[url] = p }
                    draftItems.append(
                        ScoredImageItem(
                            id: url,
                            sourceURL: url,
                            subjectID: 0,
                            subjectLabel: "—",
                            score: analysis.scores.composite,
                            eyesOpen: analysis.scores.eyesOpen * 100,
                            smile: analysis.scores.smile * 100,
                            status: .analyzing,
                            message: String(format: "Score %.0f", analysis.scores.composite)
                        )
                    )
                } else {
                    draftItems.append(
                        ScoredImageItem(
                            id: url,
                            sourceURL: url,
                            subjectID: 0,
                            subjectLabel: "—",
                            status: .noFace,
                            message: "No face detected"
                        )
                    )
                }
            } catch {
                draftItems.append(
                    ScoredImageItem(
                        id: url,
                        sourceURL: url,
                        subjectID: 0,
                        subjectLabel: "—",
                        status: .failed,
                        message: error.localizedDescription
                    )
                )
            }
            items = draftItems
        }
        processedCount = urls.count
        if cancelRequested {
            phaseLabel = "Cancelled"
            return
        }

        let sessions: [SubjectSession]
        if isSingle {
            phaseLabel = "Ranking session…"
            sessions = [SubjectSession(id: 1, images: ImageCatalog.sortByCaptureTime(urls), representativePrint: nil)]
        } else {
            phaseLabel = "Matching faces…"
            sessions = SessionGrouper.group(
                urls: urls,
                analyses: analyses,
                prints: prints,
                analyzer: analyzer
            )
        }
        subjectCount = sessions.count

        var urlToSubject: [URL: SubjectSession] = [:]
        for session in sessions {
            for url in session.images { urlToSubject[url] = session }
        }

        phaseLabel = "Selecting top \(settings.keepTopN)…"
        do {
            if FileManager.default.fileExists(atPath: selectedRoot.path) {
                try FileManager.default.removeItem(at: selectedRoot)
            }
            try FileManager.default.createDirectory(at: selectedRoot, withIntermediateDirectories: true)
        } catch {
            phaseLabel = "Could not create Selected folder"
            items = draftItems
            return
        }

        var summaries: [SubjectGroupSummary] = []
        for session in sessions {
            let folderKey = isSingle ? "Session" : String(format: "Subject_%03d", session.id)
            let outputDir = isSingle
                ? selectedRoot
                : selectedRoot.appendingPathComponent(folderKey, isDirectory: true)
            if !isSingle {
                try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            }

            let ranked = session.images
                .compactMap { url -> (URL, Double)? in
                    guard let score = analyses[url]?.scores.composite, score >= settings.minimumScore else { return nil }
                    return (url, score)
                }
                .sorted { $0.1 > $1.1 }

            let bestScore = ranked.first?.1
            let needsRetake = (bestScore ?? 0) < settings.retakeScoreThreshold
                || ranked.isEmpty

            let chosen = Array(ranked.prefix(max(1, settings.keepTopN)))
            for (rank, entry) in chosen.enumerated() {
                let source = entry.0
                let destName = String(format: "%02d_", rank + 1)
                    + source.deletingPathExtension().lastPathComponent
                    + "." + source.pathExtension
                let dest = outputDir.appendingPathComponent(destName)
                if let idx = draftItems.firstIndex(where: { $0.id == source }) {
                    do {
                        try FileManager.default.copyItem(at: source, to: dest)
                        draftItems[idx].status = .selected
                        draftItems[idx].rankInSubject = rank + 1
                        draftItems[idx].selectedCopyURL = dest
                        draftItems[idx].message = String(format: "#%d · score %.0f", rank + 1, entry.1)
                    } catch {
                        draftItems[idx].status = .failed
                        draftItems[idx].message = error.localizedDescription
                    }
                }
            }

            summaries.append(
                SubjectGroupSummary(
                    id: session.id,
                    folderKey: folderKey,
                    displayName: folderKey,
                    imageCount: session.images.count,
                    selectedCount: chosen.count,
                    bestScore: bestScore,
                    needsRetake: needsRetake
                )
            )
        }

        for i in draftItems.indices {
            let url = draftItems[i].sourceURL
            if let session = urlToSubject[url] {
                let key = isSingle ? "Session" : String(format: "Subject_%03d", session.id)
                draftItems[i].subjectID = session.id
                draftItems[i].subjectLabel = key
            }
            if draftItems[i].status == .analyzing {
                if draftItems[i].score == nil {
                    draftItems[i].status = .noFace
                    draftItems[i].message = "No face detected"
                } else if let score = draftItems[i].score, score < settings.minimumScore {
                    draftItems[i].status = .notSelected
                    draftItems[i].message = String(format: "Below minimum (%.0f)", score)
                } else {
                    draftItems[i].status = .notSelected
                    draftItems[i].message = draftItems[i].score.map { String(format: "Score %.0f — not in top \(settings.keepTopN)", $0) } ?? "Not selected"
                }
            }
        }

        draftItems.sort {
            if $0.subjectID != $1.subjectID { return $0.subjectID < $1.subjectID }
            return ($0.score ?? -1) > ($1.score ?? -1)
        }

        items = draftItems
        subjects = summaries
        selectedCount = draftItems.filter { $0.status == .selected }.count
        reviewReady = true
        let retakes = summaries.filter(\.needsRetake).count
        if isSingle {
            phaseLabel = "Selected \(selectedCount) — review before cropping"
        } else if retakes > 0 {
            phaseLabel = "Selected \(selectedCount) across \(subjectCount) subjects · \(retakes) need retake"
        } else {
            phaseLabel = "Selected \(selectedCount) across \(subjectCount) subjects — review before cropping"
        }
    }

    /// Star / unstar a frame in the review grid and sync the Selected folder copy.
    func toggleSelection(_ id: URL) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              let settings = lastSettings,
              let selectedRoot = selectedDirectory else { return }

        var item = items[index]
        if item.status == .selected {
            if let copy = item.selectedCopyURL {
                try? FileManager.default.removeItem(at: copy)
            }
            item.status = .notSelected
            item.selectedCopyURL = nil
            item.rankInSubject = nil
            item.userOverride = true
            item.message = item.score.map { String(format: "Score %.0f — unstarred", $0) } ?? "Unstarred"
            items[index] = item
        } else if item.status == .notSelected || item.status == .noFace {
            let isSingle = settings.sessionSubjectCount == .single
            let subject = subjects.first { $0.id == item.subjectID }
            let folderName = subject.map { FolderNames.sanitize($0.displayName) }
                ?? (isSingle ? "Session" : item.subjectLabel)
            let outputDir = isSingle ? selectedRoot : selectedRoot.appendingPathComponent(folderName, isDirectory: true)
            try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            let destName = "manual_"
                + item.sourceURL.deletingPathExtension().lastPathComponent
                + "." + item.sourceURL.pathExtension
            let dest = outputDir.appendingPathComponent(destName)
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: item.sourceURL, to: dest)
                item.status = .selected
                item.selectedCopyURL = dest
                item.userOverride = true
                item.message = item.score.map { String(format: "Starred · score %.0f", $0) } ?? "Starred"
                items[index] = item
            } catch {
                items[index].message = error.localizedDescription
            }
        }
        refreshSubjectCounts()
        selectedCount = items.filter { $0.status == .selected }.count
    }

    func renameSubject(id: Int, to newName: String) {
        guard let sIndex = subjects.firstIndex(where: { $0.id == id }),
              let selectedRoot = selectedDirectory,
              let settings = lastSettings else { return }

        let sanitized = FolderNames.sanitize(newName)
        let old = subjects[sIndex]
        guard sanitized != old.displayName else { return }

        if settings.sessionSubjectCount == .multiple {
            let oldDir = selectedRoot.appendingPathComponent(FolderNames.sanitize(old.displayName), isDirectory: true)
            // Prefer folderKey path if rename hasn't happened yet on disk.
            let candidates = [
                selectedRoot.appendingPathComponent(old.displayName, isDirectory: true),
                selectedRoot.appendingPathComponent(old.folderKey, isDirectory: true),
                oldDir
            ]
            let newDir = selectedRoot.appendingPathComponent(sanitized, isDirectory: true)
            if let existing = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
               existing.path != newDir.path {
                try? FileManager.default.moveItem(at: existing, to: newDir)
            } else {
                try? FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
            }
            for i in items.indices where items[i].subjectID == id {
                items[i].subjectLabel = sanitized
                if let copy = items[i].selectedCopyURL {
                    let updated = newDir.appendingPathComponent(copy.lastPathComponent)
                    if copy.path != updated.path, FileManager.default.fileExists(atPath: copy.path) {
                        try? FileManager.default.moveItem(at: copy, to: updated)
                        items[i].selectedCopyURL = updated
                    }
                }
            }
        }

        subjects[sIndex].displayName = sanitized
    }

    func cropSelected(sourceDirectory: URL, settings: CropSettings) async {
        guard !isRunning else { return }
        let selected = items.filter { $0.status == .selected }
        guard !selected.isEmpty else { return }

        isRunning = true
        cancelRequested = false
        defer { isRunning = false; phaseLabel = "" }

        let outputRoot = sourceDirectory.appendingPathComponent(settings.resolvedOutputFolderName, isDirectory: true)
        let isSingle = settings.sessionSubjectCount == .single
        do {
            try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        } catch {
            phaseLabel = "Could not create crop folder"
            return
        }

        totalCount = selected.count
        processedCount = 0
        phaseLabel = "Cropping selected…"

        for (offset, item) in selected.enumerated() {
            if cancelRequested { break }
            processedCount = offset
            phaseLabel = "Cropping \(item.sourceURL.lastPathComponent)…"
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            let source = item.selectedCopyURL ?? item.sourceURL
            let destName = item.sourceURL.deletingPathExtension().lastPathComponent
                + "_cropped." + settings.outputFormat.fileExtension

            let destination: URL
            if isSingle {
                destination = outputRoot.appendingPathComponent(destName)
            } else {
                let subject = subjects.first { $0.id == item.subjectID }
                let folder = FolderNames.sanitize(subject?.displayName ?? item.subjectLabel)
                destination = outputRoot.appendingPathComponent(folder, isDirectory: true)
                    .appendingPathComponent(destName)
            }

            do {
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let result = try await ImagePipeline.cropAndWrite(
                    sourceURL: source,
                    destinationURL: destination,
                    settings: settings,
                    detector: detector
                )
                items[index].status = .cropped
                items[index].croppedURL = destination
                items[index].message = result.subjectFound ? "Cropped · subject locked" : "Cropped · center fallback"
            } catch {
                items[index].status = .failed
                items[index].message = error.localizedDescription
            }
        }
        processedCount = selected.count
        phaseLabel = "Crop finished"
    }

    private func refreshSubjectCounts() {
        for i in subjects.indices {
            let id = subjects[i].id
            subjects[i].selectedCount = items.filter { $0.subjectID == id && $0.status == .selected }.count
            subjects[i].bestScore = items
                .filter { $0.subjectID == id }
                .compactMap(\.score)
                .max()
            if let settings = lastSettings {
                subjects[i].needsRetake = (subjects[i].bestScore ?? 0) < settings.retakeScoreThreshold
            }
        }
    }
}
