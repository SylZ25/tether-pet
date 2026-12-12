#!/bin/bash
# Build Tether.app from src/*.swift and bundle default sprites.
#   ./build.sh            Universal build (Apple silicon + Intel) into build/Tether.app
#   ./build.sh --native   Only this Mac's architecture (faster while developing)
#   ./build.sh --install  Build and install into /Applications/Tether.app (combine freely)
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=0
ARCHS="arm64 x86_64"
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --native) ARCHS="$(uname -m)" ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Info.plist)"
OUT="build/Tether.app"
rm -rf build
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources/sprites" build/obj

SLICES=()
for arch in $ARCHS; do
  echo "Compiling $arch…"
  # The Command Line Tools ship one back-deployment library without an Intel slice; the linker
  # skips it harmlessly (nothing here needs it), so that one warning is filtered out.
  swiftc -swift-version 5 -O -target "$arch-apple-macos$MIN_MACOS" src/*.swift -o "build/obj/Tether-$arch" \
    -framework Cocoa -framework AVFoundation -framework UniformTypeIdentifiers -framework ServiceManagement \
    2> >(grep -v 'libswiftCompatibilityPacks' >&2)
  SLICES+=("build/obj/Tether-$arch")
done
lipo -create "${SLICES[@]}" -output "$OUT/Contents/MacOS/Tether"
rm -rf build/obj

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
echo "Built: $PWD/$OUT ($(lipo -archs "$OUT/Contents/MacOS/Tether"))"

if [ "$INSTALL" = 1 ]; then
  if [ -d /Applications/Tether.app ]; then
    rm -rf /Applications/Tether.app.prev
    mv /Applications/Tether.app /Applications/Tether.app.prev
  fi
  ditto "$OUT" /Applications/Tether.app
  rm -rf /Applications/Tether.app.prev
  echo "Installed: /Applications/Tether.app"
fi
