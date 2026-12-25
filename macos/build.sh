#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCES_DIR="$SCRIPT_DIR/Sources"
BUILD_DIR="$SCRIPT_DIR/build"
APP_DIR="$BUILD_DIR/WPMPill.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FONTS_DIR="$RESOURCES_DIR/Fonts"

NATIVE_ONLY=false
if [[ "${1:-}" == "--native" ]]; then
    NATIVE_ONLY=true
fi

# Read single-source-of-truth version from src/AssemblyInfo.cs
FILE_VER="1.3.0.0"
if [[ -f "$ROOT_DIR/src/AssemblyInfo.cs" ]]; then
    PARSED="$(grep -oE 'AssemblyFileVersion\("[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?"\)' "$ROOT_DIR/src/AssemblyInfo.cs" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n 1 || true)"
    if [[ -n "$PARSED" ]]; then
        FILE_VER="$PARSED"
    fi
fi
SHORT_VER="$(echo "$FILE_VER" | awk -F. '{printf "%s.%s.%s", $1, $2, $3}')"

echo "Building WPMPill for macOS (v$SHORT_VER / $FILE_VER)..."

rm -rf "$BUILD_DIR"
mkdir -p "$MACOS_DIR" "$FONTS_DIR"

SWIFT_FILES=(
    "$SOURCES_DIR/Settings.swift"
    "$SOURCES_DIR/DailyStats.swift"
    "$SOURCES_DIR/AutoUpdater.swift"
    "$SOURCES_DIR/FontLibrary.swift"
    "$SOURCES_DIR/WpmTracker.swift"
    "$SOURCES_DIR/CaretTracker.swift"
    "$SOURCES_DIR/PillRenderer.swift"
    "$SOURCES_DIR/PillOverlay.swift"
    "$SOURCES_DIR/ModernControls.swift"
    "$SOURCES_DIR/SettingsWindow.swift"
    "$SOURCES_DIR/AppDelegate.swift"
    "$SOURCES_DIR/main.swift"
)

FRAMEWORKS=(
    -framework Cocoa
    -framework CoreGraphics
    -framework CoreText
    -framework CoreImage
    -framework ApplicationServices
    -framework QuartzCore
)

if [[ "$NATIVE_ONLY" == true ]]; then
    HOST_ARCH="$(uname -m)"
    echo "Compiling native ($HOST_ARCH)..."
    swiftc -swift-version 5 -O \
        -target "${HOST_ARCH}-apple-macos12.0" \
        "${FRAMEWORKS[@]}" \
        "${SWIFT_FILES[@]}" \
        -o "$MACOS_DIR/WPMPill"
else
    echo "Compiling Universal binary (arm64 + x86_64)..."
    swiftc -swift-version 5 -O \
        -target arm64-apple-macos12.0 \
        "${FRAMEWORKS[@]}" \
        "${SWIFT_FILES[@]}" \
        -o "$BUILD_DIR/WPMPill-arm64"

    swiftc -swift-version 5 -O \
        -target x86_64-apple-macos12.0 \
        "${FRAMEWORKS[@]}" \
        "${SWIFT_FILES[@]}" \
        -o "$BUILD_DIR/WPMPill-x86_64"

    lipo -create "$BUILD_DIR/WPMPill-arm64" "$BUILD_DIR/WPMPill-x86_64" -output "$MACOS_DIR/WPMPill"
    rm -f "$BUILD_DIR/WPMPill-arm64" "$BUILD_DIR/WPMPill-x86_64"
fi

chmod +x "$MACOS_DIR/WPMPill"

# Copy Info.plist and stamp exact version
cp "$SCRIPT_DIR/Info.plist" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $SHORT_VER" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $FILE_VER" "$CONTENTS_DIR/Info.plist"

# Bundle DM Sans TTF fonts (same official Google Fonts assets as Windows)
cp "$ROOT_DIR/assets/DMSans-Regular.ttf" "$FONTS_DIR/DMSans-Regular.ttf"
cp "$ROOT_DIR/assets/DMSans-Bold.ttf" "$FONTS_DIR/DMSans-Bold.ttf"

# Generate crisp Graphite + Warm Brass WPMPill AppIcon.icns
ICON_PNG="$BUILD_DIR/icon_1024.png"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICON_PNG" <<'SWIFT_ICON'
import Cocoa
import CoreGraphics
import CoreText

let outPath = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// macOS squircle graphite tile
let tile = CGRect(x: 84, y: 84, width: 856, height: 856)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 196, cornerHeight: 196, transform: nil)
ctx.addPath(tilePath)
ctx.setFillColor(NSColor(srgbRed: 18/255, green: 18/255, blue: 20/255, alpha: 1).cgColor)
ctx.fillPath()
ctx.addPath(tilePath)
ctx.setStrokeColor(NSColor(srgbRed: 237/255, green: 237/255, blue: 237/255, alpha: 0.14).cgColor)
ctx.setLineWidth(10)
ctx.strokePath()

// Signature floating pill with warm brass rim
let pill = CGRect(x: 192, y: 312, width: 640, height: 400)
let pillPath = CGPath(roundedRect: pill, cornerWidth: 200, cornerHeight: 200, transform: nil)
ctx.addPath(pillPath)
ctx.setFillColor(NSColor(srgbRed: 34/255, green: 27/255, blue: 18/255, alpha: 1).cgColor)
ctx.fillPath()
ctx.addPath(pillPath)
ctx.setStrokeColor(NSColor(srgbRed: 226/255, green: 164/255, blue: 77/255, alpha: 0.92).cgColor)
ctx.setLineWidth(20)
ctx.strokePath()

// Crisp centered "84" digits in warm amber gold
let font = NSFont.systemFont(ofSize: 236, weight: .bold)
let attr = NSAttributedString(string: "84", attributes: [
    .font: font,
    .foregroundColor: NSColor(srgbRed: 244/255, green: 196/255, blue: 114/255, alpha: 1)
])
let line = CTLineCreateWithAttributedString(attr)
let bounds = CTLineGetImageBounds(line, nil)
ctx.textMatrix = .identity
ctx.textPosition = CGPoint(x: pill.midX - bounds.midX, y: pill.midY - bounds.midY)
CTLineDraw(line, ctx)

NSGraphicsContext.restoreGraphicsState()
let pngData = rep.representation(using: .png, properties: [:])!
try pngData.write(to: URL(fileURLWithPath: outPath))
SWIFT_ICON

for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "$sz2" "$sz2" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR" "$ICON_PNG"

# Ad-hoc code sign so macOS Accessibility permissions remember the bundle cleanly
codesign --force --deep --sign - "$APP_DIR"

echo "Built successfully: $APP_DIR"
lipo -info "$MACOS_DIR/WPMPill"
