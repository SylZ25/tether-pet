#!/bin/bash
# Build Tether.app from src/*.swift and bundle default sprites.
#   ./build.sh            Build into build/Tether.app
#   ./build.sh --install  Build and install into /Applications/Tether.app
set -euo pipefail
cd "$(dirname "$0")"

OUT="build/Tether.app"
rm -rf build
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources/sprites"

swiftc -swift-version 5 -O src/*.swift -o "$OUT/Contents/MacOS/Tether" \
  -framework Cocoa -framework AVFoundation -framework UniformTypeIdentifiers -framework ServiceManagement

cp Info.plist "$OUT/Contents/Info.plist"
cp sprites/*.png "$OUT/Contents/Resources/sprites/"

# App icon from the default sprite (built-in tools only: sips + iconutil).
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
sips -s format png -c 660 660 sprites/idle.png --out build/icon-src.png >/dev/null
for size in 16 32 128 256 512; do
  sips -z $size $size build/icon-src.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) build/icon-src.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET" build/icon-src.png

codesign --force --sign - --identifier com.tetherpet.Tether "$OUT"
echo "Built: $PWD/$OUT"

if [ "${1:-}" = "--install" ]; then
  if [ -d /Applications/Tether.app ]; then
    rm -rf /Applications/Tether.app.prev
    mv /Applications/Tether.app /Applications/Tether.app.prev
  fi
  ditto "$OUT" /Applications/Tether.app
  rm -rf /Applications/Tether.app.prev
  echo "Installed: /Applications/Tether.app"
fi
