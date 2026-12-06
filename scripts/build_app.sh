#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="OrbitaDel"
DISPLAY_NAME="Орбита Дел"
BUNDLE_ID="dev.orbitadel.app"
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
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.225, yRadius: s * 0.225)

    // Obsidian squircle backdrop (#172033 -> #0B0E16)
    let gradient = NSGradient(
        colors: [
            NSColor(calibratedRed: 0.090, green: 0.125, blue: 0.200, alpha: 1),
            NSColor(calibratedRed: 0.043, green: 0.055, blue: 0.086, alpha: 1)
        ]
    )!
    gradient.draw(in: path, angle: -55)

    // Fine inner rim highlight
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.lineWidth = max(1, s * 0.014)
    path.stroke()

    let center = NSPoint(x: s * 0.5, y: s * 0.5)
    let orbitRadius = s * 0.275

    // Subtle full orbital track
    NSColor.white.withAlphaComponent(0.10).setStroke()
    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: orbitRadius, startAngle: 0, endAngle: 360, clockwise: false)
    track.lineWidth = max(1, s * 0.018)
    track.stroke()

    // 270-degree cobalt countdown sweep (12 o'clock clockwise to 9 o'clock in Cocoa coords: 90 -> 180 clockwise)
    let arcPath = NSBezierPath()
    arcPath.appendArc(withCenter: center, radius: orbitRadius, startAngle: 90, endAngle: 180, clockwise: true)
    arcPath.lineWidth = max(2, s * 0.056)
    arcPath.lineCapStyle = .round
    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        let stroked = arcPath.cgPath.copy(
            strokingWithWidth: arcPath.lineWidth,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 4
        )
        ctx.addPath(stroked)
        ctx.clip()
        let cgColors = [
            NSColor(calibratedRed: 0.475, green: 0.753, blue: 1.000, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.220, green: 0.545, blue: 0.992, alpha: 1).cgColor
        ] as CFArray
        let cgGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: [0, 1])!
        ctx.drawLinearGradient(
            cgGrad,
            start: NSPoint(x: center.x, y: center.y + orbitRadius),
            end: NSPoint(x: center.x - orbitRadius, y: center.y - orbitRadius * 0.3),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    // Central beacon dot (#F0F6FC)
    let beaconR = s * 0.075
    let beaconRect = NSRect(x: center.x - beaconR, y: center.y - beaconR, width: beaconR * 2, height: beaconR * 2)
    NSColor(calibratedRed: 0.941, green: 0.965, blue: 0.988, alpha: 1).setFill()
    NSBezierPath(ovalIn: beaconRect).fill()

    // Coral signal node at 9 o'clock (#FF6B57) with soft halo ring
    let nodeCenter = NSPoint(x: center.x - orbitRadius, y: center.y)
    let haloR = s * 0.095
    let haloRect = NSRect(x: nodeCenter.x - haloR, y: nodeCenter.y - haloR, width: haloR * 2, height: haloR * 2)
    NSColor(calibratedRed: 1.000, green: 0.420, blue: 0.341, alpha: 0.35).setStroke()
    let haloPath = NSBezierPath(ovalIn: haloRect)
    haloPath.lineWidth = max(1, s * 0.018)
    haloPath.stroke()

    let nodeR = s * 0.060
    let nodeRect = NSRect(x: nodeCenter.x - nodeR, y: nodeCenter.y - nodeR, width: nodeR * 2, height: nodeR * 2)
    NSColor(calibratedRed: 1.000, green: 0.420, blue: 0.341, alpha: 1).setFill()
    NSBezierPath(ovalIn: nodeRect).fill()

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
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 OrbitaDel Contributors. Released under the MIT License.</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "4/5 Signing ad-hoc with Hardened Runtime..."
codesign --force --deep --options runtime --sign - "$BUILD_APP_DIR"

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
