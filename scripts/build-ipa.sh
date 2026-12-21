#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(grep -E 'MARKETING_VERSION:' "$ROOT_DIR/project.yml" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
BUILD_DIR="${BUILD_DIR:-/tmp/bro-scanner-release-build}"
DIST_DIR="$ROOT_DIR/dist"
IPA_PATH="$DIST_DIR/bro-scanner-${VERSION}-unsigned.ipa"

xcodegen generate
rm -rf "$BUILD_DIR" "$IPA_PATH"
mkdir -p "$DIST_DIR"

xcodebuild \
  -project bro-scanner.xcodeproj \
  -scheme bro-scanner \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

mkdir -p "$BUILD_DIR/Payload"
cp -R "$BUILD_DIR/Build/Products/Release-iphoneos/bro-scanner.app" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$IPA_PATH" Payload)

echo "Packaged unsigned IPA: $IPA_PATH"
ls -lh "$IPA_PATH"
shasum -a 256 "$IPA_PATH"
unzip -l "$IPA_PATH"
