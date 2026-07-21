#!/usr/bin/env bash
set -euo pipefail

# Builds, signs, and (optionally) notarises claudething, producing a zipped
# .app ready for direct distribution.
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
xcodebuild \
  -project Claudething.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -derivedDataPath "$DERIVED_DATA" \
  build

APP_PATH="$DERIVED_DATA/Build/Products/$CONFIGURATION/$APP_NAME.app"
mkdir -p "$EXPORT_DIR"
cp -R "$APP_PATH" "$EXPORT_DIR/"
APP_PATH="$EXPORT_DIR/$APP_NAME.app"

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
spctl --assess --type execute --verbose=2 "$APP_PATH" || true

ZIP_PATH="$EXPORT_DIR/$APP_NAME.zip"
if [[ "$NOTARIZE" -eq 1 ]]; then
  echo "==> Notarising"
  ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
  xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_PATH"
  rm "$ZIP_PATH"
else
  echo "==> Skipping notarisation (--no-notarize)"
fi

echo "==> Packaging"
ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"
echo "Built: $ZIP_PATH"
