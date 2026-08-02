#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# shellcheck source=version.sh
source "$ROOT/scripts/version.sh"

# Keep Info.plist / AppVersion in sync before compile.
VERSION="$(sync_info_plist)"

APP_NAME="AutoCropper"
DIST_DIR="$ROOT/dist"
APP_DIR="$DIST_DIR/${APP_NAME}.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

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

# Ad-hoc sign so Gatekeeper allows local launch on Apple Silicon.
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true
fi

echo "OK: Ready: $APP_DIR"
echo "  Open with: open \"$APP_DIR\""
