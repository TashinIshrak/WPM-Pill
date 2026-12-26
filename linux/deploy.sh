#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TAG="${1:-}"

cd "$ROOT_DIR"

# 1. Strict branch guard: ONLY allow deployment from 'main'
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
IS_CI_MAIN=false
if [[ "$BRANCH" == "HEAD" && "${GITHUB_ACTIONS:-}" == "true" && "${GITHUB_REF:-}" == "refs/heads/main" ]]; then
    IS_CI_MAIN=true
fi

if [[ "$BRANCH" != "main" && "$IS_CI_MAIN" != true ]]; then
    echo "DEPLOY BLOCKED: Current branch is '$BRANCH'. Deployment is allowed on 'main' branch only." >&2
    exit 1
fi

echo "Branch check passed: on 'main'."

if [[ -z "$TAG" && -f "$ROOT_DIR/src/AssemblyInfo.cs" ]]; then
    PARSED="$(grep -oE 'AssemblyFileVersion\("[0-9]+\.[0-9]+\.[0-9]+' "$ROOT_DIR/src/AssemblyInfo.cs" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)"
    TAG="v${PARSED:-1.6.0}"
fi
TAG="${TAG:-v1.6.0}"
SEMVER="${TAG#v}"

# 2. Build native Linux binary stamped with exact release version
bash "$SCRIPT_DIR/build.sh" "$TAG"

BUILD_DIR="$SCRIPT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"

# 3. Primary Linux asset: Portable Type-2 AppImage (WPMPill-Linux.AppImage)
APPDIR="$BUILD_DIR/WPMPill.AppDir"
rm -rf "$APPDIR"
mkdir -p \
    "$APPDIR/usr/bin" \
    "$APPDIR/usr/share/wpmpill/fonts" \
    "$APPDIR/usr/share/applications" \
    "$APPDIR/usr/share/icons/hicolor/scalable/apps"

install -m 755 "$BUILD_DIR/wpmpill" "$APPDIR/usr/bin/wpmpill"
cp "$BUILD_DIR/fonts/"*.ttf "$APPDIR/usr/share/wpmpill/fonts/"
install -m 644 "$SCRIPT_DIR/wpmpill.desktop" "$APPDIR/wpmpill.desktop"
install -m 644 "$SCRIPT_DIR/wpmpill.desktop" "$APPDIR/usr/share/applications/wpmpill.desktop"
install -m 644 "$SCRIPT_DIR/wpmpill-icon.svg" "$APPDIR/wpmpill.svg"
install -m 644 "$SCRIPT_DIR/wpmpill-icon.svg" "$APPDIR/.DirIcon"
install -m 644 "$SCRIPT_DIR/wpmpill-icon.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/wpmpill.svg"

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
if [ -n "${DISPLAY:-}" ] && [ -z "${WPMPILL_NATIVE_WAYLAND:-}" ]; then
    export GDK_BACKEND=x11
fi
exec "$HERE/usr/bin/wpmpill" "$@"
EOF
chmod +x "$APPDIR/AppRun"

APPIMAGETOOL="${APPIMAGETOOL:-$BUILD_DIR/appimagetool-x86_64.AppImage}"
if [[ ! -x "$APPIMAGETOOL" ]]; then
    echo "Fetching official appimagetool..."
    curl -fsSL -o "$APPIMAGETOOL" \
        "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
    chmod +x "$APPIMAGETOOL"
fi

VER_APPIMAGE="WPMPill-Linux-${TAG}.AppImage"
LATEST_APPIMAGE="WPMPill-Linux.AppImage"
ARCH=x86_64 "$APPIMAGETOOL" --appimage-extract-and-run --no-appstream "$APPDIR" "$DIST_DIR/$VER_APPIMAGE"
chmod +x "$DIST_DIR/$VER_APPIMAGE"
cp "$DIST_DIR/$VER_APPIMAGE" "$DIST_DIR/$LATEST_APPIMAGE"

