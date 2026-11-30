#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENGINE_DIR="$ROOT/engine"
BUILD_DIR="$ENGINE_DIR/build/macos-arm64"
APP_DIR="/Applications/WHITE ALBUM2.app"

if [[ ! -f "$ENGINE_DIR/generated/shared-aot/functions_hot.cpp" ]]; then
    echo "Error: engine/generated/ not found. Run ./scripts/lift_wa2.sh /path/to/WA2_chs.exe first."
    exit 1
fi

cmake -S "$ENGINE_DIR/hosts" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DWA2_ENABLE_DERIVED_FASTPATHS=OFF
cmake --build "$BUILD_DIR" --target wa2_native -j "$(sysctl -n hw.ncpu)"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/game"
cp "$ROOT/packaging/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/packaging/launch" "$APP_DIR/Contents/MacOS/launch"
chmod +x "$APP_DIR/Contents/MacOS/launch"
if [ -f "$ROOT/packaging/AppIcon.icns" ]; then
    cp "$ROOT/packaging/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

pkill -f "$APP_DIR/Contents/MacOS/WA2_macOS_arm64" 2>/dev/null || true
sleep 0.2
cp "$BUILD_DIR/WA2_macOS_arm64" "$APP_DIR/Contents/MacOS/WA2_macOS_arm64"
chmod +x "$APP_DIR/Contents/MacOS/WA2_macOS_arm64"

codesign --force --deep --sign - "$APP_DIR"
echo "Build and installation succeeded: $APP_DIR"
