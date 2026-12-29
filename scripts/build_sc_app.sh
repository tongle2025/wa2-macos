#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENGINE_DIR="$ROOT/engine"
BUILD_DIR="$ENGINE_DIR/build/macos-arm64-sc"
APP_DIR="/Applications/WHITE ALBUM2 Special Contents.app"

if [[ ! -f "$ENGINE_DIR/generated/special-contents/aot/sources.cmake" ]]; then
    echo "Error: engine/generated/special-contents/aot/ not found."
    echo "Run ./scripts/lift_sc.sh /path/to/WA2_Special_cn.exe first."
    exit 1
fi

cmake -S "$ENGINE_DIR/hosts" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DWA2_ENABLE_DERIVED_FASTPATHS=OFF \
    -DWA2_SPECIAL_CONTENTS=ON
cmake --build "$BUILD_DIR" --target wa2_special_native -j "$(sysctl -n hw.ncpu)"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/game"
cp "$ROOT/packaging/Info_sc.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT/packaging/launch_sc" "$APP_DIR/Contents/MacOS/launch"
chmod +x "$APP_DIR/Contents/MacOS/launch"
if [ -f "$ROOT/packaging/AppIcon_sc.icns" ]; then
    cp "$ROOT/packaging/AppIcon_sc.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

pkill -f "$APP_DIR/Contents/MacOS/WA2_Special_macOS_arm64" 2>/dev/null || true
sleep 0.2
cp "$BUILD_DIR/WA2_Special_macOS_arm64" "$APP_DIR/Contents/MacOS/WA2_Special_macOS_arm64"
chmod +x "$APP_DIR/Contents/MacOS/WA2_Special_macOS_arm64"

codesign --force --deep --sign - "$APP_DIR"
echo "Build and installation succeeded: $APP_DIR"