# 4. Secondary Linux asset: Debian/Ubuntu .deb
ARCH_DEB="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
DEB_ROOT="$BUILD_DIR/deb-pkg"
rm -rf "$DEB_ROOT"
mkdir -p \
    "$DEB_ROOT/DEBIAN" \
    "$DEB_ROOT/usr/bin" \
    "$DEB_ROOT/usr/share/wpmpill/fonts" \
    "$DEB_ROOT/usr/share/applications" \
    "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps"

install -m 755 "$BUILD_DIR/wpmpill" "$DEB_ROOT/usr/bin/wpmpill"
cp "$BUILD_DIR/fonts/"*.ttf "$DEB_ROOT/usr/share/wpmpill/fonts/"
install -m 644 "$SCRIPT_DIR/wpmpill.desktop" "$DEB_ROOT/usr/share/applications/wpmpill.desktop"
install -m 644 "$SCRIPT_DIR/wpmpill-icon.svg" "$DEB_ROOT/usr/share/icons/hicolor/scalable/apps/wpmpill.svg"

cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: wpmpill
Version: ${SEMVER}
Section: utils
Priority: optional
Architecture: ${ARCH_DEB}
Maintainer: Tashin Ishrak <tashinsmotion@users.noreply.github.com>
Homepage: https://github.com/TashinIshrak/WPM-Pill
Depends: libgtk-3-0 | libgtk-3-0t64, libx11-6, libxi6, libatspi2.0-0 | libatspi2.0-0t64, libfontconfig1
Description: Live WPM typing speed pill beside your cursor
 WPMPill by TashinsMotion floats only your real-time typing speed (WPM)
 beside your text cursor with 120 Hz spring motion, frosted glassmorphism,
 bundled DM Sans typography, automatic GitHub updates, zero keylogging, and 0% idle CPU.
EOF

VER_DEB="WPMPill-Linux-${TAG}.deb"
LATEST_DEB="WPMPill-Linux.deb"
dpkg-deb --root-owner-group --build "$DEB_ROOT" "$DIST_DIR/$VER_DEB"
cp "$DIST_DIR/$VER_DEB" "$DIST_DIR/$LATEST_DEB"

# 5. Secondary Linux asset: Portable .tar.gz for Fedora / Arch / openSUSE
TAR_STAGE="$BUILD_DIR/WPMPill-Linux-${TAG}"
rm -rf "$TAR_STAGE"
mkdir -p "$TAR_STAGE/fonts"
install -m 755 "$BUILD_DIR/wpmpill" "$TAR_STAGE/wpmpill"
cp "$BUILD_DIR/fonts/"*.ttf "$TAR_STAGE/fonts/"
install -m 644 "$SCRIPT_DIR/wpmpill.desktop" "$TAR_STAGE/wpmpill.desktop"
install -m 644 "$SCRIPT_DIR/wpmpill-icon.svg" "$TAR_STAGE/wpmpill.svg"
install -m 755 "$SCRIPT_DIR/install.sh" "$TAR_STAGE/install.sh"

VER_TAR="WPMPill-Linux-${TAG}.tar.gz"
LATEST_TAR="WPMPill-Linux.tar.gz"
tar -C "$BUILD_DIR" -czf "$DIST_DIR/$VER_TAR" "WPMPill-Linux-${TAG}"
cp "$DIST_DIR/$VER_TAR" "$DIST_DIR/$LATEST_TAR"

SHA_FILE="WPMPill-Linux-${TAG}.sha256.txt"
(
    cd "$DIST_DIR"
    sha256sum "$VER_APPIMAGE" "$LATEST_APPIMAGE" "$VER_DEB" "$LATEST_DEB" "$VER_TAR" "$LATEST_TAR" > "$SHA_FILE"
)

echo "Packaged Linux AppImage: $DIST_DIR/$VER_APPIMAGE"
echo "Packaged Linux .deb:     $DIST_DIR/$VER_DEB"
echo "Packaged Linux .tar.gz:  $DIST_DIR/$VER_TAR"
echo "Checksums saved:         $DIST_DIR/$SHA_FILE"
