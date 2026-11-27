#!/usr/bin/env bash
# Builds build/Agido.app with Xcode (Release).
#   scripts/build-app.sh            build only
#   scripts/build-app.sh --install  also copy to ~/Applications and (re)launch
# Signs ad hoc unless Config/Local.xcconfig sets a DEVELOPMENT_TEAM.
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v xcodegen >/dev/null && [[ project.yml -nt Agido.xcodeproj/project.pbxproj ]]; then
  xcodegen generate --quiet
fi

xcodebuild -project Agido.xcodeproj -scheme Agido -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

rm -rf build/Agido.app
ditto build/DerivedData/Build/Products/Release/Agido.app build/Agido.app
echo "Built build/Agido.app"

if [[ "${1:-}" == "--install" ]]; then
  DEST="$HOME/Applications/Agido.app"
  mkdir -p "$HOME/Applications"
  pkill -x Agido 2>/dev/null && sleep 1 || true
  rm -rf "$DEST"
  ditto build/Agido.app "$DEST"
  open "$DEST"
  echo "Installed and launched $DEST"
fi
