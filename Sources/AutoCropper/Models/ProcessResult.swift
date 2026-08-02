import Foundation
import CoreGraphics

enum ProcessStatus: String, Codable {
    case pending
    case processing
    case succeeded
    case skipped
    case failed
}

struct ProcessItem: Identifiable, Equatable {
    let id: URL
    let sourceURL: URL
    var status: ProcessStatus = .pending
    var message: String?
    var outputURL: URL?
    var subjectFound: Bool = false
}

struct CropDebugInfo {
    var subjectRect: CGRect?
    var cropRect: CGRect
    var usedFaceDetection: Bool
}
