#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TAG="${1:-}"

cd "$ROOT_DIR"

# 1. Strict branch guard: ONLY allow deployment from 'main' (matches deploy.ps1)
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
IS_CI_MAIN=false
if [[ "$BRANCH" == "HEAD" && "${GITHUB_ACTIONS:-}" == "true" && "${GITHUB_REF:-}" == "refs/heads/main" ]]; then
    IS_CI_MAIN=true
fi

if [[ "$BRANCH" != "main" && "$IS_CI_MAIN" != true ]]; then
    echo "DEPLOY BLOCKED: Current branch is '$BRANCH'. Deployment is allowed on 'main' branch only." >&2
    echo "Switch to 'main' first: git checkout main" >&2
    exit 1
fi

echo "Branch check passed: on 'main'."

# 2. Build Universal WPMPill.app
bash "$SCRIPT_DIR/build.sh"

APP_DIR="$SCRIPT_DIR/build/WPMPill.app"
if [[ -z "$TAG" ]]; then
    SHORT_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
    TAG="v${SHORT_VER}"
fi

# 3. Package .zip, drag-to-Applications .dmg, and SHA-256 checksums into dist/
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"

ZIP_NAME="WPMPill-macOS-${TAG}.zip"
DMG_NAME="WPMPill-macOS-${TAG}.dmg"
LATEST_DMG_NAME="WPMPill-macOS.dmg"
SHA_NAME="WPMPill-macOS-${TAG}.sha256.txt"

ZIP_PATH="$DIST_DIR/$ZIP_NAME"
DMG_PATH="$DIST_DIR/$DMG_NAME"
LATEST_DMG_PATH="$DIST_DIR/$LATEST_DMG_NAME"
SHA_PATH="$DIST_DIR/$SHA_NAME"

rm -f "$ZIP_PATH" "$DMG_PATH" "$LATEST_DMG_PATH" "$SHA_PATH"

echo "Packaging $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "Packaging $DMG_NAME..."
DMG_STAGE="$SCRIPT_DIR/build/dmg-stage"
rm -rf "$DMG_STAGE"
mkdir -p "$DMG_STAGE"
cp -R "$APP_DIR" "$DMG_STAGE/WPMPill.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
    -volname "WPMPill" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGE"

# Stable alias for one-click README latest release downloads
cp "$DMG_PATH" "$LATEST_DMG_PATH"

(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" "$LATEST_DMG_NAME" "$ZIP_NAME" > "$SHA_PATH"
)

echo "Packaged macOS DMG: $DMG_PATH"
echo "Packaged macOS ZIP: $ZIP_PATH"
echo "Checksums saved:    $SHA_PATH"
