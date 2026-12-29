#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$REPO_ROOT/engine/build/macos-arm64-sc"
CHECKS="OFF"

if [[ "${1:-}" == "--checks" ]]; then
    CHECKS="ON"
fi

if [[ ! -f "$REPO_ROOT/engine/generated/special-contents/aot/sources.cmake" ]]; then
    echo "Error: engine/generated/special-contents/aot/ not found."
    echo "Run ./scripts/lift_sc.sh /path/to/WA2_Special_cn.exe first."
    exit 1
fi

cmake -S "$REPO_ROOT/engine/hosts" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DWA2_ENABLE_DERIVED_FASTPATHS=OFF \
    -DWA2_SPECIAL_CONTENTS=ON \
    -DWA2_SPECIAL_CHECKS="$CHECKS"

cmake --build "$BUILD_DIR" --target wa2_special_native -j "$(sysctl -n hw.ncpu)"

echo "==> Built: $BUILD_DIR/WA2_Special_macOS_arm64"
