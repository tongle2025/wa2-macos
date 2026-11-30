#!/bin/zsh
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
GAME_ROOT="${WA2_GAME_ROOT:-/Applications/WHITE ALBUM2.app/Contents/Resources/game}"

exec "$REPO_ROOT/engine/build/macos-arm64/WA2_macOS_arm64" \
  --root "$GAME_ROOT" \
  "$@"
