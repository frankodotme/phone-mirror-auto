#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$SCRIPT_DIR/build/Phone Mirror Auto.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

echo "Compiling Phone Mirror Auto (arm64)..."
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
  -o "$APP_DIR/Contents/MacOS/PhoneMirrorAuto"

cp "$SCRIPT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"

if [[ -f "$SCRIPT_DIR/AppIcon.icns" ]]; then
  cp "$SCRIPT_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "Built: $APP_DIR"
