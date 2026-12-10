#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
BUILD_ROOT="${BUILD_ROOT:-}"
if [[ -z "$BUILD_ROOT" ]]; then
  for CANDIDATE in build/v${VERSION}-*/HeatGuard.app; do
    if [[ -d "$CANDIDATE" ]]; then BUILD_ROOT="${CANDIDATE%/HeatGuard.app}"; fi
  done
fi
if [[ -z "$BUILD_ROOT" ]]; then BUILD_ROOT="build/v${VERSION}-release-$(date +%Y%m%d-%H%M%S)-$$"; fi
APP="$BUILD_ROOT/HeatGuard.app"
ZIP_PATH="dist/HeatGuard-${VERSION}.zip"
DMG_PATH="dist/HeatGuard-${VERSION}.dmg"

if [[ ! -d "$APP" ]]; then BUILD_ROOT="$BUILD_ROOT" ./build.sh; fi
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGN_IDENTITY:-}" ]]; then
  echo "NOTARY_PROFILE requires SIGN_IDENTITY" >&2
  exit 2
fi
if [[ -e "$ZIP_PATH" || -e "$DMG_PATH" || -e dist/SHA256SUMS.txt ]]; then
  echo "Refusing to overwrite existing release files in dist/" >&2
  exit 2
fi

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --deep --strict "$APP"
fi

mkdir -p dist
STAGE="$(mktemp -d "$PWD/build/release.XXXXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/zip" "$STAGE/dmg"
ditto "$APP" "$STAGE/zip/HeatGuard.app"
ditto "$APP" "$STAGE/dmg/HeatGuard.app"
ln -s /Applications "$STAGE/dmg/Applications"

ZIP_TEMP="$STAGE/HeatGuard-${VERSION}.zip"
DMG_TEMP="$STAGE/HeatGuard-${VERSION}.dmg"
ditto -c -k --keepParent "$STAGE/zip/HeatGuard.app" "$ZIP_TEMP"
hdiutil create -volname "HeatGuard ${VERSION}" -srcfolder "$STAGE/dmg" -format UDZO "$DMG_TEMP"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$DMG_TEMP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_TEMP"
  xcrun stapler validate "$DMG_TEMP"
fi

(cd "$STAGE" && shasum -a 256 "HeatGuard-${VERSION}.zip" "HeatGuard-${VERSION}.dmg" > SHA256SUMS.txt)
mv -n "$ZIP_TEMP" "$ZIP_PATH"
mv -n "$DMG_TEMP" "$DMG_PATH"
mv -n "$STAGE/SHA256SUMS.txt" dist/SHA256SUMS.txt
echo "created: $ZIP_PATH"
echo "created: $DMG_PATH"
echo "created: dist/SHA256SUMS.txt"
