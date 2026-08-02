import SwiftUI

struct SettingsSidebar: View {
    @Binding var settings: CropSettings

    var body: some View {
        Form {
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
                    Text("Space kept above the face / head.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading) {
                    Text("Padding  \(settings.padding.formatted(.percent.precision(.fractionLength(0))))")
                    Slider(value: $settings.padding, in: 0...0.8)
                    Text("Margin around the detected subject.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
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

                    if settings.sessionSubjectCount == .multiple {
                        VStack(alignment: .leading) {
                            Text("Session gap  \(Int(settings.sessionGapSeconds))s")
                            Slider(value: $settings.sessionGapSeconds, in: 10...180, step: 5)
                            Text("New subject when capture time jumps by more than this.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading) {
                        Text("Minimum score  \(Int(settings.minimumScore))")
                        Slider(value: $settings.minimumScore, in: 0...80, step: 1)
                        Text("Frames below this score never make the cut.")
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
                    TextField(
                        "px",
                        value: $settings.maxLongEdge,
                        format: .number
                    )
                    .frame(width: 80)
                    .multilineTextAlignment(.trailing)
                }
                Text("Set to 0 to keep the cropped resolution.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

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
    }
}
