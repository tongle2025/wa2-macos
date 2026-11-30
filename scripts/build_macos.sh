#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$REPO_ROOT/engine/build/macos-arm64"

if [[ ! -f "$REPO_ROOT/engine/generated/shared-aot/functions_hot.cpp" ]]; then
    echo "Error: engine/generated/ not found. Run ./scripts/lift_wa2.sh /path/to/WA2_chs.exe first."
    exit 1
fi

cmake -S "$REPO_ROOT/engine/hosts" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DWA2_ENABLE_DERIVED_FASTPATHS=OFF

cmake --build "$BUILD_DIR" --target wa2_native -j "$(sysctl -n hw.ncpu)"

echo "==> Built: $BUILD_DIR/WA2_macOS_arm64"
