#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

STATIC_ONLY=0
XCODEBUILD_ARGS=()
for arg in "$@"; do
  if [ "$arg" = "--static-only" ]; then
    STATIC_ONLY=1
  else
    XCODEBUILD_ARGS+=("$arg")
  fi
done

echo "==> 1. Custom invariant rules (self-test + scan)"
node scripts/check-invariants.mjs --self-test
node scripts/check-invariants.mjs

echo "==> 2. Script syntax checks"
bash -n scripts/*.sh

echo "==> 3. SwiftLint (error-only, strict)"
if ! command -v swiftlint >/dev/null 2>&1; then
  echo "Error: swiftlint is required. Install it with: brew install swiftlint" >&2
  exit 1
fi
swiftlint lint --strict --quiet

if [ "$STATIC_ONLY" -eq 1 ]; then
  echo "==> Static checks passed (--static-only)."
  exit 0
fi

echo "==> 4. Build & tests (iOS Simulator)"
SIMULATOR_ID=$(xcrun simctl list --json devices available | python3 -c '
import json, re, sys
devices = json.load(sys.stdin)["devices"]
requested = sys.argv[1]
eligible = [
    (d["name"] == "iPhone 18 Pro", d["state"] == "Booted", version, d["udid"])
    for runtime, phones in devices.items()
    if (match := re.search(r"\.iOS-(\d+)-(\d+)", runtime))
    and (version := tuple(map(int, match.groups()))) >= (26, 0)
    for d in phones if ".iPhone-" in d["deviceTypeIdentifier"]
    and (not requested or d["udid"] == requested)
]
if not eligible:
    sys.exit("Choose an available iPhone simulator with iOS 26 or newer.")
print(max(eligible)[3])
' "${SIMULATOR_ID:-}")

# Serialize simulator runs across parallel worktrees while letting static checks run concurrently.
LOCK_DIR="${TMPDIR:-/tmp}/bro-scanner-sim.lock"
LOCK_ACQUIRED=0
cleanup_lock() {
  if [ "$LOCK_ACQUIRED" -eq 1 ]; then
    rm -rf "$LOCK_DIR"
  fi
}
trap cleanup_lock EXIT

while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  if [ -f "$LOCK_DIR/pid" ]; then
    LOCK_PID="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
    if [ -n "$LOCK_PID" ] && ! kill -0 "$LOCK_PID" 2>/dev/null; then
      rm -rf "$LOCK_DIR"
      continue
    fi
  fi
  echo "Waiting for iOS Simulator lock ($LOCK_DIR)..."
  sleep 2
done
printf '%s\n' "$$" > "$LOCK_DIR/pid"
LOCK_ACQUIRED=1

xcodebuild test -project bro-scanner.xcodeproj -scheme bro-scanner \
    -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
    -derivedDataPath "${DERIVED_DATA:-$PWD/.build/xcode}" \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
    ${XCODEBUILD_ARGS[@]+"${XCODEBUILD_ARGS[@]}"}
