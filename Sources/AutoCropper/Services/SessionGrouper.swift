import Foundation
@preconcurrency import Vision

struct SubjectSession: Identifiable {
    let id: Int
    var images: [URL]
    var representativePrint: VNFeaturePrintObservation?
}

/// Groups school portraits primarily by face similarity (Vision feature prints).
/// Capture time only orders subjects and helps place no-face frames.
enum SessionGrouper {
    /// Distance at or below this → same person (feature-print space).
    static let matchDistance: Float = 0.62

    static func group(
        urls: [URL],
        analyses: [URL: FaceAnalysis],
        prints: [URL: VNFeaturePrintObservation],
        analyzer: FaceAnalyzer
    ) -> [SubjectSession] {
        _ = analyses
        let sorted = ImageCatalog.sortByCaptureTime(urls)
        guard !sorted.isEmpty else { return [] }

        struct Cluster {
            var urls: [URL]
            var prototype: VNFeaturePrintObservation
            var firstIndex: Int
        }

        var clusters: [Cluster] = []
        var noFace: [(index: Int, url: URL)] = []

        for (index, url) in sorted.enumerated() {
            guard let print = prints[url] else {
                noFace.append((index, url))
                continue
            }

            var bestIdx: Int?
            var bestDist: Float = .greatestFiniteMagnitude
            for (ci, cluster) in clusters.enumerated() {
                let d = analyzer.distance(cluster.prototype, print)
                if d < bestDist {
                    bestDist = d
                    bestIdx = ci
                }
            }

            if let bestIdx, bestDist <= matchDistance {
                clusters[bestIdx].urls.append(url)
                // Refresh prototype toward a recent clear match.
                if bestDist < matchDistance * 0.7 {
                    clusters[bestIdx].prototype = print
                }
            } else {
                clusters.append(Cluster(urls: [url], prototype: print, firstIndex: index))
            }
        }

        // Attach no-face frames to the nearest-in-time cluster (same shoot burst).
        for entry in noFace {
            if clusters.isEmpty {
                // Alone: invent a late unknown cluster after numbered subjects.
                continue
            }
            var bestIdx = 0
            var bestGap = Int.max
            for (ci, cluster) in clusters.enumerated() {
                let clusterIndexes = cluster.urls.compactMap { u in sorted.firstIndex(of: u) }
                guard let nearest = clusterIndexes.min(by: { abs($0 - entry.index) < abs($1 - entry.index) }) else {
                    continue
                }
                let gap = abs(nearest - entry.index)
                if gap < bestGap {
                    bestGap = gap
                    bestIdx = ci
                }
            }
            // Only attach if reasonably close in the sequence (within ~8 frames).
            if bestGap <= 8 {
                clusters[bestIdx].urls.append(entry.url)
            }
        }

        // Stable subject order = first appearance in the shoot.
        clusters.sort { $0.firstIndex < $1.firstIndex }

        var sessions = clusters.enumerated().map { index, cluster in
            SubjectSession(
                id: index + 1,
                images: ImageCatalog.sortByCaptureTime(cluster.urls),
                representativePrint: cluster.prototype
            )
        }

        // Leftover no-face images that never joined a cluster.
        let assigned = Set(sessions.flatMap(\.images))
        let orphans = sorted.filter { !assigned.contains($0) }
        if !orphans.isEmpty {
            sessions.append(
                SubjectSession(
                    id: sessions.count + 1,
                    images: orphans,
                    representativePrint: nil
                )
            )
        }

        return sessions
    }
}
