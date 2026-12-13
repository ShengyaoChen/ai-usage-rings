#!/bin/bash
# Builds "AI Usage Rings.app" next to this script.
# Extra options go to "swift build", e.g. ./build.sh --arch arm64
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release "$@"
app="AI Usage Rings.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp "$(swift build -c release "$@" --show-bin-path)/UsageRings" "$app/Contents/MacOS/UsageRings"
strip -S "$app/Contents/MacOS/UsageRings" # debug info would include the paths of your folders
# Swift labels the app as built for its oldest supported macOS, which turns the Liquid Glass look off.
xcrun vtool -set-build-version macos 14.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace \
  -output "$app/Contents/MacOS/UsageRings" "$app/Contents/MacOS/UsageRings" 2> /dev/null
# AppIcon.icon can be edited in Icon Composer, which comes with Xcode.
# It needs full paths: it runs in a background process with its own current folder.
xcrun actool "$PWD/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist "$PWD/.build/icon.plist" > .build/icon.log || { cat .build/icon.log; exit 1; }
codesign --force --sign - "$app"
echo "Built $app"
