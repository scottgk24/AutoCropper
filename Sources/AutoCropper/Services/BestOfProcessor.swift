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

    private var cancelRequested = false
    private let analyzer = FaceAnalyzer()
    private let detector = SubjectDetector()

    var progress: Double {
        guard totalCount > 0 else { return 0 }
        return Double(processedCount) / Double(totalCount)
    }

    var hasSelection: Bool {
        items.contains { $0.status == .selected || $0.selectedCopyURL != nil }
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
    }

    /// Analyze, score, and copy top N winners into Selected/ (flat or Subject_XXX/).
    func selectBest(sourceDirectory: URL, settings: CropSettings) async {
        guard !isRunning else { return }
        isRunning = true
        cancelRequested = false
        defer {
            isRunning = false
            phaseLabel = ""
        }

        reset()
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
            if cancelRequested {
                break
            }
            phaseLabel = "Analyzing \(url.lastPathComponent)…"
            processedCount = index
            do {
                let result = try await analyzer.analyze(url: url)
                if let analysis = result.analysis {
                    analyses[url] = analysis
                    if let p = result.featurePrint {
                        prints[url] = p
                    }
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
                            score: nil,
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
            phaseLabel = "Grouping subjects…"
            sessions = SessionGrouper.group(
                urls: urls,
                sessionGapSeconds: settings.sessionGapSeconds,
                analyses: analyses,
                prints: prints,
                analyzer: analyzer
            )
        }
        subjectCount = sessions.count

        var urlToSubject: [URL: SubjectSession] = [:]
        for session in sessions {
            for url in session.images {
                urlToSubject[url] = session
            }
        }

        phaseLabel = "Selecting top \(settings.keepTopN)…"
        var winners: [URL: (rank: Int, dest: URL)] = [:]
        var summaries: [SubjectGroupSummary] = []

        do {
            if FileManager.default.fileExists(atPath: selectedRoot.path) {
                try FileManager.default.removeItem(at: selectedRoot)
            }
            try FileManager.default.createDirectory(at: selectedRoot, withIntermediateDirectories: true)
        } catch {
            phaseLabel = "Could not create Selected folder"
            for i in draftItems.indices {
                draftItems[i].status = .failed
                draftItems[i].message = error.localizedDescription
            }
            items = draftItems
            return
        }

        for session in sessions {
            let label = isSingle ? "Session" : String(format: "Subject_%03d", session.id)
            let outputDir: URL
            if isSingle {
                outputDir = selectedRoot
            } else {
                outputDir = selectedRoot.appendingPathComponent(label, isDirectory: true)
                try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            }

            let ranked = session.images
                .compactMap { url -> (URL, Double)? in
                    guard let score = analyses[url]?.scores.composite else { return nil }
                    guard score >= settings.minimumScore else { return nil }
                    return (url, score)
                }
                .sorted { $0.1 > $1.1 }

            let topN = max(1, settings.keepTopN)
            let chosen = Array(ranked.prefix(topN))
            for (rank, entry) in chosen.enumerated() {
                let source = entry.0
                let destName = String(format: "%02d_", rank + 1)
                    + source.deletingPathExtension().lastPathComponent
                    + "."
                    + source.pathExtension
                let dest = outputDir.appendingPathComponent(destName)
                do {
                    try FileManager.default.copyItem(at: source, to: dest)
                    winners[source] = (rank + 1, dest)
                } catch {
                    // Leave without selected copy; marked failed below.
                }
            }
            summaries.append(
                SubjectGroupSummary(
                    id: session.id,
                    label: label,
                    imageCount: session.images.count,
                    selectedCount: chosen.count
                )
            )
        }

        for i in draftItems.indices {
            let url = draftItems[i].sourceURL
            if let session = urlToSubject[url] {
                let label = isSingle ? "Session" : String(format: "Subject_%03d", session.id)
                draftItems[i].subjectID = session.id
                draftItems[i].subjectLabel = label
            }
            if draftItems[i].status == .noFace || draftItems[i].status == .failed {
                continue
            }
            if let win = winners[url] {
                draftItems[i].status = .selected
                draftItems[i].rankInSubject = win.rank
                draftItems[i].selectedCopyURL = win.dest
                let scoreText = draftItems[i].score.map { String(format: "%.0f", $0) } ?? "—"
                draftItems[i].message = "#\(win.rank) · score \(scoreText)"
            } else if draftItems[i].score == nil {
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

        draftItems.sort {
            if $0.subjectID != $1.subjectID { return $0.subjectID < $1.subjectID }
            return ($0.score ?? -1) > ($1.score ?? -1)
        }

        items = draftItems
        subjects = summaries
        selectedCount = winners.count
        if isSingle {
            phaseLabel = "Selected \(selectedCount) of \(urls.count) images"
        } else {
            phaseLabel = "Selected \(selectedCount) images across \(subjectCount) subjects"
        }
    }

    /// Crop only previously selected winners into AutoCropped/ (flat or Subject_XXX/).
    func cropSelected(sourceDirectory: URL, settings: CropSettings) async {
        guard !isRunning else { return }
        let selected = items.filter { $0.status == .selected || $0.selectedCopyURL != nil }
        guard !selected.isEmpty else { return }

        isRunning = true
        cancelRequested = false
        defer {
            isRunning = false
            phaseLabel = ""
        }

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
                + "_cropped."
                + settings.outputFormat.fileExtension

            let destination: URL
            if isSingle || item.subjectLabel == "Session" {
                destination = outputRoot.appendingPathComponent(destName)
            } else {
                let subjectFolder = item.subjectLabel.isEmpty || item.subjectLabel == "—"
                    ? String(format: "Subject_%03d", item.subjectID)
                    : item.subjectLabel
                destination = outputRoot
                    .appendingPathComponent(subjectFolder, isDirectory: true)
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
                items[index].message = result.subjectFound
                    ? "Cropped · subject locked"
                    : "Cropped · center fallback"
            } catch {
                items[index].status = .failed
                items[index].message = error.localizedDescription
            }
        }
        processedCount = selected.count
        phaseLabel = "Crop finished"
    }
}
