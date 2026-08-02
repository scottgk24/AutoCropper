import Foundation
@preconcurrency import Vision

struct TimedImage {
    let url: URL
    let date: Date?
}

struct SubjectSession: Identifiable {
    let id: Int
    var images: [URL]
    var representativePrint: VNFeaturePrintObservation?
}

/// Groups school portraits into subject sessions using capture-time gaps,
/// with face feature-print merge/split as a safety net.
enum SessionGrouper {
    /// Face-print distances below this → treat adjacent sessions as the same kid.
    static let mergeDistance: Float = 0.55
    /// Within a time session, a jump above this vs the session prototype → start a new subject.
    static let splitDistance: Float = 0.85

    static func group(
        urls: [URL],
        sessionGapSeconds: TimeInterval,
        analyses: [URL: FaceAnalysis],
        prints: [URL: VNFeaturePrintObservation],
        analyzer: FaceAnalyzer
    ) -> [SubjectSession] {
        _ = analyses
        let sorted = ImageCatalog.sortByCaptureTime(urls)
        guard !sorted.isEmpty else { return [] }

        // 1) Split by time gap.
        var timeSessions: [[URL]] = [[sorted[0]]]
        for i in 1..<sorted.count {
            let prev = sorted[i - 1]
            let curr = sorted[i]
            let prevDate = ImageCatalog.captureDate(for: prev)
            let currDate = ImageCatalog.captureDate(for: curr)
            if let p = prevDate, let c = currDate, c.timeIntervalSince(p) > sessionGapSeconds {
                timeSessions.append([curr])
            } else {
                timeSessions[timeSessions.count - 1].append(curr)
            }
        }

        // 2) Within each time session, split on dissimilar faces in sequence.
        var splitSessions: [[URL]] = []
        for session in timeSessions {
            splitSessions.append(contentsOf: splitByFace(session, prints: prints, analyzer: analyzer))
        }

        // 3) Merge adjacent sessions with very similar faces (long pause, same kid).
        var merged: [[URL]] = []
        for session in splitSessions {
            guard let last = merged.last,
                  let lastPrint = representativePrint(for: last, prints: prints),
                  let nextPrint = representativePrint(for: session, prints: prints) else {
                merged.append(session)
                continue
            }
            let d = analyzer.distance(lastPrint, nextPrint)
            if d <= mergeDistance {
                merged[merged.count - 1].append(contentsOf: session)
            } else {
                merged.append(session)
            }
        }

        return merged.enumerated().map { index, images in
            SubjectSession(
                id: index + 1,
                images: images,
                representativePrint: representativePrint(for: images, prints: prints)
            )
        }
    }

    private static func splitByFace(
        _ urls: [URL],
        prints: [URL: VNFeaturePrintObservation],
        analyzer: FaceAnalyzer
    ) -> [[URL]] {
        guard !urls.isEmpty else { return [] }
        var groups: [[URL]] = [[urls[0]]]
        var prototype = prints[urls[0]]

        for url in urls.dropFirst() {
            guard let print = prints[url], let proto = prototype else {
                // No face print — keep in current group (likely failed detection).
                groups[groups.count - 1].append(url)
                continue
            }
            let d = analyzer.distance(proto, print)
            if d > splitDistance {
                groups.append([url])
                prototype = print
            } else {
                groups[groups.count - 1].append(url)
                // Slowly refresh prototype toward recent frames.
                prototype = print
            }
        }
        return groups
    }

    private static func representativePrint(
        for urls: [URL],
        prints: [URL: VNFeaturePrintObservation]
    ) -> VNFeaturePrintObservation? {
        // Prefer a mid-sequence frame that has a print.
        let mid = urls.count / 2
        let order = Array(mid..<urls.count) + Array(0..<mid)
        for i in order {
            if let p = prints[urls[i]] { return p }
        }
        return nil
    }
}
