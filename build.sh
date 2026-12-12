#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
stage=$(mktemp -d "$TMPDIR/ReplayAtlas.XXXXXXXX")
app="$stage/Replay Atlas.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out"
cp -X Info.plist "$app/Contents/"
cp -X Names.json MGZ-LICENSE.txt ReplayAtlas.icns "$app/Contents/Resources/"
swiftc -O -whole-module-optimization -swift-version 6 -target arm64-apple-macosx14.0 -module-cache-path "$out/modules" \
    App.swift Header.swift Commands.swift Playback.swift Replay.swift Timeline.swift Log.swift OrderMap.swift \
    -o "$app/Contents/MacOS/ReplayAtlas"
codesign -f -s - --timestamp=none "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent --norsrc "$app" "$out/Replay Atlas.zip"
echo "$app"
