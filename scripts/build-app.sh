#!/usr/bin/env bash
# Builds build/TodoBar.app (menu bar app + bundled todo-bar-mcp).
#   scripts/build-app.sh            build only
#   scripts/build-app.sh --install  also copy to ~/Applications and (re)launch
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product TodoBar
swift build -c "$CONFIG" --product todo-bar-mcp
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/TodoBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/TodoBar" "$APP/Contents/MacOS/TodoBar"
cp "$BIN/todo-bar-mcp" "$APP/Contents/MacOS/todo-bar-mcp"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature: enough to run locally and for SMAppService (launch at login).
codesign --force --sign - "$APP/Contents/MacOS/todo-bar-mcp"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/TodoBar.app"
  mkdir -p "$HOME/Applications"
  pkill -x TodoBar 2>/dev/null || true
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  open "$DEST"
  echo "Installed and launched $DEST"
  echo "MCP server: $DEST/Contents/MacOS/todo-bar-mcp"
fi
