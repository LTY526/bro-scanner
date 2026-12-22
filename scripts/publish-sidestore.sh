#!/usr/bin/env bash
set -euo pipefail

# Publish an unsigned bro-scanner .ipa to LTY526/bro-apps-repo.
# Usage: ./scripts/publish-sidestore.sh [path-to-ipa] [release-notes] [--dry-run]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_REPO="${BRO_APPS_REPO_DIR:-/Users/user/Documents/bro-apps-repo}"

if [ ! -x "$SOURCE_REPO/scripts/publish-app.py" ]; then
  echo "Error: bro-apps-repo not found at $SOURCE_REPO" >&2
  echo "Clone https://github.com/LTY526/bro-apps-repo or set BRO_APPS_REPO_DIR." >&2
  exit 1
fi

VERSION="$(grep -E 'MARKETING_VERSION:' "$ROOT_DIR/project.yml" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
DEFAULT_IPA="$ROOT_DIR/dist/bro-scanner-${VERSION}-unsigned.ipa"
IPA_PATH="${1:-$DEFAULT_IPA}"
if [ -z "$IPA_PATH" ]; then
  IPA_PATH="$DEFAULT_IPA"
fi
NOTES="${2:-}"
EXTRA_ARGS=("${@:3}")

if [ ! -f "$IPA_PATH" ]; then
  echo "Error: IPA not found at $IPA_PATH. Run ./scripts/build-ipa.sh first." >&2
  exit 1
fi

ICON_PATH="$ROOT_DIR/src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-scanner.png"

exec "$SOURCE_REPO/scripts/publish-app.py" \
  --ipa "$IPA_PATH" \
  --icon "$ICON_PATH" \
  --name "bro-scanner" \
  --subtitle "Local-first document scanner & PDF/JPEG converter" \
  --description "Local-first iOS document scanner with VisionKit capture, virtual folders & drag flocking, lossless PDF import preservation, batch exports (individual files or folder-structured ZIP with per-document overrides), non-destructive editing and native QuickLook Markup, and automatic Files app sync." \
  --tint "#4338CA" \
  --category utilities \
  --notes "$NOTES" \
  "${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}"
