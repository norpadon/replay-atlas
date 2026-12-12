#!/bin/bash
set -eu
source_dir=$(cd "$(dirname "$0")" && pwd)
out="$source_dir/build/tests"
mkdir -p "$out"
cp -X "$source_dir/Names.json" "$out/"
swiftc -O -swift-version 6 -module-cache-path "$source_dir/build/modules" \
    "$source_dir"/{Header,Commands,Replay,Playback,Tests/main}.swift -o "$out/Check"
"$out/Check" "$@"
