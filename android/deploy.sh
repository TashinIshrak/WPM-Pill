#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TAG="${1:-}"

cd "$ROOT_DIR"

# 1. Strict branch guard: ONLY allow deployment from 'main' (matches deploy.ps1 & macos/deploy.sh)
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

if [[ -z "$TAG" && -f "$ROOT_DIR/src/AssemblyInfo.cs" ]]; then
    PARSED="$(grep -oE 'AssemblyFileVersion\("[0-9]+\.[0-9]+\.[0-9]+' "$ROOT_DIR/src/AssemblyInfo.cs" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)"
    TAG="v${PARSED:-1.4.1}"
fi
TAG="${TAG:-v1.4.1}"

# 2. Build signed release APK
bash "$SCRIPT_DIR/build.sh" "$TAG"

APK_SRC="$SCRIPT_DIR/app/build/outputs/apk/release/app-release.apk"
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"

VER_APK="WPMPill-Android-${TAG}.apk"
LATEST_APK="WPMPill-Android.apk"
SHA_FILE="WPMPill-Android-${TAG}.sha256.txt"

cp "$APK_SRC" "$DIST_DIR/$VER_APK"
cp "$APK_SRC" "$DIST_DIR/$LATEST_APK"

(
    cd "$DIST_DIR"
    sha256sum "$VER_APK" "$LATEST_APK" > "$SHA_FILE"
)

echo "Packaged Android APK: $DIST_DIR/$VER_APK"
echo "Stable Android alias: $DIST_DIR/$LATEST_APK"
echo "Checksums saved:      $DIST_DIR/$SHA_FILE"
