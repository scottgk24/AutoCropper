import Foundation
import CoreGraphics

enum AspectPreset: String, CaseIterable, Identifiable, Codable {
    case square = "1:1"
    case portrait45 = "4:5"
    case portrait23 = "2:3"
    case portrait57 = "5:7"
    case portrait35 = "3:5"
    case landscape169 = "16:9"
    case custom = "Custom"

    var id: String { rawValue }

    var displayName: String { rawValue }

    /// Width ÷ height. `nil` for custom (use CropSettings.customAspect*).
    var ratio: CGFloat? {
        switch self {
        case .square: return 1
        case .portrait45: return 4.0 / 5.0
        case .portrait23: return 2.0 / 3.0
        case .portrait57: return 5.0 / 7.0
        case .portrait35: return 3.0 / 5.0
        case .landscape169: return 16.0 / 9.0
        case .custom: return nil
        }
    }
}

enum OutputFormat: String, CaseIterable, Identifiable, Codable {
    case jpeg = "JPEG"
    case png = "PNG"
    case heic = "HEIC"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        }
    }

    var utTypeIdentifier: String {
        switch self {
        case .jpeg: return "public.jpeg"
        case .png: return "public.png"
        case .heic: return "public.heic"
        }
    }
}

enum SubjectMode: String, CaseIterable, Identifiable, Codable {
    case faces = "Faces"
    case people = "People"
    case facesThenPeople = "Faces, then people"

    var id: String { rawValue }
}

struct CropSettings: Codable, Equatable {
    var aspectPreset: AspectPreset = .portrait45
    var customAspectWidth: Double = 4
    var customAspectHeight: Double = 5

    /// Extra space above the subject, as a fraction of subject height (e.g. 0.35 ≈ classic headroom).
    var headroom: Double = 0.35

    /// Padding around the subject bounding box, as a fraction of the larger subject side.
    var padding: Double = 0.25

    /// Vertical placement of the subject within the crop (0 = top, 0.5 = center, ~0.33 = rule of thirds).
    var verticalBias: Double = 0.38

    var subjectMode: SubjectMode = .facesThenPeople

    /// Longest edge of the output image in pixels. 0 = keep source resolution (crop only).
    var maxLongEdge: Int = 2000

    var outputFormat: OutputFormat = .jpeg
    var jpegQuality: Double = 0.92

    /// Nested folder name created inside the source directory.
    var outputFolderName: String = "AutoCropped"

    var includeSubdirectories: Bool = false

    // MARK: School best-of selection

    var schoolSelectEnabled: Bool = true
    /// How many top-scoring frames to keep per subject.
    var keepTopN: Int = 3
    /// Seconds of capture-time gap that starts a new subject session.
    var sessionGapSeconds: Double = 45
    /// Frames below this composite score (0–100) never make the cut.
    var minimumScore: Double = 35
    /// Nested folder for selected winners.
    var selectedFolderName: String = "Selected"

    var resolvedAspectRatio: CGFloat {
        if let ratio = aspectPreset.ratio {
            return ratio
        }
        let w = max(customAspectWidth, 0.01)
        let h = max(customAspectHeight, 0.01)
        return CGFloat(w / h)
    }

    var resolvedSelectedFolderName: String {
        let name = selectedFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Selected" : name
    }

    var resolvedOutputFolderName: String {
        let name = outputFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "AutoCropped" : name
    }

    var skipFolderNames: [String] {
        [resolvedOutputFolderName, resolvedSelectedFolderName]
    }
}
