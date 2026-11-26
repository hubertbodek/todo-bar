// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TodoBar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TodoBar", targets: ["TodoBar"]),
        .executable(name: "todo-bar-mcp", targets: ["todo-bar-mcp"]),
    ],
    targets: [
        // Model, file store, link classification, markdown block parsing. No UI.
        .target(name: "TodoCore"),
        // MCP (JSON-RPC over stdio) request handling on top of TodoCore.
        .target(name: "TodoMCP", dependencies: ["TodoCore"]),
        // The menu bar app.
        .executableTarget(name: "TodoBar", dependencies: ["TodoCore"]),
        // The stdio MCP server agents launch.
        .executableTarget(name: "todo-bar-mcp", dependencies: ["TodoCore", "TodoMCP"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoMCPTests", dependencies: ["TodoMCP", "TodoCore"]),
    ]
)
