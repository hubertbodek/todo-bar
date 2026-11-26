# Todo Bar

A SwiftUI menu bar todo app, plus a stdio MCP server (`todo-bar-mcp`). Both read and write one JSON file through `TodoStore`. README.md has the user-facing docs.

- Build, test and run: `swift build`, `swift test`, `scripts/build-app.sh --install` (rebuilds and relaunches `~/Applications/TodoBar.app`).
- The installed bundle at `~/Applications/TodoBar.app/Contents/MacOS/todo-bar-mcp` is the MCP server that Claude Code and Codex are registered against. After changing MCP code, reinstall so agents get the new version.
- Every mutation goes through `TodoStore.mutate`, which holds the lock and writes atomically. Never write `todos.json` any other way: the app and agents write to it concurrently.
- Keep `Todo` decoding lenient: new fields use `decodeIfPresent` with a default. The file is hand-edited and older versions write it.
- No third-party dependencies. MCP is hand-rolled in `Sources/TodoMCP`. When you add a tool, add it to `MCPServer.tools`, to `callTool` and to `Tests/TodoMCPTests`.
- To test against a scratch file without touching the user's real todos, set `TODOBAR_STORE=/tmp/x.json`.
