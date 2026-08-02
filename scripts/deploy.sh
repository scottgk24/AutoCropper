#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# shellcheck source=version.sh
source "$ROOT/scripts/version.sh"

APP_NAME="AutoCropper"
DIST_DIR="$ROOT/dist"
KEEP_ZIPS="${KEEP_ZIPS:-1}"   # how many previous zips to retain (besides the new one)
DO_BUMP=0
DO_PUSH=0
DO_RELEASE=0
DO_NOTARIZE=0
BUMP_KIND="beta"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Build AutoCropper.app, package a versioned zip for sharing, and optionally
publish to GitHub.

Options:
  --bump [kind]   Bump VERSION first (kind: beta|patch|minor|major|release). Default: beta
  --notarize      Developer ID sign + Apple notarize + staple (requires cert + notary profile)
  --push          git commit version bump (if any), tag, and push to origin
  --release       Create/update a GitHub Release and upload the zip (implies --push)
  --keep N        Keep N older zip files (default: 1)
  -h, --help      Show this help

Examples:
  ./scripts/deploy.sh
  ./scripts/deploy.sh --bump --release
  ./scripts/deploy.sh --bump --notarize --release
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bump)
      DO_BUMP=1
      if [[ "${2:-}" =~ ^(beta|patch|minor|major|release)$ ]]; then
        BUMP_KIND="$2"
        shift
      fi
      ;;
    --notarize) DO_NOTARIZE=1 ;;
    --push) DO_PUSH=1 ;;
    --release) DO_RELEASE=1; DO_PUSH=1 ;;
    --keep)
      KEEP_ZIPS="${2:?--keep requires a number}"
      shift
      ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

if [[ "$DO_BUMP" -eq 1 ]]; then
  echo "-> Bumping version ($BUMP_KIND)..."
  bump_version "$BUMP_KIND" >/dev/null
fi

echo "-> Syncing Info.plist + AppVersion.swift..."
VERSION="$(sync_info_plist)"
TAG="v${VERSION}"
ZIP_NAME="${APP_NAME}-${VERSION}-macos-arm64.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
APP_DIR="$DIST_DIR/${APP_NAME}.app"

echo "-> Version: $VERSION"

echo "-> Building ${APP_NAME}.app..."
if [[ "$DO_NOTARIZE" -eq 1 ]]; then
  "$ROOT/scripts/build_app.sh" --notarize
else
  "$ROOT/scripts/build_app.sh"
fi

echo "-> Creating ${ZIP_NAME}..."
mkdir -p "$DIST_DIR"
rm -f "$ZIP_PATH"
# ditto preserves macOS resource forks / quarantine-friendly bundles better than zip.
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "-> Cleaning old artifacts..."
find "$DIST_DIR" -name '.DS_Store' -delete 2>/dev/null || true
idx=0
while IFS= read -r z; do
  idx=$((idx + 1))
  if [[ $idx -gt $((KEEP_ZIPS + 1)) ]]; then
    echo "  removing $(basename "$z")"
    rm -f "$z"
  fi
done < <(ls -1t "$DIST_DIR"/${APP_NAME}-*-macos-arm64.zip 2>/dev/null || true)

BYTES="$(stat -f%z "$ZIP_PATH" 2>/dev/null || stat -c%s "$ZIP_PATH")"
HR="$(du -h "$ZIP_PATH" | awk '{print $1}')"
echo "OK: Packaged: $ZIP_PATH ($HR, $BYTES bytes)"

if [[ "$DO_NOTARIZE" -eq 1 ]]; then
  echo "  (Notarized build — double-click install should work without right-click Open)"
else
  echo
  echo "  Send to another Mac: AirDrop / Messages / USB"
  echo "  On her Mac: unzip -> right-click AutoCropper.app -> Open"
  echo "  Tip: ./scripts/deploy.sh --notarize once you have a Developer ID cert"
fi
echo

if [[ "$DO_PUSH" -eq 1 || "$DO_RELEASE" -eq 1 ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "error: GitHub CLI (gh) is required for --push / --release" >&2
    exit 1
  fi
  if ! gh auth status -h github.com >/dev/null 2>&1; then
    echo "error: not logged into GitHub. Run: gh auth login -h github.com" >&2
    exit 1
  fi

  echo "-> Committing version metadata + sources..."
  git add VERSION Sources README.md scripts Package.swift .gitignore 2>/dev/null || true
  git add VERSION Sources/AutoCropper/Resources/Info.plist Sources/AutoCropper/Models/AppVersion.swift
  if ! git diff --cached --quiet; then
    git commit -m "$(cat <<EOF
Release ${TAG}

EOF
)"
  else
    echo "  (no version file changes to commit)"
  fi

  if git rev-parse "$TAG" >/dev/null 2>&1; then
    echo "  tag $TAG already exists locally"
  else
    git tag -a "$TAG" -m "AutoCropper $VERSION"
  fi

  echo "-> Pushing main + tags..."
  git push -u origin HEAD
  git push origin "$TAG"

  if [[ "$DO_RELEASE" -eq 1 ]]; then
    echo "-> Publishing GitHub Release ${TAG}..."
    if gh release view "$TAG" >/dev/null 2>&1; then
      gh release upload "$TAG" "$ZIP_PATH" --clobber
    else
      NOTES="$(cat <<EOF
## AutoCropper ${VERSION}

Beta build for Apple Silicon (M1/M2/M3/M4) Macs.

### Install
1. Download **${ZIP_NAME}**
2. Unzip
3. Open **AutoCropper.app** (notarized builds open normally; otherwise right-click -> Open)

Originals are never modified; selections go into \`Selected/\`, crops into \`AutoCropped/\`.
EOF
)"
      gh release create "$TAG" "$ZIP_PATH" \
        --title "AutoCropper ${VERSION}" \
        --notes "$NOTES" \
        --prerelease
    fi
    echo "OK: Release: $(gh release view "$TAG" --json url -q .url)"
  fi
fi

echo "Done."
