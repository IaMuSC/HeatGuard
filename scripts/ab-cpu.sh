#!/bin/bash
# Build a measurement-only variant with a short sampling interval and measure
# its CPU cost. Usage: ab-cpu.sh <label> <baseline|after> [interval] [seconds]
# The app bundle is assembled in a scratch dir; the installed app and the real
# defaults domain are never touched.
set -uo pipefail
LABEL="${1:?label}"
WHICH="${2:?baseline|after}"
INTERVAL="${3:-5}"
DURATION="${4:-130}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/measure/$WHICH-src"
if [[ "$WHICH" == "after" ]]; then SRC="$ROOT/measure/ab-after-src"; fi
OUT="$ROOT/measure/ab-$LABEL"
BIN="$OUT/HeatGuard.app/Contents/MacOS/HeatGuard"
mkdir -p "$OUT/HeatGuard.app/Contents/MacOS" "$OUT/HeatGuard.app/Contents/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -sdk "$SDK" \
  -module-cache-path "/tmp/hg-ab-cache-$WHICH" -o "$BIN" "$SRC"/*.swift \
  -framework Cocoa -framework ServiceManagement -framework IOKit -framework UserNotifications
cp "$ROOT/measure/baseline-src-Info.plist" "$OUT/HeatGuard.app/Contents/Info.plist"
cp "$ROOT/measure/macmon" "$OUT/HeatGuard.app/Contents/Resources/macmon" 2>/dev/null || true
xattr -dr com.apple.quarantine "$OUT/HeatGuard.app" 2>/dev/null || true
echo "built $LABEL from $SRC"
