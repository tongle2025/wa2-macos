#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXE_PATH="${1:-}"
EXPECTED_SHA256="1a93d3126a90c68d07c0f79ec19e3b282b3084538e1f92c3456525ba93103ae1"

if [[ -z "$EXE_PATH" || ! -f "$EXE_PATH" ]]; then
    echo "Usage: $0 /path/to/WA2_Special_cn.exe"
    exit 1
fi

ACTUAL_SHA256="$(shasum -a 256 "$EXE_PATH" | awk '{print $1}')"
if [[ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]]; then
    echo "Error: WA2_Special_cn.exe SHA-256 mismatch!"
    echo "  Expected: $EXPECTED_SHA256"
    echo "  Actual:   $ACTUAL_SHA256"
    exit 1
fi

if [[ ! -d "$REPO_ROOT/engine/generated/wa2-win64" || ! -d "$REPO_ROOT/engine/generated/shared-aot" ]]; then
    echo "Error: Main game engine/generated/{wa2-win64,shared-aot} is required before lifting SC."
    echo "Run ./scripts/lift_wa2.sh /path/to/WA2_chs.exe first."
    exit 1
fi

# 1. Build native macOS ARM64 winrecomp if missing
if [[ ! -x "$REPO_ROOT/build/winrecomp/winrecomp" ]]; then
    if [[ ! -d "$REPO_ROOT/third_party/zydis" ]]; then
        echo "==> Cloning zyantific/zydis..."
        mkdir -p "$REPO_ROOT/third_party"
        git clone --depth 1 --recursive https://github.com/zyantific/zydis.git "$REPO_ROOT/third_party/zydis"
    fi
    echo "==> Building native winrecomp..."
    cmake -S "$REPO_ROOT/scripts/winrecomp-macos" -B "$REPO_ROOT/build/winrecomp" -DCMAKE_BUILD_TYPE=Release
    cmake --build "$REPO_ROOT/build/winrecomp" -j "$(sysctl -n hw.ncpu)"
fi

# 2. Ensure isolated Python 3.11+ venv with pefile + capstone
VENV_DIR="$REPO_ROOT/build/pyvenv-lift"
if [[ ! -x "$VENV_DIR/bin/python" ]]; then
    PY_BIN=""
    for cand in /opt/homebrew/bin/python3.13 /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3.11 "$(command -v python3 || true)"; do
        if [[ -n "$cand" && -x "$cand" ]]; then
            PY_BIN="$cand"
            break
        fi
    done
    if [[ -z "$PY_BIN" ]]; then
        echo "Error: Python 3.11+ not found. Install via: brew install python@3.11"
        exit 1
    fi
    echo "==> Creating lift venv with $PY_BIN..."
    "$PY_BIN" -m venv "$VENV_DIR"
    "$VENV_DIR/bin/pip" install --upgrade pip pefile capstone
fi

# 3. Run macOS SC AOT generator
"$VENV_DIR/bin/python" "$REPO_ROOT/scripts/gen_sc_aot_macos.py" "$EXE_PATH"

echo "==> Done! Now run: ./scripts/build_sc_macos.sh"
