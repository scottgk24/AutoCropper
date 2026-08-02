# AutoCropper

Mac app that batch-crops a folder of portraits to a chosen aspect ratio and size, centered on the subject. Originals are never modified — cropped files are written to a nested output folder.

**Current channel:** Beta (`VERSION` file)

## Features

- Point at any folder (hard drive or memory card)
- Subject-aware framing via Apple Vision (faces, then people)
- Presets: 1:1, 4:5, 2:3, 5:7, 3:5, 16:9, or custom
- Headroom, padding, and vertical placement controls
- Output JPEG / PNG / HEIC with optional max long-edge resize
- Writes to `AutoCropped/` (configurable) inside the source folder

## Requirements

- macOS 14 or later
- Apple Silicon (M1/M2/M3/M4) for the prebuilt zip
- Swift 5.9+ (Xcode or Command Line Tools) to build from source

## Best-of selection

1. Enable **Select best photos** and choose **Session type**:
   - **Single subject** — portrait/family session; top N in one `Selected/` folder (no split)
   - **Multiple subjects** — school line; groups by **face match** into `Selected/Subject_XXX/` (rename to student names in review)
2. Set **Keep top N** and **Retake threshold**, then run **Select Best**
3. **Review** — star/unstar thumbnails, rename subjects, check retake flags
4. **Crop Selected** crops only starred winners into `AutoCropped/`

Presets: School 4×5, Yearbook headshot, Family 5×7 (save your own from the sidebar).

## Notarized builds (optional)

Requires Apple Developer Program + Developer ID Application certificate:

```bash
xcrun notarytool store-credentials "AutoCropper-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/deploy.sh --notarize
```

Without a cert, builds are ad-hoc signed (right-click → Open on other Macs).

## Share a build (wife / testers)

```bash
./scripts/deploy.sh
```

That produces:

```text
dist/AutoCropper-<version>-macos-arm64.zip
```

AirDrop / Messages / USB the zip. On the other Mac: unzip → **right-click AutoCropper.app → Open**.

### Versioned deploy + GitHub Release

```bash
# Rebuild current VERSION
./scripts/deploy.sh

# Bump beta (0.1.0-beta.1 → 0.1.0-beta.2), build, push tag, upload release zip
./scripts/deploy.sh --bump --release
```

Old zips in `dist/` are pruned automatically (keeps the newest plus one previous by default).

## Versioning

| File | Role |
|------|------|
| `VERSION` | Source of truth (`0.1.0-beta.1`, later `1.0.0`) |
| `Info.plist` | Synced by deploy (`CFBundleShortVersionString` / `CFBundleVersion`) |
| `AppVersion.swift` | In-app badge (generated — don’t edit by hand) |

```bash
./scripts/version.sh read
./scripts/version.sh bump beta    # next beta
./scripts/version.sh bump release # promote to stable marketing version
```

## Build only (no zip)

```bash
chmod +x scripts/*.sh
./scripts/build_app.sh
open dist/AutoCropper.app
```

## How cropping works

1. Vision detects the primary face (largest), or a person if no face is found.
2. The subject box is expanded with your headroom/padding settings.
3. A crop matching the target aspect is fitted so the subject stays in frame and near the chosen vertical placement (default ≈ rule of thirds).
4. If no subject is found, a centered crop is used and the row is marked accordingly.

## Notes

- Supported inputs: JPEG, PNG, HEIC/HEIF, TIFF, WebP, BMP
- Existing output folders are skipped so results are not re-processed
- On first launch, use **Choose Folder…** so the app can access the directory (including removable media)
