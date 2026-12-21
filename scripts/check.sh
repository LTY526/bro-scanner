#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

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

xcodebuild test -project bro-scanner.xcodeproj -scheme bro-scanner \
    -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
    -derivedDataPath "${DERIVED_DATA:-$PWD/.build/xcode}" \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO "$@"
