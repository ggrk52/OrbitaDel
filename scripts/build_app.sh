#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="TaskRadar"
BUNDLE_ID="com.local.TaskRadar"
BUILD_APP_DIR="$ROOT_DIR/build/${APP_NAME}.app"
INSTALL_DIR="$HOME/Applications"
INSTALL_APP_DIR="$INSTALL_DIR/${APP_NAME}.app"

if ! xcodebuild -version >/dev/null 2>&1; then
    if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

echo "1/5 Building release binary..."
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BINARY_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -x "$BINARY_PATH" ]]; then
    echo "Error: compiled binary not found at $BINARY_PATH" >&2
    exit 1
fi

echo "2/5 Generating app icon..."
TMP_ICON_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_ICON_DIR"' EXIT
ICONSET_DIR="$TMP_ICON_DIR/${APP_NAME}.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'SWIFT'
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in specs {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(px)
    let inset = s * 0.08
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22)

    let gradient = NSGradient(
        colors: [
            NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.28, alpha: 1),
            NSColor(calibratedRed: 0.14, green: 0.34, blue: 0.68, alpha: 1)
        ]
    )!
    gradient.draw(in: path, angle: -55)

    NSColor.white.withAlphaComponent(0.22).setStroke()
    for factor in [0.62, 0.40] {
        let r = (s - 2 * inset) * factor
        let ringRect = NSRect(x: (s - r) / 2, y: (s - r) / 2, width: r, height: r)
        let ring = NSBezierPath(ovalIn: ringRect)
        ring.lineWidth = max(1, s * 0.025)
        ring.stroke()
    }

    // Center bolt
    let bolt = NSBezierPath()
    bolt.move(to: NSPoint(x: s * 0.54, y: s * 0.74))
    bolt.line(to: NSPoint(x: s * 0.38, y: s * 0.49))
    bolt.line(to: NSPoint(x: s * 0.51, y: s * 0.49))
    bolt.line(to: NSPoint(x: s * 0.45, y: s * 0.26))
    bolt.line(to: NSPoint(x: s * 0.63, y: s * 0.52))
    bolt.line(to: NSPoint(x: s * 0.50, y: s * 0.52))
    bolt.close()
    NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.22, alpha: 1).setFill()
    bolt.fill()

    NSGraphicsContext.restoreGraphicsState()

    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: outDir.appendingPathComponent(filename))
}
SWIFT

ICNS_PATH="$TMP_ICON_DIR/${APP_NAME}.icns"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

echo "3/5 Assembling .app bundle..."
rm -rf "$BUILD_APP_DIR"
mkdir -p "$BUILD_APP_DIR/Contents/MacOS" "$BUILD_APP_DIR/Contents/Resources"

cp "$BINARY_PATH" "$BUILD_APP_DIR/Contents/MacOS/$APP_NAME"
cp "$ICNS_PATH" "$BUILD_APP_DIR/Contents/Resources/${APP_NAME}.icns"

cat > "$BUILD_APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "4/5 Signing ad-hoc..."
codesign --force --deep --sign - "$BUILD_APP_DIR"

echo "5/5 Installing to $INSTALL_APP_DIR..."
mkdir -p "$INSTALL_DIR"
rm -rf "$INSTALL_APP_DIR"
cp -R "$BUILD_APP_DIR" "$INSTALL_APP_DIR"
codesign --verify --deep --strict "$INSTALL_APP_DIR"

echo "Done! Installed at $INSTALL_APP_DIR"
SWIFT_PID_LIST="$(pgrep -x "$APP_NAME" || true)"
if [[ -n "$SWIFT_PID_LIST" ]]; then
    echo "Note: $APP_NAME is currently running (PID: $SWIFT_PID_LIST). Restart it to use the new build."
fi
