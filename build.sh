#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
BUILD_ROOT="${BUILD_ROOT:-build/v${VERSION}-$(date +%Y%m%d-%H%M%S)-$$}"
APP="$BUILD_ROOT/HeatGuard.app"

if [[ -e "$BUILD_ROOT" ]]; then
  echo "Refusing to overwrite existing build output: $BUILD_ROOT" >&2
  exit 2
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD_ROOT/arm64" "$BUILD_ROOT/x86_64"
# Regenerate the icon when it is missing or older than the generator, so the
# .icns always carries the full modern chunk set (ic04–ic05, ic07–ic10 and the
# @2x entries ic11–ic14). A stale 1.1.1-era file has only icp4/icp5/icp6 +
# ic07–ic10, which Finder's Icon Services renders as a blank icon.
if [[ ! -f Resources/AppIcon.icns || Resources/AppIcon.icns -ot scripts/make-icon.py ]]; then
  python3 scripts/make-icon.py
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"
SOURCES=(Sources/*.swift)
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "${ARCH}-apple-macos13.0" -sdk "$SDK" \
    -module-cache-path "$BUILD_ROOT/module-cache/${ARCH}" \
    -Xlinker -dead_strip \
    -o "$BUILD_ROOT/${ARCH}/HeatGuard" "${SOURCES[@]}" \
    -framework Cocoa -framework ServiceManagement -framework IOKit -framework UserNotifications -framework LocalAuthentication
done

lipo -create "$BUILD_ROOT/arm64/HeatGuard" "$BUILD_ROOT/x86_64/HeatGuard" \
  -output "$APP/Contents/MacOS/HeatGuard"
# Strip local symbols and debug sections before signing. Fewer mapped code/data
# pages means fewer resident pages right after launch.
strip -x "$APP/Contents/MacOS/HeatGuard"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"
# Capybara artwork for the menu bar and the desktop widget.
mkdir -p "$APP/Contents/Resources/Capybara"
cp Resources/Capybara/*.png "$APP/Contents/Resources/Capybara/"

MACMON_PATH="${MACMON:-}"
if [[ -z "$MACMON_PATH" ]]; then
  for CANDIDATE in /opt/homebrew/bin/macmon /usr/local/bin/macmon; do
    if [[ -x "$CANDIDATE" ]]; then MACMON_PATH="$CANDIDATE"; break; fi
  done
fi
if [[ -n "$MACMON_PATH" && -x "$MACMON_PATH" ]] && lipo -verify_arch arm64 "$MACMON_PATH" >/dev/null 2>&1; then
  cp "$MACMON_PATH" "$APP/Contents/Resources/macmon"
  chmod 0755 "$APP/Contents/Resources/macmon"
  echo "bundled optional Apple Silicon macmon: $MACMON_PATH"
else
  echo "macmon not bundled; temperature will be unavailable"
fi

codesign --force --deep --strict --sign - "$APP"
echo "built universal app: $APP"
