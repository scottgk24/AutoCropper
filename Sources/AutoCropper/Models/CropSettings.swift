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
}

enum SubjectMode: String, CaseIterable, Identifiable, Codable {
    case faces = "Faces"
    case people = "People"
    case facesThenPeople = "Faces, then people"

    var id: String { rawValue }
}

enum SessionSubjectCount: String, CaseIterable, Identifiable, Codable {
    case single = "Single subject"
    case multiple = "Multiple subjects"

    var id: String { rawValue }

    var helpText: String {
        switch self {
        case .single:
            return "Portrait or family session — keep top N in one folder, no per-person split."
        case .multiple:
            return "School line — group by face match into separate subject folders."
        }
    }
}

struct CropSettings: Codable, Equatable {
    var aspectPreset: AspectPreset = .portrait45
    var customAspectWidth: Double = 4
    var customAspectHeight: Double = 5
    var headroom: Double = 0.35
    var padding: Double = 0.25
    var verticalBias: Double = 0.38
    var subjectMode: SubjectMode = .facesThenPeople
    var maxLongEdge: Int = 2000
    var outputFormat: OutputFormat = .jpeg
    var jpegQuality: Double = 0.92
    var outputFolderName: String = "AutoCropped"
    var includeSubdirectories: Bool = false

    var schoolSelectEnabled: Bool = true
    var sessionSubjectCount: SessionSubjectCount = .multiple
    var keepTopN: Int = 3
    var minimumScore: Double = 35
    /// If a subject's best frame scores below this, flag for retake.
    var retakeScoreThreshold: Double = 50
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

/// Named snapshot of crop + select settings.
struct SettingsPreset: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var settings: CropSettings

    static let builtIn: [SettingsPreset] = [
        SettingsPreset(
            id: UUID(uuidString: "A1111111-1111-1111-1111-111111111111")!,
            name: "School 4×5",
            settings: {
                var s = CropSettings()
                s.aspectPreset = .portrait45
                s.headroom = 0.35
                s.padding = 0.25
                s.verticalBias = 0.38
                s.sessionSubjectCount = .multiple
                s.keepTopN = 3
                s.maxLongEdge = 2000
                return s
            }()
        ),
        SettingsPreset(
            id: UUID(uuidString: "A2222222-2222-2222-2222-222222222222")!,
            name: "Yearbook headshot",
            settings: {
                var s = CropSettings()
                s.aspectPreset = .portrait45
                s.headroom = 0.22
                s.padding = 0.12
                s.verticalBias = 0.36
                s.sessionSubjectCount = .multiple
                s.keepTopN = 2
                s.maxLongEdge = 1600
                return s
            }()
        ),
        SettingsPreset(
            id: UUID(uuidString: "A3333333-3333-3333-3333-333333333333")!,
            name: "Family 5×7",
            settings: {
                var s = CropSettings()
                s.aspectPreset = .portrait57
                s.headroom = 0.40
                s.padding = 0.35
                s.verticalBias = 0.40
                s.sessionSubjectCount = .single
                s.keepTopN = 5
                s.maxLongEdge = 3000
                return s
            }()
        )
    ]
}

@MainActor
final class PresetStore: ObservableObject {
    @Published private(set) var customPresets: [SettingsPreset] = []

    private let key = "customCropPresets"

    init() {
        load()
    }

    var allPresets: [SettingsPreset] {
        SettingsPreset.builtIn + customPresets
    }

    func apply(_ preset: SettingsPreset, to settings: inout CropSettings) {
        let selectEnabled = settings.schoolSelectEnabled
        let selectedFolder = settings.selectedFolderName
        let outputFolder = settings.outputFolderName
        settings = preset.settings
        settings.schoolSelectEnabled = selectEnabled
        settings.selectedFolderName = selectedFolder
        settings.outputFolderName = outputFolder
    }

    func saveCurrent(_ settings: CropSettings, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let preset = SettingsPreset(id: UUID(), name: trimmed, settings: settings)
        customPresets.append(preset)
        persist()
    }

    func deleteCustom(id: UUID) {
        customPresets.removeAll { $0.id == id }
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([SettingsPreset].self, from: data) else {
            return
        }
        customPresets = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(customPresets) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
