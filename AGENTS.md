# Agido

A sandboxed SwiftUI menu bar todo app with a built-in MCP server (Streamable HTTP on `127.0.0.1:39217/mcp`, bearer token). README.md has the user docs, CONTRIBUTING.md the codebase rules, docs/APP_STORE.md the release steps.

- Test the libraries with `swift test`. `scripts/build-app.sh --install` builds the app with Xcode and relaunches `~/Applications/Agido.app`.
- `Agido.xcodeproj`, `App/Info.plist` and `App/Agido.entitlements` are generated from `project.yml`. Edit `project.yml` and run `xcodegen generate`.
- Claude Code and Codex reach the installed app over HTTP. Reinstall after changing MCP code. The server runs only while the app is running.
- The app is sandboxed. Real data is in `~/Library/Containers/io.github.hubertbodek.Agido/Data/Library/Application Support/Agido/todos.json`, and the token is in the container's Preferences plist (`mcpToken`).
- Every mutation goes through `TodoStore.mutate`, which holds the lock and writes atomically.
- Keep `Todo` decoding lenient: new fields use `decodeIfPresent` with a default.
- No third-party dependencies. MCP and HTTP are hand-rolled in `Sources/TodoMCP`. A new tool goes into `MCPServer.tools`, `callTool` and `Tests/TodoMCPTests`.
- The repo is meant to go open source. Use demo data (`acme/widgets`, `ENG-123`) in tests, docs and screenshots, never real work names.
- Screenshots (PR evidence, checking a UI change): `scripts/snapshot.sh` renders the real views offscreen from demo data, light and dark, while the user keeps working; `--list` shows the scenes. A state it lacks (hover, open editor, drag in progress) becomes a new `Scene` in `App/Sources/Snapshot.swift`. The mouse, keyboard and menu bar belong to the user: shots that need the live app (system context menus, a real drag, the menu bar popover) wait for their go-ahead.
- The product was renamed from Todo Bar to Agido (docs/BRAND.md). Brand colors, the icon mark and naming rules live there; `scripts/make-icon.swift` draws the app icon and the menu bar glyph.
