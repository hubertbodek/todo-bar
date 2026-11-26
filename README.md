<img src="assets/icon.svg" width="64" height="64" alt="">

# Todo Bar

A macOS menu bar todo list for technical work, with an MCP server so your agent can fill it in.

- **Native.** SwiftUI `MenuBarExtra`, no Dock icon. The count of "Now" todos sits in the menu bar.
- **Markdown.** Titles take inline markdown (`**bold**`, `` `code` ``, `[text](url)`). Notes take block markdown: headings, lists, `- [ ]` task lists, quotes and code blocks.
- **One-click links.** Every link on a todo, whether in `links` or written in the title or notes, shows up as a chip with a service icon and a short label: `polymarket-ads#1283`, `POL-471`, `Slack thread`, `Fireflies 16:12`, `T3 thread`, Notion, Figma, Vercel, Google Docs.
- **Agent first.** `todo-bar-mcp` is a stdio MCP server that ships inside the app bundle. The agent writes to the same file the app shows, and the app picks up changes live.

## Install

```sh
scripts/build-app.sh --install   # builds build/TodoBar.app, copies it to ~/Applications and launches it
```

Requires macOS 14 or later and Xcode 16 (Swift 6 toolchain). No third-party dependencies.

## Connect an agent

The app's `⋯` menu has "Copy Claude Code command" and "Copy MCP JSON config" entries. To connect by hand:

```sh
claude mcp add --scope user todo-bar -- ~/Applications/TodoBar.app/Contents/MacOS/todo-bar-mcp
codex mcp add todo-bar -- ~/Applications/TodoBar.app/Contents/MacOS/todo-bar-mcp
```

For any other MCP client, use `{"command": "~/Applications/TodoBar.app/Contents/MacOS/todo-bar-mcp"}` (expand `~`).

### Tools

| Tool | What it does |
| --- | --- |
| `list_todos` | `status` (`open`/`done`/`all`), `bucket` (`now`/`later`), `query` (text search) |
| `add_todos` | Add several todos in one call: `title`, `notes`, `bucket`, `links[{url,title}]`, `tags`, `source` |
| `update_todo` | Patch fields by `id` (a unique prefix is enough). `links` replaces the list, `add_links` appends to it |
| `complete_todo` | Mark done, or pass `done: false` to reopen |
| `delete_todo` | Delete permanently |

Example prompt: *"Pull today's daily transcript from Fireflies and add my action items to todo-bar, with timestamp links."*

## Using the app

- Type in the field and press ⏎. Start with `later:` to file the todo under Later.
- Click the circle to complete a todo. Click a chip to open its link. Click › to show notes.
- Hover a row and click the pencil to edit. Links in the editor go one per line, as a bare URL or `[title](url)`.
- Drag rows to reorder them or to move them between Now and Later.
- Right-click a row to move it, open all its links, copy it as markdown, copy its id or delete it.
- The `⋯` menu also has: copy open todos as markdown, show the data file, and launch at login.

## Data

Todos live in `~/Library/Application Support/TodoBar/todos.json`. The file is plain JSON, safe to edit by hand, and fields you leave out fall back to defaults. Every write takes a `flock` and replaces the file atomically, so the app and several agents can write at the same time. Set `TODOBAR_STORE=/path/to/todos.json` to use a different file, for both the app and the MCP server.

## Development

```sh
swift build
swift test                 # store, link classification, markdown parsing, MCP protocol
swift run TodoBar          # run without bundling (launch at login is unavailable)
```

| Target | Role |
| --- | --- |
| `TodoCore` | Model, file store, link classifier, markdown block parser |
| `TodoMCP` | JSON-RPC/MCP handling (`MCPServer.handle` is a pure request → response function) |
| `TodoBar` | SwiftUI menu bar app |
| `todo-bar-mcp` | stdio entry point |
