import SwiftUI

struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                section("Quick start") {
                    numberedStep(1, "Choose Folder…", "Point AutoCropper at a folder on your hard drive or a memory card that contains portraits.")
                    numberedStep(2, "Adjust settings", "Use the left sidebar to set aspect ratio, subject framing, and output options.")
                    numberedStep(3, "Crop All", "Processes every supported image. Originals are never changed.")
                    numberedStep(4, "Show Output", "Opens the nested results folder in Finder.")
                }

                section("Best-of selection") {
                    numberedStep(1, "Choose session type", "Single subject = one person or family (no folder split). Multiple subjects = school line (separate subject folders by face).")
                    numberedStep(2, "Set Keep top N + retake threshold", "How many frames to keep, and when to flag a subject for reshoot.")
                    numberedStep(3, "Select Best", "Scores eyes/smile/sharpness, groups people by face match, copies tentative winners into Selected/.")
                    numberedStep(4, "Review", "Star or unstar thumbnails, rename subjects (e.g. student names), check retake flags.")
                    numberedStep(5, "Crop Selected", "Crops only starred frames into AutoCropped/.")
                    bullet("Multiple subjects are grouped by face recognition first — you do not set a time buffer between kids.")
                    bullet("Use presets (School 4×5, Yearbook headshot, Family 5×7) or save your own.")
                    bullet("Crop preview in the sidebar updates as you change headroom, padding, and aspect.")
                    definition("Session type", "Single subject — flat Selected folder. Multiple subjects — one folder per person, matched by face.")
                    definition("Keep top N", "How many highest-scoring frames to keep (1–20).")
                    definition("Retake threshold", "If a subject’s best score is below this, they appear in the Retake banner.")
                    definition("Minimum score", "Composite score floor (0–100). Weak frames never auto-select.")
                    definition("Show Selected", "Reveals the Selected folder of winners in Finder.")
                }

                section("School photography tip") {
                    bullet("Shoot one student at a time when you can; face match still separates mixed sets.")
                    bullet("For a single client portrait session, use Single subject instead.")
                    bullet("Rename Subject_001 to the student name before cropping so delivery folders are ready.")
                }

                section("What AutoCropper does") {
                    bullet("Finds the main subject in each photo using Apple Vision (faces, then people).")
                    bullet("For school or portrait shoots, can rank frames by expression quality before cropping.")
                    bullet("Crops to your chosen aspect ratio while keeping the subject centered and in frame.")
                    bullet("Writes new files into nested folders (Selected / AutoCropped) inside the source folder.")
                    bullet("Leaves every original file untouched.")
                }

                section("Toolbar buttons") {
                    definition("Choose Folder…", "Select the directory of images to process. Required the first time you open a card or drive so macOS grants access.")
                    definition("Rescan", "Re-lists images in the current folder after you change “Include subfolders” or add/remove files.")
                    definition("Select Best", "Scores frames and copies the top winners into the Selected folder (flat for single subject; Subject folders for multiple).")
                    definition("Crop Selected", "Crops only the Select Best winners (run Select Best first).")
                    definition("Crop All", "Crops every image in the source folder (skips Selected and AutoCropped).")
                    definition("Cancel", "Stops after the current image; remaining work is abandoned.")
                    definition("Show Selected / Show Output", "Reveals the Selected or AutoCropped folder in Finder.")
                }

                section("Crop shape") {
                    definition("Aspect ratio", "Target shape of every cropped image. Presets: 1:1, 4:5, 2:3, 5:7, 3:5, 16:9. 4:5 is a common portrait choice.")
                    definition("Custom", "Enter width:height numbers (for example 8.5 : 11) when a preset does not match your need.")
                }

                section("Subject framing") {
                    definition("Detect", """
Faces — lock onto faces only (best for headshots).
People — use full-body person boxes.
Faces, then people — try faces first; if none are found, fall back to people (recommended default).
""")
                    definition("Headroom", "Extra space kept above the face or head. Increase for more sky/background above the subject; decrease for a tighter crop.")
                    definition("Padding", "Margin around the detected subject before the crop is fitted to the aspect ratio. Higher values zoom out.")
                    definition("Vertical placement", "Where the subject sits in the frame. Toward Higher places them lower in the photo; toward Lower places them higher (closer to classic rule-of-thirds headshots).")
                }

                section("Output") {
                    definition("Folder name", "Name of the nested folder created inside your source directory. Default: AutoCropped. That folder is skipped on later scans so outputs are not cropped again.")
                    definition("Format", "JPEG (smaller files), PNG (lossless), or HEIC (efficient).")
                    definition("Quality", "Compression for JPEG/HEIC. Higher looks better and makes larger files. Ignored for PNG.")
                    definition("Max long edge", "Longest side of the saved image in pixels (for example 2000). Set to 0 to keep the cropped resolution with no extra resize.")
                    definition("Include subfolders", "When on, images in nested folders are included. Relative folder structure is mirrored under the output folder.")
                }

                section("Results list") {
                    bullet("Green check — cropped successfully with a detected subject.")
                    bullet("Orange check — cropped with a center fallback (no face/person found).")
                    bullet("Yellow star — selected as a school best-of winner.")
                    bullet("Green seal — school winner that has been cropped.")
                    bullet("Eye slash — no face detected for scoring.")
                    bullet("Red X — that file failed; the message explains why.")
                    bullet("Reveal — selects the output file in Finder.")
                }

                section("Supported images") {
                    Text("JPEG, PNG, HEIC/HEIF, TIFF, WebP, and BMP.")
                        .foregroundStyle(.secondary)
                }

                section("Tips for good portraits") {
                    bullet("Start with 4:5, headroom around 35%, padding around 25%.")
                    bullet("If heads feel clipped, raise Headroom or Padding.")
                    bullet("If the crop feels too loose, lower Padding.")
                    bullet("For group shots where faces are far apart, AutoCropper prefers the largest face so one person stays the focus.")
                    bullet("Always review a few results before deleting card contents or originals.")
                }

                section("Privacy & safety") {
                    bullet("All detection and cropping runs on your Mac — images are not uploaded.")
                    bullet("AutoCropper refuses to overwrite an original if paths would collide.")
                    bullet("You can safely re-run; existing output folders named like your Folder name setting are skipped when scanning.")
                }

                Text("AutoCropper \(AppVersion.displayName)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)
            }
            .padding(28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AutoCropper Help")
                .font(.largeTitle.weight(.semibold))
            Text("Batch-crop a folder of portraits to a set aspect ratio, centered on the subject — without changing the originals.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.semibold))
            content()
        }
    }

    private func numberedStep(_ n: Int, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 22, height: 22)
                .background(.quaternary, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .foregroundStyle(.secondary)
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func definition(_ term: String, _ meaning: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(term).fontWeight(.semibold)
            Text(meaning)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }
}
