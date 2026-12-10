#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/NVControl.app"
ICONSET="$DIST/AppIcon.iconset"

cd "$ROOT"
echo "[1/4] Building NVControl (release)..."
# shellcheck disable=SC2086
swift build -c release ${SWIFT_BUILD_FLAGS:-}

BIN="$ROOT/.build/release/NVControl"
if [ ! -x "$BIN" ]; then
  echo "STOP: built binary not found at $BIN" >&2
  exit 1
fi

echo "[2/4] Generating macOS AppIcon.icns..."
rm -rf "$APP" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ICONSET"

swift - "$DIST/icon_1024.png" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments[1]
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

let inset = s * 0.06
let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
let radius = s * 0.22
let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let bgGrad = CGGradient(
    colorsSpace: cs,
    colors: [
        CGColor(red: 0.08, green: 0.11, blue: 0.10, alpha: 1.0),
        CGColor(red: 0.14, green: 0.21, blue: 0.12, alpha: 1.0)
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

let glow = CGGradient(
    colorsSpace: cs,
    colors: [
        CGColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.42),
        CGColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.0)
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: s * 0.5, y: s * 0.52), startRadius: 0,
                       endCenter: CGPoint(x: s * 0.5, y: s * 0.52), endRadius: s * 0.46, options: [])
ctx.restoreGState()

ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 0.6))
ctx.setLineWidth(s * 0.018)
ctx.strokePath()

let center = CGPoint(x: s * 0.5, y: s * 0.47)
let arcR = s * 0.28
ctx.setLineCap(.round)
ctx.setLineWidth(s * 0.065)

ctx.addArc(center: center, radius: arcR, startAngle: .pi * 1.15, endAngle: -.pi * 0.15, clockwise: true)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
ctx.strokePath()

ctx.addArc(center: center, radius: arcR, startAngle: .pi * 1.15, endAngle: .pi * 0.16, clockwise: true)
ctx.setStrokeColor(CGColor(red: 0.463, green: 0.725, blue: 0.0, alpha: 1.0))
ctx.strokePath()

let needleAngle: CGFloat = .pi * 0.24
ctx.move(to: center)
ctx.addLine(to: CGPoint(x: center.x + cos(needleAngle) * arcR * 0.82, y: center.y + sin(needleAngle) * arcR * 0.82))
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.setLineWidth(s * 0.045)
ctx.strokePath()

let dotR = s * 0.055
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
ctx.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
let font = NSFont.systemFont(ofSize: s * 0.175, weight: .heavy)
let str = NSAttributedString(string: "NV", attributes: [
    .font: font,
    .foregroundColor: NSColor(calibratedRed: 0.78, green: 0.97, blue: 0.45, alpha: 1.0)
])
let sz = str.size()
str.draw(at: CGPoint(x: (s - sz.width) / 2, y: s * 0.14))
NSGraphicsContext.restoreGraphicsState()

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
rm -f "$DIST/icon_1024.png"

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
    <string>en</string>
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
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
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
