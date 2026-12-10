#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
BUILD_ROOT="${BUILD_ROOT:-}"
if [[ -z "$BUILD_ROOT" ]]; then
  for CANDIDATE in build/v${VERSION}-[0-9]*/HeatGuard.app; do
    if [[ -d "$CANDIDATE" && -x "$CANDIDATE/Contents/MacOS/HeatGuard" \
          && -f "$CANDIDATE/Contents/Info.plist" ]]; then
      BUILD_ROOT="${CANDIDATE%/HeatGuard.app}"
    fi
  done
fi
if [[ -z "$BUILD_ROOT" ]]; then BUILD_ROOT="build/v${VERSION}-release-$(date +%Y%m%d-%H%M%S)-$$"; fi
APP="$BUILD_ROOT/HeatGuard.app"
ZIP_PATH="dist/HeatGuard-${VERSION}.zip"
DMG_PATH="dist/HeatGuard-${VERSION}.dmg"

if [[ ! -d "$APP" ]]; then BUILD_ROOT="$BUILD_ROOT" ./build.sh; fi
if [[ ! -x "$APP/Contents/MacOS/HeatGuard" || ! -f "$APP/Contents/Info.plist" ]]; then
  echo "Refusing to package an incomplete app bundle: $APP" >&2
  exit 2
fi
APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
if [[ "$APP_VERSION" != "$VERSION" ]]; then
  echo "Refusing to package app version $APP_VERSION as release version $VERSION" >&2
  exit 2
fi
if [[ -n "${NOTARY_PROFILE:-}" && -z "${SIGN_IDENTITY:-}" ]]; then
  echo "NOTARY_PROFILE requires SIGN_IDENTITY" >&2
  exit 2
fi
CASK_TEMPLATE="Casks/heatguard.rb"
CASK_OUT="dist/heatguard.rb"
if [[ -e "$ZIP_PATH" || -e "$DMG_PATH" || -e dist/SHA256SUMS.txt || -e "$CASK_OUT" ]]; then
  echo "Refusing to overwrite existing release files in dist/" >&2
  exit 2
fi

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
plutil -lint "$APP/Contents/Info.plist"
lipo -verify_arch arm64 "$APP/Contents/MacOS/HeatGuard" >/dev/null
lipo -verify_arch x86_64 "$APP/Contents/MacOS/HeatGuard" >/dev/null
codesign --verify --deep --strict "$APP"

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

# Fill the cask template with the ZIP checksum. The template is never modified.
if [[ -f "$CASK_TEMPLATE" ]]; then
  ZIP_SHA="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
  if [[ ! "$ZIP_SHA" =~ ^[0-9a-f]{64}$ ]]; then
    echo "Could not compute a SHA-256 for $ZIP_PATH" >&2
    exit 2
  fi
  CASK_STAGE="$(mktemp "$PWD/build/cask.XXXXXXXX")"
  sed -e "s/version \"[^\"]*\"/version \"${VERSION}\"/" \
      -e "s/REPLACE_WITH_SHA256_FROM_RELEASE_SH/${ZIP_SHA}/" "$CASK_TEMPLATE" > "$CASK_STAGE"
  ruby -c "$CASK_STAGE" >/dev/null
  mv -n "$CASK_STAGE" "$CASK_OUT"
  echo "created: $CASK_OUT"
fi
echo "created: dist/SHA256SUMS.txt"
