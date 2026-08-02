import SwiftUI

struct SettingsSidebar: View {
    @Binding var settings: CropSettings
    @ObservedObject var presets: PresetStore
    var previewImageURL: URL?
    @State private var newPresetName = ""
    @State private var showSavePreset = false

    var body: some View {
        Form {
            Section("Presets") {
                ForEach(presets.allPresets) { preset in
                    Button(preset.name) {
                        presets.apply(preset, to: &settings)
                    }
                }
                Button("Save current as preset…") {
                    showSavePreset = true
                }
            }

            Section("Crop shape") {
                Picker("Aspect ratio", selection: $settings.aspectPreset) {
                    ForEach(AspectPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                if settings.aspectPreset == .custom {
                    HStack {
                        TextField("W", value: $settings.customAspectWidth, format: .number)
                        Text(":")
                        TextField("H", value: $settings.customAspectHeight, format: .number)
                    }
                }
            }

            Section("Subject framing") {
                Picker("Detect", selection: $settings.subjectMode) {
                    ForEach(SubjectMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                VStack(alignment: .leading) {
                    Text("Headroom  \(settings.headroom.formatted(.percent.precision(.fractionLength(0))))")
                    Slider(value: $settings.headroom, in: 0...0.8)
                }
                VStack(alignment: .leading) {
                    Text("Padding  \(settings.padding.formatted(.percent.precision(.fractionLength(0))))")
                    Slider(value: $settings.padding, in: 0...0.8)
                }
                VStack(alignment: .leading) {
                    Text("Vertical placement")
                    Slider(value: $settings.verticalBias, in: 0.2...0.6)
                    HStack {
                        Text("Higher").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text("Lower").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                CropPreviewView(imageURL: previewImageURL, settings: settings)
            }

            Section("Best-of select") {
                Toggle("Select best photos", isOn: $settings.schoolSelectEnabled)
                if settings.schoolSelectEnabled {
                    Picker("Session type", selection: $settings.sessionSubjectCount) {
                        ForEach(SessionSubjectCount.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    Text(settings.sessionSubjectCount.helpText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Stepper(value: $settings.keepTopN, in: 1...20) {
                        Text(
                            settings.sessionSubjectCount == .single
                                ? "Keep top \(settings.keepTopN)"
                                : "Keep top \(settings.keepTopN) per subject"
                        )
                    }

                    VStack(alignment: .leading) {
                        Text("Minimum score  \(Int(settings.minimumScore))")
                        Slider(value: $settings.minimumScore, in: 0...80, step: 1)
                    }
                    VStack(alignment: .leading) {
                        Text("Retake if best below  \(Int(settings.retakeScoreThreshold))")
                        Slider(value: $settings.retakeScoreThreshold, in: 20...80, step: 1)
                        Text("Subjects whose best frame is under this score are flagged for a reshoot.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if settings.sessionSubjectCount == .multiple {
                        Text("Subjects are grouped by face match (not a time gap).")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Selected folder", text: $settings.selectedFolderName)
                }
            }

            Section("Output") {
                TextField("Crop folder name", text: $settings.outputFolderName)
                Picker("Format", selection: $settings.outputFormat) {
                    ForEach(OutputFormat.allCases) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                if settings.outputFormat != .png {
                    VStack(alignment: .leading) {
                        Text("Quality  \(Int(settings.jpegQuality * 100))%")
                        Slider(value: $settings.jpegQuality, in: 0.5...1.0)
                    }
                }
                HStack {
                    Text("Max long edge")
                    Spacer()
                    TextField("px", value: $settings.maxLongEdge, format: .number)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                }
                Toggle("Include subfolders", isOn: $settings.includeSubdirectories)
            }

            Section {
                Text("Originals are never modified. Winners go into “\(settings.resolvedSelectedFolderName)”; crops go into “\(settings.resolvedOutputFolderName)”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(.top, 4)
        .alert("Save preset", isPresented: $showSavePreset) {
            TextField("Name", text: $newPresetName)
            Button("Save") {
                presets.saveCurrent(settings, name: newPresetName)
                newPresetName = ""
            }
            Button("Cancel", role: .cancel) { newPresetName = "" }
        } message: {
            Text("Save the current crop and select settings for reuse.")
        }
    }
}
