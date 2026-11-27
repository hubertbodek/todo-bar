#!/usr/bin/env bash
# One-time move from a Todo Bar build (bundle id io.github.hubertbodek.TodoBar) to Agido.
# The new bundle id gets a new sandbox container, so the todos, the MCP token and the
# settings have to be copied over. The old container is left in place as a backup.
#   scripts/build-app.sh --install && scripts/migrate-from-todo-bar.sh
set -euo pipefail

OLD_ID=io.github.hubertbodek.TodoBar
NEW_ID=io.github.hubertbodek.Agido
APP="${AGIDO_APP:-$HOME/Applications/Agido.app}"
OLD_DATA="$HOME/Library/Containers/$OLD_ID/Data"
NEW_DATA="$HOME/Library/Containers/$NEW_ID/Data"
OLD_TODOS="$OLD_DATA/Library/Application Support/TodoBar/todos.json"
NEW_TODOS="$NEW_DATA/Library/Application Support/Agido/todos.json"
OLD_PREFS="$OLD_DATA/Library/Preferences/$OLD_ID"
NEW_PREFS="$NEW_DATA/Library/Preferences/$NEW_ID"

[[ -d "$APP" ]] || { echo "Agido.app not found at $APP. Run scripts/build-app.sh --install first." >&2; exit 1; }
[[ -f "$OLD_TODOS" ]] || { echo "No Todo Bar data at $OLD_TODOS. Nothing to migrate." >&2; exit 1; }

quit() { pkill -x "$1" 2>/dev/null && sleep 1 || true; }
quit TodoBar
quit Agido

# macOS creates the container on first launch, so launch Agido once if it never ran.
if [[ ! -d "$NEW_DATA" ]]; then
  open "$APP"
  for _ in $(seq 1 20); do [[ -d "$NEW_DATA/Library/Preferences" ]] && break; sleep 0.5; done
  sleep 1
  quit Agido
fi

mkdir -p "$(dirname "$NEW_TODOS")"
if [[ -f "$NEW_TODOS" ]]; then
  cp "$NEW_TODOS" "$NEW_TODOS.before-migration"
fi
cp "$OLD_TODOS" "$NEW_TODOS"
echo "Copied $(grep -o '"id"' "$NEW_TODOS" | wc -l | tr -d ' ') todos."

# Go through cfprefsd (not cp) so a cached copy of the old settings can't overwrite these.
if [[ -f "$OLD_PREFS.plist" ]]; then
  defaults export "$OLD_PREFS" - | defaults import "$NEW_PREFS" -
  echo "Copied settings and the MCP token."
fi

open "$APP"
TOKEN=$(defaults read "$NEW_PREFS" mcpToken 2>/dev/null || true)
PORT=$(defaults read "$NEW_PREFS" mcpPort 2>/dev/null || echo 39217)

cat <<EOF

Agido is running with your todos. The MCP token is unchanged; only the server name changes.

Claude Code:
  claude mcp remove --scope user todo-bar
  claude mcp add --transport http --scope user agido http://127.0.0.1:$PORT/mcp --header "Authorization: Bearer ${TOKEN:-<token>}"

Codex (~/.codex/config.toml): rename [mcp_servers.todo-bar] to [mcp_servers.agido].

Then:
  - turn "Launch at login" on again in Agido's ⋯ menu (it is registered per app),
  - delete ~/Applications/TodoBar.app,
  - delete $HOME/Library/Containers/$OLD_ID once you're happy.
EOF
