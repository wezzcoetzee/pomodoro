#!/bin/sh
# Rebuilds the app and refreshes screenshots/raw/mac from its demo-data screenshot mode.
# Usage: screenshots/capture.sh [screen ...]
set -eu
cd "$(dirname "$0")/.."

[ $# -gt 0 ] || set -- focus setup break history celebration settings orb
build=${BUILD_DIR:-build/screenshots}
out=$PWD/screenshots/raw/mac

xcodegen generate --quiet
# A separate bundle id keeps the capture build apart from the installed app.
xcodebuild build -quiet -project Pomodoro.xcodeproj -scheme Pomodoro -configuration Debug \
    -derivedDataPath "$build" PRODUCT_BUNDLE_IDENTIFIER=com.wcoetzee.pomodoro.screenshots.app

app=$build/Build/Products/Debug/Pomodoro.app/Contents/MacOS/Pomodoro
for screen in "$@"; do
    rm -f "$out/$screen.png"
    "$app" -uiScreenshots -uiScreen "$screen" -uiAppearance dark -uiScreenshotOut "$out/$screen.png" 2>/dev/null &
done
wait

for screen in "$@"; do
    [ -s "$out/$screen.png" ] || { echo "capture failed: $screen" >&2; exit 1; }
done
