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
}

struct SubjectGroupSummary: Identifiable, Equatable {
    let id: Int
    var label: String
    var imageCount: Int
    var selectedCount: Int
}
