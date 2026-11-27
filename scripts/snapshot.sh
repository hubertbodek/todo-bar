#!/usr/bin/env bash
# Renders the app's real views to PNGs offscreen: no window on screen, no clicks, no menu bar item.
#   scripts/snapshot.sh                         every scene, light and dark, into build/snapshots
#   scripts/snapshot.sh --list                  list the scenes
#   scripts/snapshot.sh --scene hover --appearance light --out /tmp/shots
#   scripts/snapshot.sh --store my-todos.json   your own data instead of the built-in demo
# Builds build/Agido.app first when sources are newer. The store file is copied, never written.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=build/snapshots
STORE=""
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    --store) STORE="$2"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

APP=build/Agido.app/Contents/MacOS/Agido
if [[ ! -x "$APP" ]] || [[ -n "$(find App Sources project.yml -newer "$APP" -print -quit)" ]]; then
  scripts/build-app.sh >/dev/null
fi

# The app is sandboxed, so it reads and writes only inside its container.
TMP="$HOME/Library/Containers/io.github.hubertbodek.Agido/Data/tmp/agido-snapshot-run"
rm -rf "$TMP" && mkdir -p "$TMP/out"
trap 'rm -rf "$TMP"' EXIT
if [[ -n "$STORE" ]]; then
  cp "$STORE" "$TMP/todos.json"
  ARGS+=(--store "$TMP/todos.json")
fi

if [[ " ${ARGS[*]-} " == *" --list "* ]]; then
  "$APP" --snapshot "${ARGS[@]}"
  exit
fi

"$APP" --snapshot --out "$TMP/out" ${ARGS[@]+"${ARGS[@]}"} >/dev/null
mkdir -p "$OUT"
cp "$TMP"/out/*.png "$OUT"/
ls -1 "$OUT"/*.png
