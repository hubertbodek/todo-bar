import Foundation
import TodoCore
import TodoMCP

let args = CommandLine.arguments.dropFirst()

if args.contains("--help") || args.contains("-h") {
    print("""
    todo-bar-mcp \(MCPServer.serverVersion)
    MCP server (stdio) for the Todo Bar menu bar app.

    Store: \(TodoStore.defaultFileURL.path)
    Override with TODOBAR_STORE=/path/to/todos.json

    Claude Code:  claude mcp add --scope user todo-bar -- \(CommandLine.arguments[0])
    Codex:        codex mcp add todo-bar -- \(CommandLine.arguments[0])
    """)
    exit(0)
}
if args.contains("--version") {
    print(MCPServer.serverVersion)
    exit(0)
}

MCPServer(store: TodoStore()).run()
