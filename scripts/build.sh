#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
    echo "QuickFocus requires macOS." >&2
    exit 1
fi
swift build -c release --product QuickFocus
bin="$(swift build -c release --show-bin-path)/QuickFocus"
app="$PWD/dist/QuickFocus.app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/QuickFocus"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "Built: $app"
