# Brand: Agido

Decision record for the product name, visual identity and search strategy. Decided on 2026-11-27. The research behind it ran the same day; results from searches and registers reflect that date.

<img src="../assets/icon.png" width="96" height="96" alt="Agido icon">

## Decision

- **Name:** Agido, from **ag**ent + to-**do**. Pronounced "a-GEE-doh".
- **Tagline:** The to-do list your coding agent fills in.
- **App Store name:** Agido: Agent To-Do List. `CFBundleDisplayName` is plain "Agido".
- **Identifiers:** bundle id `io.github.hubertbodek.Agido`, MCP server name `agido`, store override `AGIDO_STORE`.
- **Look:** ink and highlighter yellow. The mark is a check mark followed by a terminal block cursor.

## Why the app had to be renamed

"Todo Bar" was taken. [TodoBar](https://todobar.app) is a paid menu bar to-do app already on the Mac App Store: same category, almost the same name. App Store Connect would likely refuse the name, and we would always rank second for it.

## Candidates

| Name | Idea | Findings | Verdict |
| --- | --- | --- | --- |
| **Agido** | agent + to-do | No Google autocomplete at all, so a brand search finds us. No Mac App Store app. No US or EU trademark (below). `agido.app` has no DNS records. `agido.com` belongs to agido GmbH, a German software agency (Dortmund). There is also a Yu-Gi-Oh! card called Agido. | **Chosen** |
| Ado | **A**gentic to-**do** | Developers say "ADO" for Azure DevOps. Google suggests `ado mcp server` and `ado mcp claude code` for Microsoft's Azure DevOps MCP server, our exact niche. Results are also dominated by the Japanese singer Ado. `ado.app`, `ado.dev`, `getado.com` are taken. | Rejected: unsearchable, confusing |
| Hando | hand-off + to-do | Best fit for the positioning, but `hando.app` and `hando.dev` are taken, and Handoff is an Apple feature on macOS. | Reserve |
| Agendo | agenda + do | Agendo sp. z o.o., a Polish software company, shows up in autocomplete. | Rejected |
| Agendum | Latin "a thing to be done" | `agendum.app` is a meeting agenda app; also on the App Store. | Rejected |
| Kando | "can do" | Existing Mac app launcher. | Rejected |
| Baton | the agent passes the baton | `baton.app`, `baton.dev`, `getbaton.app` taken; music apps of that name. | Rejected |
| Punchlist | items left before done | Results dominated by construction apps. | Rejected |
| Inloop | human in the loop | `inloop.app`, `inloop.dev` taken. | Rejected |

Domain status comes from DNS lookups (no NS or SOA record means probably unregistered). Confirm with a registrar before buying.

## Trademark check (2026-11-27)

| Register | Query | Result |
| --- | --- | --- |
| USPTO trademark search | `agido` | No marks, live or dead. Sanity check: `todoist` returned Doist's registrations, so the search worked. |
| EUIPO eSearch plus | `agido` | No AGIDO mark. Similar marks, none in class 9 or 42: MAGIDO (class 7, registered), MAGIDOG (31, expired), UNAGIDO (43, registered), FORAGIDO (33, registered), TAGIDOG (6, 18, 35, 40, application published). |
| Trademarkia (US) | `agido` | 0 results. |
| DPMA (Germany) | — | Not checked: the register blocks automated browsers. |
| WIPO Global Brand Database, TMview | — | Not checked: captcha and dropped connections. |

Nothing blocks the name in the US or at EU level. Before filing or launching, check DPMA by hand because of agido GmbH, which trades under that name in Germany for custom software. A word mark for Agido would go in class 9 (downloadable software) and possibly 42.

## Positioning

The human side of agentic work. A coding agent does the work in the terminal, but some steps need a person: review a pull request, answer a thread, make a call, follow up after a meeting. Agido is where the agent leaves those. Todoist and Things are for people who type in their own tasks; here the agent writes most of them.

What sets it apart from the other MCP to-do tools:

- Full read and write over MCP (list, add, update, complete, delete). Most others are read-only or add-only.
- Native SwiftUI, sandboxed, no network calls out. Others run on Supabase or a cloud account.
- Link chips for GitHub, Linear, Slack, Fireflies and others, plus reminders.

## Visual identity

### Colors

| Token | Hex | Use |
| --- | --- | --- |
| Ink | `#16171B` | Icon body, text, wordmark |
| Highlighter | `#FFD60A` | The mark, highlights. Never as body text on white |
| Paper | `#F7F7F4` | Light backgrounds on the website |
| Link | `#2F5BFF` | Links and chips on the website |
| Done | `#13865A` | Completed state only |

Yellow says "something to do" (sticky notes, highlighters) and stays legible at 16 px in the Dock. It also stays clear of Claude's orange, OpenAI's black and green, and the purple gradients common to AI products. The app's own UI keeps system colors; the brand colors are for the icon, the website and store art.

### Mark

[`assets/mark.svg`](../assets/mark.svg) is the reference drawing on a 96-unit grid: a check mark (`24,50 → 38,64 → 62,34`, 9-unit round stroke) followed by a block cursor (`67,46`, 10×19). It reads as "the agent wrote this; you tick it off".

- **App icon:** yellow mark on an ink rounded square with a faint top sheen. Generated by `swift scripts/make-icon.swift`, which also writes `assets/icon.png` and `assets/icon-1024.png`.
- **Menu bar glyph:** the mark alone in black on clear, 18 pt PDF, rendered as a template image so macOS tints it for light, dark and highlighted menu bars. The stroke is lighter than the icon's so it matches SF Symbols weight. The reminder state keeps the `bell.badge` symbol.

### Type

- **App:** SF Pro and SF Mono. A native app does not ship its own UI fonts.
- **Website and store art:** Instrument Sans (wordmark in 700, tight tracking) with JetBrains Mono for commands and chips. Both are under the SIL Open Font License.

### Writing the name

"Agido" in text, with a capital A. The wordmark is lowercase "agido". Never "AGIDO" or "AgiDo".

## Search: SEO and App Store

Volumes were not available. The phrases below come from Google autocomplete, which means people do search for them; check volumes in Keyword Planner or Ahrefs, and App Store volumes in Astro or AppFigures, before committing.

| Phrase | Cluster | Where it goes | Priority |
| --- | --- | --- | --- |
| todo mcp server, todo list mcp server | MCP | `/mcp` page, repo description, MCP directories | High |
| todo app with mcp server, best todo app with mcp | MCP | Landing page headings, Product Hunt | High |
| agentic todo app, agentic todo list | Agent | Page title, tagline | High |
| claude code todo list, todo list for claude code | Tool | `/claude-code` setup guide | High |
| codex todo list, codex todos | Tool | `/codex` setup guide | Medium |
| menu bar todo list mac, mac menu bar todo | Category | App Store name, meta description | Medium |
| ai agent todo list | Agent | Blog post | Medium |
| todoist mcp, microsoft todo mcp server | Alternative | `/vs/todoist-mcp` comparison | Medium |
| todo app for developers | Category | Landing page (crowded) | Low |

Some `claude code todo` searches are about Claude Code's built-in TodoWrite tool. The guide should answer that directly: Agido is a list that outlives the session and is visible outside the terminal.

### App Store metadata (draft)

- **Name** (30 max): `Agido: Agent To-Do List` (23)
- **Subtitle** (30 max): `Menu bar todos for AI agents` (28)
- **Keywords** (100 max): `mcp,developer,checklist,markdown,reminder,tasks,coding,assistant,local,private,productivity` (91)

Guideline 2.3.7 keeps third-party trademarks such as Claude, Codex or Todoist out of the name, subtitle and keywords. The description may say "works with Claude Code and Codex". Words already in the name and subtitle are indexed from there, so they are not repeated in keywords.

### Website (agido.app, planned)

- `/`: H1 "The to-do list your coding agent fills in", a short clip of an agent adding a todo, App Store button
- `/mcp`: the MCP tools reference
- `/claude-code`, `/codex`: setup guides with a copyable command
- `/vs/todoist-mcp`: local versus cloud comparison
- `/llms.txt` and a one-sentence definition at the top of the page, so AI assistants quote it when asked for a to-do app with MCP

### Distribution

- MCP directories: the official MCP Registry, Glama, Smithery, PulseMCP, mcp.so, and a pull request to awesome-mcp-servers
- GitHub topics: `mcp-server`, `macos`, `menu-bar`, `todo`, `swiftui`, `claude-code`, `codex`
- Launch: Show HN, Product Hunt, r/macapps, r/ClaudeAI

## Competitors

| Product | What it does | Agido's edge |
| --- | --- | --- |
| [TodoBar](https://todobar.app) | Paid menu bar to-do list, iCloud sync, natural-language dates. No MCP | Agents |
| [rollcall](https://github.com/brideo/rollcall) | Menu bar for Claude Code sessions plus a daily list by client; read-only MCP | Agents can add, edit and complete |
| [task-bar-to-do](https://github.com/XxMorganxX/task-bar-to-do) | Menu bar plus browser overlay on Supabase; stdio MCP with list and add | Local, no backend, full read and write |
| [Context Todo](https://apps.apple.com/us/app/-/id6747934261) | iPad task list with MCP | On the Mac, where the agent runs |
| Todoist with community MCP servers | Mature app, community-built MCP | Private, no account, native, link chips |

## Follow-ups

- [ ] Buy `agido.app`.
- [ ] Check DPMA and WIPO by hand; decide whether to file a word mark.
- [ ] Rename the GitHub repository to `agido` (GitHub redirects the old URL).
- [ ] Build the website.
- [ ] Run `scripts/migrate-from-todo-bar.sh` on existing installs, then rename the MCP server in Claude Code and Codex.
