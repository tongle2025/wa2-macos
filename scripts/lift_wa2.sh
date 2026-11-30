#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXE_PATH="${1:-$REPO_ROOT/input/WA2_chs.exe}"

if [[ ! -f "$EXE_PATH" ]]; then
    echo "Error: WA2_chs.exe not found at: $EXE_PATH"
    echo "Usage: $0 /path/to/WA2_chs.exe"
    exit 1
fi

# 1. Clone Zydis if missing
if [[ ! -d "$REPO_ROOT/third_party/zydis" ]]; then
    echo "==> Cloning zyantific/zydis..."
    mkdir -p "$REPO_ROOT/third_party"
    git clone --depth 1 --recursive https://github.com/zyantific/zydis.git "$REPO_ROOT/third_party/zydis"
fi

# 2. Build native macOS ARM64 winrecomp
if [[ ! -x "$REPO_ROOT/build/winrecomp/winrecomp" ]]; then
    echo "==> Building winrecomp..."
    cmake -S "$REPO_ROOT/scripts/winrecomp-macos" -B "$REPO_ROOT/build/winrecomp" -DCMAKE_BUILD_TYPE=Release
    cmake --build "$REPO_ROOT/build/winrecomp" -j "$(sysctl -n hw.ncpu)"
fi

# 3. Generate graphics-abi/source_abi.hpp
echo "==> Generating graphics-abi..."
python3 "$REPO_ROOT/scripts/gen_graphics_abi_macos.py"

# 4. Lift WA2_chs.exe -> engine/generated/{static-data,shared-aot,codepages}
echo "==> Lifting $EXE_PATH..."
PYTHONPATH="$REPO_ROOT/scripts/py39compat${PYTHONPATH:+:$PYTHONPATH}" \
    python3 "$REPO_ROOT/scripts/gen_static_and_aot.py" "$EXE_PATH"

echo "==> Done! Now run: ./scripts/build_macos.sh"
