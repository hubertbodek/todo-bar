<img src="assets/icon.png" width="96" height="96" alt="Agido icon">

# Agido

A macOS menu bar todo list for technical work, with a built-in MCP server so your coding agent can fill it in.

- **Native.** SwiftUI `MenuBarExtra`, no Dock icon. The number of "Now" todos sits in the menu bar.
- **Markdown.** Titles take inline markdown (`**bold**`, `` `code` ``, `[text](url)`). Notes take block markdown: headings, lists, `- [ ]` task lists, quotes and code blocks.
- **One-click links.** Every link on a todo becomes a chip with a service icon and a short label: `widgets#1283`, `ENG-471`, `Slack thread`, `Fireflies 16:12`, `T3 thread`, Notion, Figma, Vercel, Google Docs.
- **Agent first.** Claude Code, Codex or any MCP client can list, add, update and complete todos. The panel updates live.
- **Private.** No accounts, no network calls out. Your todos are a JSON file on your Mac.

## Install

**Build from source.** Needs macOS 14+ and Xcode 16+.

```sh
git clone https://github.com/hubertbodek/todo-bar && cd todo-bar
scripts/build-app.sh --install   # builds, copies to ~/Applications and launches
```

A Mac App Store release is being prepared; see [docs/APP_STORE.md](docs/APP_STORE.md).

**Upgrading from Todo Bar.** Agido used to be called Todo Bar. The new bundle id comes with a new sandbox container, so run `scripts/migrate-from-todo-bar.sh` once after installing. It copies your todos, settings and MCP token, and prints the commands to rename the `todo-bar` MCP server to `agido` in Claude Code and Codex.

## Connect an agent

The app runs an MCP server at `http://127.0.0.1:39217/mcp`. Every request needs a bearer token, which the app generates on first launch. The app's `⋯` menu copies a ready-made setup with your token filled in:

- **Copy Claude Code command**
  ```sh
  claude mcp add --transport http --scope user agido http://127.0.0.1:39217/mcp --header "Authorization: Bearer <token>"
  ```
- **Copy Codex config** (paste into `~/.codex/config.toml`)
  ```toml
  [mcp_servers.agido]
  url = "http://127.0.0.1:39217/mcp"
  http_headers = { Authorization = "Bearer <token>" }
  ```
- **Copy MCP JSON config**, for other clients with HTTP support. A client that only speaks stdio can go through a bridge such as [`mcp-remote`](https://www.npmjs.com/package/mcp-remote).

Agents can reach the server only while the app is running, so turn on "Launch at login" in the same menu. "New token…" revokes access for every agent that uses the old token. To use another port, run `defaults write io.github.hubertbodek.Agido mcpPort -int 4567` and restart the app.

### Tools

| Tool | What it does |
| --- | --- |
| `list_todos` | `status` (`open`/`done`/`all`), `bucket` (`now`/`later`), `focused` (only what's in Focus), `query` (text search) |
| `add_todos` | Add several todos in one call: `title`, `notes`, `bucket`, `links[{url,title}]`, `tags`, `source`, `remind_at` |
| `update_todo` | Change fields by `id` (a unique prefix is enough). `links` replaces the list, `add_links` appends to it, `remind_at: ""` removes the reminder, `focus` puts the todo in Focus or takes it out |
| `complete_todo` | Mark done, or pass `done: false` to reopen |
| `delete_todo` | Delete permanently |

Example prompt: *"Turn the action items from today's standup notes into Agido todos, with links."*

`remind_at` is an ISO 8601 date-time, such as `2026-11-28T09:00:00+01:00`. Without an offset it is local time. Agents are told to set it only when you ask for a reminder: *"Remind me on Friday to check acme/widgets#42."*

## Using the app

- Type in the field and press ⏎. Start with `later:` to file the todo under Later.
- Click the circle to complete a todo, a chip to open its link, › to show notes.
- Hover a row and click the pencil to edit. Links go one per line in the editor, as a bare URL or `[title](url)`.
- Drag rows to reorder them or to move them between Now and Later. Right-click a row for more actions.

### Focus

Focus is the part of Now you're working on right now. Agents fill Now and Later; Focus is yours.

- Right-click a todo and choose **Focus**, or drag it to the top of the list. While you drag, an empty Focus shows a drop zone.
- Focus sits above Now. It still counts as Now, so there are still only two places a todo can be.
- Moving a todo to Later, setting a reminder or completing it takes it out of Focus. A reminder that goes off brings its todo back under Focus, not into it.
- Agents can see what's in Focus (`list_todos` with `focused: true`), and change it only when you ask.

### Reminders

A reminder means "not now, bring this back at that time":

- Hover a row and click the alarm clock, or right-click and choose **Remind me**. The quick choices depend on the time of day. Under **Custom** you can type `fri 14:00`, `tomorrow 10`, `in 2h` or `16:30`.
- The todo waits at the top of Later with its time on the right. Moving it back to Now removes the reminder.
- When the time comes, the todo moves to the top of Now with a blue dot. The menu bar icon turns into a bell until you open the list, and you get one silent notification with Done, In 1 hour and Tomorrow. Several reminders share one notification, and opening the list clears it.
- The ⋯ menu turns notifications off, and keeps reminders in work hours (Mon–Fri, 9–17). With work hours on, a time you pick after hours moves to the next morning. Times set by agents are kept as given.
- Reminders need the app to be running, like the MCP server.

## Privacy and security

Agido collects nothing; see [PRIVACY.md](PRIVACY.md). The MCP server accepts connections only from `127.0.0.1` and requires the bearer token. It also rejects requests whose `Host` or `Origin` header is not local, so websites open in your browser can't reach it. The app is sandboxed and stores data in `~/Library/Containers/io.github.hubertbodek.Agido/Data/Library/Application Support/Agido/todos.json`. "Show data file in Finder" opens that location.

## Development

```sh
swift test                         # model, store, links, markdown, MCP protocol and HTTP transport
open Agido.xcodeproj             # or: scripts/build-app.sh
scripts/snapshot.sh              # renders the UI to PNGs offscreen (scenes: --list)
```

| Path | Role |
| --- | --- |
| `Sources/TodoCore` | Model, file store, link classifier, markdown block parser |
| `Sources/TodoMCP` | MCP JSON-RPC handling and the loopback HTTP transport |
| `App/` | The SwiftUI menu bar app (built by `Agido.xcodeproj`) |
| `project.yml` | Source of truth for the Xcode project. Edit it, then run `xcodegen generate` |
| `Config/` | Build settings. Put your signing team in `Config/Local.xcconfig` (see the `.example`) |

See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

The code is released under the [MIT License](LICENSE).

The "Agido" name and the app icon are not covered by that license. If you publish your own build, for example on the App Store, use a different name, icon and bundle identifier.
