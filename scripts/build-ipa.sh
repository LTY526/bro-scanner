#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

RAW_CONFIG="${CONFIGURATION:-Release}"
case "${1:-}" in
  "") ;;
  --debug) RAW_CONFIG="Debug" ;;
  --release) RAW_CONFIG="Release" ;;
  *)
    echo "Usage: $0 [--debug|--release]" >&2
    exit 1
    ;;
esac

case "$(printf '%s' "$RAW_CONFIG" | tr '[:upper:]' '[:lower:]')" in
  debug) CONFIGURATION="Debug" ;;
  release) CONFIGURATION="Release" ;;
  *)
    echo "Unsupported CONFIGURATION: $RAW_CONFIG (expected Debug or Release)" >&2
    exit 1
    ;;
esac

VERSION="$(grep -E 'MARKETING_VERSION:' "$ROOT_DIR/project.yml" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
CONFIG_LOWER="$(printf '%s' "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')"
BUILD_DIR="${BUILD_DIR:-/tmp/bro-scanner-${CONFIG_LOWER}-build}"
DIST_DIR="$ROOT_DIR/dist"
if [[ "$CONFIGURATION" == "Debug" ]]; then
  IPA_PATH="$DIST_DIR/bro-scanner-${VERSION}-debug-unsigned.ipa"
else
  IPA_PATH="$DIST_DIR/bro-scanner-${VERSION}-unsigned.ipa"
fi

xcodegen generate
rm -rf "$BUILD_DIR" "$IPA_PATH"
mkdir -p "$DIST_DIR"

xcodebuild \
  -project bro-scanner.xcodeproj \
  -scheme bro-scanner \
  -configuration "$CONFIGURATION" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR" \
  ENABLE_DEBUG_DYLIB=NO \
  ENABLE_PREVIEWS=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

mkdir -p "$BUILD_DIR/Payload"
cp -R "$BUILD_DIR/Build/Products/${CONFIGURATION}-iphoneos/bro-scanner.app" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$IPA_PATH" Payload)

echo "Packaged unsigned IPA: $IPA_PATH"
/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$BUILD_DIR/Payload/bro-scanner.app/Info.plist"
ls -lh "$IPA_PATH"
shasum -a 256 "$IPA_PATH"
unzip -l "$IPA_PATH"
