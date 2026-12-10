#!/bin/bash
# 建置 HeatGuard.app（ad-hoc 簽章，不需要開發者帳號）
set -euo pipefail
cd "$(dirname "$0")"
APP=build/HeatGuard.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -o "$APP/Contents/MacOS/HeatGuard" Sources/main.swift -framework Cocoa -framework ServiceManagement
cp Info.plist "$APP/Contents/Info.plist"
MACMON="${MACMON:-/opt/homebrew/bin/macmon}"
cp "$MACMON" "$APP/Contents/Resources/macmon"
codesign --force --deep -s - "$APP"
echo "built: $APP"
