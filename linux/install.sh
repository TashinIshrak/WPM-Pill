#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${HOME}/.local"

mkdir -p "$PREFIX/bin" "$PREFIX/share/wpmpill/fonts" "$PREFIX/share/applications" "$PREFIX/share/icons/hicolor/scalable/apps"

install -m 755 "$SCRIPT_DIR/wpmpill" "$PREFIX/bin/wpmpill"
cp "$SCRIPT_DIR/fonts/"*.ttf "$PREFIX/share/wpmpill/fonts/"
install -m 644 "$SCRIPT_DIR/wpmpill.svg" "$PREFIX/share/icons/hicolor/scalable/apps/wpmpill.svg"

sed "s|^Exec=wpmpill|Exec=$PREFIX/bin/wpmpill|" "$SCRIPT_DIR/wpmpill.desktop" > "$PREFIX/share/applications/wpmpill.desktop"
chmod 644 "$PREFIX/share/applications/wpmpill.desktop"

echo "Installed WPMPill to $PREFIX/bin/wpmpill"
echo "Run 'wpmpill' (ensure ~/.local/bin is in PATH) or open WPMPill from your app launcher."
