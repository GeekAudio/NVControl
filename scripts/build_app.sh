#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/NVControl.app"
ICONSET="$DIST/AppIcon.iconset"
ICON_SRC="$ROOT/assets/AppIconSource.jpg"

cd "$ROOT"
echo "[1/4] Building NVControl (release)..."
# shellcheck disable=SC2086
swift build -c release ${SWIFT_BUILD_FLAGS:-}

BIN="$ROOT/.build/release/NVControl"
if [ ! -x "$BIN" ]; then
  echo "STOP: built binary not found at $BIN" >&2
  exit 1
fi

echo "[2/4] Generating macOS squircle AppIcon.icns..."
rm -rf "$APP" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ICONSET"

if [ ! -f "$ICON_SRC" ]; then
  echo "STOP: icon source image missing at $ICON_SRC" >&2
  exit 1
fi

# Mask artwork into official macOS Tahoe/Sequoia continuous squircle with outer Dock margin, soft drop shadow, and subtle top glass rim
swift - "$ICON_SRC" "$DIST/icon_1024.png" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let srcPath = CommandLine.arguments[1]
let outPath = CommandLine.arguments[2]
guard let srcImg = NSImage(contentsOfFile: srcPath),
      let cgSrc = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source icon image\n", stderr)
    exit(1)
}

let px = 1024
let s = CGFloat(px)
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(
    data: nil,
    width: px,
    height: px,
    bitsPerComponent: 8,
    bytesPerRow: px * 4,
    space: cs,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
ctx.interpolationQuality = .high

// Apple HIG macOS app icon geometry: 824x824 squircle inside 1024x1024 canvas
let margin = s * 0.098
let iconRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
let squircle = NSBezierPath(roundedRect: iconRect, xRadius: iconRect.width * 0.225, yRadius: iconRect.height * 0.225)

func cgPath(from bezier: NSBezierPath) -> CGPath {
    let path = CGMutablePath()
    var pts = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<bezier.elementCount {
        switch bezier.element(at: i, associatedPoints: &pts) {
        case .moveTo: path.move(to: pts[0])
        case .lineTo: path.addLine(to: pts[0])
        case .curveTo, .cubicCurveTo: path.addCurve(to: pts[2], control1: pts[0], control2: pts[1])
        case .quadraticCurveTo: path.addQuadCurve(to: pts[1], control: pts[0])
        case .closePath: path.closeSubpath()
        @unknown default: break
        }
    }
    return path
}

let clipPath = cgPath(from: squircle)

// Soft macOS Dock elevation shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
ctx.addPath(clipPath)
ctx.setFillColor(CGColor(red: 0.06, green: 0.08, blue: 0.10, alpha: 1.0))
ctx.fillPath()
ctx.restoreGState()

// Draw artwork slightly zoomed inside squircle so turbine fills hero space crisply
ctx.saveGState()
ctx.addPath(clipPath)
ctx.clip()
let zoomInset = iconRect.width * -0.06
let drawRect = iconRect.insetBy(dx: zoomInset, dy: zoomInset)
ctx.draw(cgSrc, in: drawRect)

// Top glass reflection rim
let glassGrad = CGGradient(
    colorsSpace: cs,
    colors: [
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.16),
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawLinearGradient(
    glassGrad,
    start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
    end: CGPoint(x: iconRect.midX, y: iconRect.maxY - iconRect.height * 0.24),
    options: []
)
ctx.restoreGState()

// Crisp metallic inner rim border
ctx.saveGState()
ctx.addPath(clipPath)
ctx.setStrokeColor(CGColor(red: 0.72, green: 0.94, blue: 0.45, alpha: 0.26))
ctx.setLineWidth(4.0)
ctx.strokePath()
ctx.restoreGState()

let cgImg = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, cgImg, nil)
guard CGImageDestinationFinalize(dest) else { exit(1) }
SWIFT

for pair in \
  "16:icon_16x16.png" \
  "32:icon_16x16@2x.png" \
  "32:icon_32x32.png" \
  "64:icon_32x32@2x.png" \
  "128:icon_128x128.png" \
  "256:icon_128x128@2x.png" \
  "256:icon_256x256.png" \
  "512:icon_256x256@2x.png" \
  "512:icon_512x512.png" \
  "1024:icon_512x512@2x.png"
do
  sz="${pair%%:*}"
  name="${pair##*:}"
  sips -z "$sz" "$sz" "$DIST/icon_1024.png" --out "$ICONSET/$name" >/dev/null
done

python3 - "$ICONSET" "$APP/Contents/Resources/AppIcon.icns" <<'PY'
import pathlib, struct, sys
iconset = pathlib.Path(sys.argv[1])
out_icns = pathlib.Path(sys.argv[2])
mapping = [
    (b"icp4", "icon_16x16.png"),
    (b"ic11", "icon_16x16@2x.png"),
    (b"icp5", "icon_32x32.png"),
    (b"ic12", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic13", "icon_128x128@2x.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic14", "icon_256x256@2x.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
chunks = bytearray()
for ostype, name in mapping:
    data = (iconset / name).read_bytes()
    chunks += ostype + struct.pack(">I", len(data) + 8) + data
out_icns.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)
PY
rm -rf "$ICONSET"

echo "[3/4] Assembling NVControl.app bundle..."
cp "$BIN" "$APP/Contents/MacOS/NVControl"
chmod 755 "$APP/Contents/MacOS/NVControl"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleExecutable</key>
    <string>NVControl</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.xnpty.NVControl</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NVControl</string>
    <key>CFBundleDisplayName</key>
    <string>NVControl</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <false/>
</dict>
</plist>
PLIST

echo "[4/4] Signing NVControl.app..."
codesign --force --deep --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"
echo "DONE: $APP"
