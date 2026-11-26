#!/usr/bin/env bash
# Builds build/TodoBar.app with Xcode (Release).
#   scripts/build-app.sh            build only
#   scripts/build-app.sh --install  also copy to ~/Applications and (re)launch
# Signs ad hoc unless Config/Local.xcconfig sets a DEVELOPMENT_TEAM.
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v xcodegen >/dev/null && [[ project.yml -nt TodoBar.xcodeproj/project.pbxproj ]]; then
  xcodegen generate --quiet
fi

xcodebuild -project TodoBar.xcodeproj -scheme TodoBar -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

rm -rf build/TodoBar.app
ditto build/DerivedData/Build/Products/Release/TodoBar.app build/TodoBar.app
echo "Built build/TodoBar.app"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/TodoBar.app"
  mkdir -p "$HOME/Applications"
  pkill -x TodoBar 2>/dev/null && sleep 1 || true
  rm -rf "$DEST"
  ditto build/TodoBar.app "$DEST"
  open "$DEST"
  echo "Installed and launched $DEST"
fi
