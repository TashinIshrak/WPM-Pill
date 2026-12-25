#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"

mkdir -p "$BUILD_DIR/fonts"

echo "Checking Linux native dependencies via pkg-config..."
PKGS=(gtk+-3.0 x11 xi atspi-2 fontconfig)
for p in "${PKGS[@]}"; do
    if ! pkg-config --exists "$p"; then
        echo "ERROR: Missing development package '$p'." >&2
        echo "Install on Ubuntu/Debian: sudo apt-get install build-essential pkg-config libgtk-3-dev libx11-dev libxi-dev libatspi2.0-dev libfontconfig1-dev" >&2
        exit 1
    fi
done

CFLAGS="$(pkg-config --cflags "${PKGS[@]}")"
LIBS="$(pkg-config --libs "${PKGS[@]}")"

echo "Compiling native C++17 WPMPill for Linux..."
# shellcheck disable=SC2086
g++ -std=c++17 -O2 -Wall -Wextra -Wno-deprecated-declarations \
    $CFLAGS \
    "$SCRIPT_DIR/src/settings.cpp" \
    "$SCRIPT_DIR/src/wpm_tracker.cpp" \
    "$SCRIPT_DIR/src/font_library.cpp" \
    "$SCRIPT_DIR/src/pill_renderer.cpp" \
    "$SCRIPT_DIR/src/input_caret_engine.cpp" \
    "$SCRIPT_DIR/src/pill_overlay.cpp" \
    "$SCRIPT_DIR/src/settings_window.cpp" \
    "$SCRIPT_DIR/src/main.cpp" \
    -o "$BUILD_DIR/wpmpill" \
    $LIBS -lpthread

strip --strip-unneeded "$BUILD_DIR/wpmpill" 2>/dev/null || true

# Bundle shared DM Sans fonts alongside binary
if [[ -f "$ROOT_DIR/assets/DMSans-Regular.ttf" ]]; then
    cp "$ROOT_DIR/assets/DMSans-Regular.ttf" "$BUILD_DIR/fonts/"
fi
if [[ -f "$ROOT_DIR/assets/DMSans-Bold.ttf" ]]; then
    cp "$ROOT_DIR/assets/DMSans-Bold.ttf" "$BUILD_DIR/fonts/"
fi

echo "Built successfully: $BUILD_DIR/wpmpill ($(wc -c < "$BUILD_DIR/wpmpill") bytes)"
