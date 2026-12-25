#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$SCRIPT_DIR/build/scrcpyAUTO.app"
SCRCPY_SRC="${1:-}"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

echo "Compiling scrcpyAUTO (arm64)..."
swiftc -O \
  -target arm64-apple-macos13.0 \
  -framework AppKit \
  -framework Carbon \
  -framework ApplicationServices \
  -framework AVFoundation \
  -framework CoreMediaIO \
  -framework CoreMedia \
  -framework CoreImage \
  "$SCRIPT_DIR/Sources/"*.swift \
  -o "$APP_DIR/Contents/MacOS/scrcpyAUTO"

cp "$SCRIPT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"

if [[ -n "$SCRCPY_SRC" && -d "$SCRCPY_SRC" ]]; then
  echo "Bundling scrcpy from $SCRCPY_SRC..."
  rm -rf "$APP_DIR/Contents/Resources/scrcpy"
  cp -R "$SCRCPY_SRC" "$APP_DIR/Contents/Resources/scrcpy"
  if [[ -f "$SCRCPY_SRC/scrcpy.png" ]]; then
    ICONSET="$SCRIPT_DIR/build/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    for sz in 16 32 128 256 512; do
      sips -z "$sz" "$sz" "$SCRCPY_SRC/scrcpy.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
      sz2=$((sz * 2))
      sips -z "$sz2" "$sz2" "$SCRCPY_SRC/scrcpy.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
    rm -rf "$ICONSET"
  fi
fi

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "Built: $APP_DIR"
