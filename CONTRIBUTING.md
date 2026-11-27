# Contributing

Thanks for helping. Agido should stay small and fast, with no dependencies, so open an issue before you start on a large change.

## Setup

1. Install Xcode 16 or newer. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) only if you will change `project.yml`.
2. To run a signed build, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set your own `DEVELOPMENT_TEAM`. Without it the app is signed ad hoc, which is enough for local runs.
3. Run `swift test`, then `open Agido.xcodeproj` or `scripts/build-app.sh --install`.

## Rules of the codebase

- Logic that can be tested belongs in `Sources/TodoCore` or `Sources/TodoMCP` and comes with tests. `App/` only holds UI.
- Every change to todos goes through `TodoStore.mutate`, which holds a file lock and writes atomically.
- Decode `Todo` leniently: a new field uses `decodeIfPresent` with a default, because people edit the file by hand.
- A new MCP tool needs an entry in `MCPServer.tools`, a branch in `callTool`, and a test in `Tests/TodoMCPTests`.
- Change `project.yml`, not the generated `.xcodeproj`, `App/Info.plist` or `App/Agido.entitlements`. Run `xcodegen generate` and commit the result.
- Never commit `Config/Local.xcconfig`, certificates or App Store Connect keys.

## Pull requests

Keep each PR to one topic. Describe what changed, and add a screenshot for UI changes (`scripts/snapshot.sh` renders them). CI must pass: `swift test` plus an unsigned Release build.

By contributing, you agree that your contribution is licensed under the MIT License.
