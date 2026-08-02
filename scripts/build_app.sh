#!/usr/bin/env bash
# Sign with Developer ID (if available) and optionally notarize with Apple.
# Requires Apple Developer Program + "Developer ID Application" certificate.
#
# Usage:
#   ./scripts/build_app.sh              # ad-hoc sign (local/dev)
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./scripts/build_app.sh
#   ./scripts/build_app.sh --notarize   # sign + notarize + staple (needs notary profile)
#
# Notary credentials (one-time):
#   xcrun notarytool store-credentials "AutoCropper-notary" \
#     --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# shellcheck source=version.sh
source "$ROOT/scripts/version.sh"

VERSION="$(sync_info_plist)"
APP_NAME="AutoCropper"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/${APP_NAME}.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
DO_NOTARIZE=0
NOTARY_PROFILE="${NOTARY_PROFILE:-AutoCropper-notary}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --notarize) DO_NOTARIZE=1 ;;
    -h|--help)
      sed -n '2,14p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

echo "-> Building ${APP_NAME} ${VERSION} (release)..."
swift build -c release --product AutoCropper

BIN="$(swift build -c release --show-bin-path)/AutoCropper"
if [[ ! -x "$BIN" ]]; then
  echo "error: built binary not found at $BIN" >&2
  exit 1
fi

echo "-> Assembling ${APP_NAME}.app..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT/Sources/AutoCropper/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

# Prefer explicit identity, else first Developer ID Application in keychain.
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1 || true)"
fi

if [[ -n "$IDENTITY" ]]; then
  echo "-> Signing with: $IDENTITY"
  codesign --force --options runtime --deep --sign "$IDENTITY" "$APP_DIR"
  codesign --verify --verbose=2 "$APP_DIR"
else
  echo "-> No Developer ID found — ad-hoc signing (Gatekeeper will warn on other Macs)."
  echo "   Install a Developer ID Application cert, or set SIGN_IDENTITY=..."
  codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true
  if [[ "$DO_NOTARIZE" -eq 1 ]]; then
    echo "error: --notarize requires a Developer ID Application certificate." >&2
    echo "  Join Apple Developer Program, create a Developer ID Application cert in Xcode/Keychain," >&2
    echo "  then re-run with SIGN_IDENTITY=\"Developer ID Application: Your Name (TEAMID)\"" >&2
    exit 1
  fi
fi

if [[ "$DO_NOTARIZE" -eq 1 ]]; then
  echo "-> Submitting to Apple notary service (profile: $NOTARY_PROFILE)..."
  ZIP_TMP="$(mktemp -t AutoCropperNotary).zip"
  ditto -c -k --keepParent "$APP_DIR" "$ZIP_TMP"
  xcrun notarytool submit "$ZIP_TMP" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$ZIP_TMP"
  echo "-> Stapling ticket..."
  xcrun stapler staple "$APP_DIR"
  spctl --assess --type execute -v "$APP_DIR" || true
  echo "OK: Notarized and stapled."
fi

echo "OK: Ready: $APP_DIR"
echo "  Open with: open \"$APP_DIR\""
