import Foundation

enum SelectionStatus: String, Codable {
    case pending
    case analyzing
    case selected
    case notSelected
    case noFace
    case failed
    case cropped
}

struct ScoredImageItem: Identifiable, Equatable {
    let id: URL
    let sourceURL: URL
    var subjectID: Int
    var subjectLabel: String
    var score: Double?
    var eyesOpen: Double?
    var smile: Double?
    var status: SelectionStatus = .pending
    var message: String?
    var selectedCopyURL: URL?
    var croppedURL: URL?
    var rankInSubject: Int?
    /// User explicitly starred/unstarred in the review grid.
    var userOverride: Bool = false
}

struct SubjectGroupSummary: Identifiable, Equatable {
    let id: Int
    /// Folder-safe id like Subject_001 (stable).
    var folderKey: String
    /// Display name (editable); defaults to folderKey.
    var displayName: String
    var imageCount: Int
    var selectedCount: Int
    var bestScore: Double?
    var needsRetake: Bool

    var label: String { displayName }
}

enum FolderNames {
    static func sanitize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\0", with: "")
        return cleaned.isEmpty ? "Untitled" : cleaned
    }
}
