#!/usr/bin/env bash
set -euo pipefail

# Builds, signs, and (optionally) notarises claudething, producing a signed
# DMG ready for direct distribution.
#
# Notarisation requires a one-time credential profile:
#   xcrun notarytool store-credentials claudething-notary \
#     --apple-id "you@example.com" --team-id U3T5VYWPDN --password "<app-specific password>"
# Skip notarisation locally with --no-notarize; CI always notarises (see
# .github/workflows/release.yml) using the same profile name via secrets.

cd "$(dirname "$0")"

APP_NAME="claudething"
SCHEME="claudething"
CONFIGURATION="Release"
DERIVED_DATA=".build"
EXPORT_DIR="dist"
NOTARY_PROFILE="claudething-notary"
NOTARIZE=1

for arg in "$@"; do
  case "$arg" in
    --no-notarize) NOTARIZE=0 ;;
    *) echo "unknown argument: $arg" >&2; exit 1 ;;
  esac
done

echo "==> Generating Xcode project"
xcodegen generate

echo "==> Building ($CONFIGURATION)"
rm -rf "$DERIVED_DATA" "$EXPORT_DIR"
xcodebuild archive \
  -project Claudething.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -archivePath "$DERIVED_DATA/$APP_NAME.xcarchive"
xcodebuild -exportArchive \
  -archivePath "$DERIVED_DATA/$APP_NAME.xcarchive" \
  -exportPath "$DERIVED_DATA/export" \
  -exportOptionsPlist ExportOptions.plist

mkdir -p "$EXPORT_DIR"
cp -R "$DERIVED_DATA/export/$APP_NAME.app" "$EXPORT_DIR/"
APP_PATH="$EXPORT_DIR/$APP_NAME.app"

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
spctl --assess --type execute --verbose=2 "$APP_PATH" || true

echo "==> Packaging DMG"
DMG_ROOT="$EXPORT_DIR/dmg-root"
DMG_PATH="$EXPORT_DIR/$APP_NAME.dmg"
rm -rf "$DMG_ROOT"
mkdir -p "$DMG_ROOT"
cp -R "$APP_PATH" "$DMG_ROOT/"
ln -s /Applications "$DMG_ROOT/Applications"
hdiutil create -volname "$APP_NAME" \
  -srcfolder "$DMG_ROOT" \
  -ov -format UDZO \
  "$DMG_PATH"
SIGN_HASH=$(security find-identity -v -p codesigning | awk '/Developer ID Application:.*\(U3T5VYWPDN\)/{print $2; exit}')
codesign --force --sign "$SIGN_HASH" "$DMG_PATH"
rm -rf "$DMG_ROOT"

if [[ "$NOTARIZE" -eq 1 ]]; then
  echo "==> Notarising"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
else
  echo "==> Skipping notarisation (--no-notarize)"
fi

echo "Built: $DMG_PATH"
