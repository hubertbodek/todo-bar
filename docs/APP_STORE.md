# Releasing to the Mac App Store

The code side is ready: the app is sandboxed, has a privacy manifest and an icon, and declares no non-exempt encryption. The steps below need the maintainer's Apple account.

## 0. Before making the repository public

- [ ] The git history before this checklist was added contains work-specific names, in test fixtures and in the README. Squash the history (`git checkout --orphan public && git commit`) or start a fresh public repository from the current tree.
- [ ] Make the repository public so the privacy policy and support URLs below resolve. GitHub Pages also works.

## 1. Apple Developer Program

- [ ] Enroll at https://developer.apple.com/programs/ ($99/year; an individual account is fine).
- [ ] Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set `DEVELOPMENT_TEAM` to your Team ID.
- [ ] Open `Agido.xcodeproj` and build once. Automatic signing registers the bundle id `io.github.hubertbodek.Agido`.

## 2. App Store Connect record

- [ ] Go to https://appstoreconnect.apple.com, then Apps → **+** → New App, and pick macOS.
- [ ] Name: "Agido: Agent To-Do List" (the App Store name may be longer than `CFBundleDisplayName`, which stays "Agido"). See [BRAND.md](BRAND.md) for why.
- [ ] Bundle ID `io.github.hubertbodek.Agido`. SKU `agido-mac`.
- [ ] Category: Productivity, secondary Developer Tools.
- [ ] **App Privacy**: "Data Not Collected".
- [ ] Privacy Policy URL: `https://github.com/hubertbodek/todo-bar/blob/main/PRIVACY.md`.
- [ ] Support URL: `https://github.com/hubertbodek/todo-bar/issues`.
- [ ] Age rating 4+. Choose a price (free, or paid with the source free on GitHub).

## 3. Build and upload

Bump `MARKETING_VERSION` (user-facing) and `CURRENT_PROJECT_VERSION` (must go up with every upload) in `Config/Base.xcconfig`. Then either:

- In Xcode, choose Product → Archive, then Distribute App → App Store Connect → Upload. Or:
- From the command line:
  ```sh
  xcodebuild -project Agido.xcodeproj -scheme Agido -configuration Release \
    -archivePath build/Agido.xcarchive archive
  xcodebuild -exportArchive -archivePath build/Agido.xcarchive \
    -exportOptionsPlist docs/ExportOptions.plist -exportPath build/export
  ```
  To have the export upload to App Store Connect, set `destination` to `upload` in `docs/ExportOptions.plist`.

## 4. Screenshots

At least one screenshot at 2880×1800 (also accepted: 1280×800, 1440×900, 2560×1600). Use demo data rather than real work todos. To run the app against a throwaway store, quit it and launch it with an override:

```sh
open -n --env AGIDO_STORE="$HOME/Library/Containers/io.github.hubertbodek.Agido/Data/tmp/demo/todos.json" ~/Applications/Agido.app
```

## 5. Listing copy (draft)

**Subtitle:** Menu bar todos for AI agents

**Description:**
> Agido keeps your work todos one click away in the menu bar, and lets AI coding agents such as Claude Code and Codex add them for you.
>
> • Markdown titles and notes, with task lists, code and links
> • One-click link chips for GitHub, Linear, Slack, Notion, Figma, meeting recordings and more
> • Now and Later lists, drag to reorder
> • Built-in MCP server: agents can list, add, update and complete todos over a token-protected local connection
> • No account, no cloud, no tracking. Your todos stay on your Mac
> • Open source (MIT)

**Keywords:** mcp,developer,checklist,markdown,reminder,tasks,coding,assistant,local,private,productivity

Words already in the name and subtitle (agent, to-do, menu bar) are indexed from there, so they stay out of the keyword field. Third-party names such as Claude or Codex stay out of the name, subtitle and keywords (guideline 2.3.7); the description may mention them.

## 6. Notes for App Review (draft)

> Agido is a menu bar app with no Dock icon. Click the check mark icon in the menu bar to open it.
>
> Core features need no setup: type a todo and press Return, click the circle to complete it, click a link chip to open it.
>
> The optional MCP feature lets local AI agent tools on the same Mac manage todos. The app listens only on 127.0.0.1:39217, uses the com.apple.security.network.server entitlement, and requires a random bearer token. To test it without an agent, open ⋯ → "Copy Claude Code command" to get the token, then run in Terminal:
>
>     curl -s -X POST http://127.0.0.1:39217/mcp -H "Authorization: Bearer <token>" -H "Content-Type: application/json" -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"add_todos","arguments":{"todos":[{"title":"Hello from review"}]}}}'
>
> The todo appears in the menu bar panel straight away. No data leaves the device.

## 7. After approval

- [ ] Tag the release: `git tag v0.2.0 && git push --tags`, and create a GitHub release.
