// swift-tools-version:5.10
import PackageDescription

// The app itself is built by TodoBar.xcodeproj (generated from project.yml), which links
// these libraries. Everything testable lives here so `swift test` covers it.
let package = Package(
    name: "TodoKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
        .library(name: "TodoMCP", targets: ["TodoMCP"]),
    ],
    targets: [
        // Model, file store, link classification, markdown block parsing. No UI.
        .target(name: "TodoCore"),
        // MCP request handling plus its local Streamable HTTP transport.
        .target(name: "TodoMCP", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoMCPTests", dependencies: ["TodoMCP", "TodoCore"]),
    ]
)
