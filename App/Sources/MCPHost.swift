import Foundation
import Observation
import Security
import TodoCore
import TodoMCP

/// Runs the MCP server inside the app on http://127.0.0.1:<port>/mcp.
///
/// It lives in the app (not a separate CLI) because Mac App Store apps are sandboxed:
/// only the app can reach its container, and a bundled helper can't be launched by
/// an outside process. Port and token persist in UserDefaults.
@MainActor
@Observable
final class MCPHost {
    enum Status: Equatable {
        case starting
        case running
        case failed(String)
    }

    static let defaultPort: UInt16 = 39217
    private static let portKey = "mcpPort"
    private static let tokenKey = "mcpToken"

    private(set) var status: Status = .starting
    private(set) var token: String
    let port: UInt16

    @ObservationIgnored private let store: TodoStore
    @ObservationIgnored private var server: LocalHTTPServer?

    init(store: TodoStore, defaults: UserDefaults = .standard, startServer: Bool = true) {
        self.store = store
        let savedPort = defaults.integer(forKey: Self.portKey)
        port = (1...65535).contains(savedPort) ? UInt16(savedPort) : Self.defaultPort
        if let saved = defaults.string(forKey: Self.tokenKey), saved.count >= 32 {
            token = saved
        } else {
            token = Self.makeToken()
            defaults.set(token, forKey: Self.tokenKey)
        }
        if startServer { start() }
    }

    func start() {
        server?.stop()
        let handler = MCPHTTPHandler(server: MCPServer(store: store), token: token, port: port)
        do {
            let server = try LocalHTTPServer(port: port) { handler.handle($0) }
            self.server = server
            server.start { [weak self] state in
                Task { @MainActor in self?.apply(state) }
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Invalidates every agent config that uses the old token.
    func regenerateToken() {
        token = Self.makeToken()
        UserDefaults.standard.set(token, forKey: Self.tokenKey)
        start()
    }

    private func apply(_ state: LocalHTTPServer.State) {
        switch state {
        case .starting: status = .starting
        case .ready: status = .running
        case .failed(let message): status = .failed(message)
        }
    }

    // MARK: - Agent config snippets

    var url: String { "http://127.0.0.1:\(port)/mcp" }

    var statusLine: String {
        switch status {
        case .starting: "MCP server starting…"
        case .running: "MCP server on 127.0.0.1:\(port)"
        case .failed(let message): "MCP server stopped: \(message)"
        }
    }

    var claudeCommand: String {
        "claude mcp add --transport http --scope user agido \(url) --header \"Authorization: Bearer \(token)\""
    }

    var codexConfig: String {
        """
        [mcp_servers.agido]
        url = "\(url)"
        http_headers = { Authorization = "Bearer \(token)" }
        """
    }

    var jsonConfig: String {
        """
        {
          "mcpServers": {
            "agido": {
              "type": "http",
              "url": "\(url)",
              "headers": { "Authorization": "Bearer \(token)" }
            }
          }
        }
        """
    }

    private static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<24).map { _ in UInt8.random(in: 0...255) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
