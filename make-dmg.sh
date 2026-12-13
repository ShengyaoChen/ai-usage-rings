#!/bin/bash
# Builds the app for Apple silicon and Intel, and packs it into a disk image to share.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --arch arm64 --arch x86_64
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
dmg="AI-Usage-Rings-$version.dmg"
folder="$(mktemp -d)"
chmod 755 "$folder"
trap 'rm -rf "$folder"' EXIT
ditto "AI Usage Rings.app" "$folder/AI Usage Rings.app"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "AI Usage Rings" -srcfolder "$folder" "$dmg"
echo "Built $dmg"
