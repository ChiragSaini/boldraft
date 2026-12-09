#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 1 || ( $# -eq 1 && ${1:-} != --no-open ) ]]; then
    echo 'Usage: ./build.sh [--no-open]' >&2
    exit 2
fi
[[ $(uname -s) == Darwin ]] || { echo 'Run this on macOS.'; exit 1; }
xcode-select -p >/dev/null || { echo 'Install Xcode or Command Line Tools with the macOS 26 SDK or later.'; exit 1; }
APP="$PWD/build/BolDraft.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp LICENSE NOTICE "$APP/Contents/Resources/"
cp Resources/BolDraft.icns "$APP/Contents/Resources/"
xcrun swiftc -swift-version 5 -parse-as-library -O -target arm64-apple-macos14.0 Sources/*.swift -o "$APP/Contents/MacOS/BolDraft"
codesign --force --sign - "$APP"
echo "Built: $APP"
if [[ ${1:-} != --no-open ]]; then
    open "$APP"
fi
