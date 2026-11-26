import Foundation
import XCTest
@testable import TodoCore
@testable import TodoMCP

final class HTTPParsingTests: XCTestCase {
    func testParsesCompleteRequest() {
        let raw = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:1\r\nContent-Length: 2\r\nAuthorization: Bearer t\r\n\r\n{}"
        guard case .complete(let request) = HTTPRequest.parse(Data(raw.utf8)) else { return XCTFail("not complete") }
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/mcp")
        XCTAssertEqual(request.headers["authorization"], "Bearer t")
        XCTAssertEqual(request.body, Data("{}".utf8))
    }

    func testWaitsForHeadersAndBody() {
        XCTAssertEqual(HTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\nHost: x".utf8)), .incomplete)
        XCTAssertEqual(HTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 10\r\n\r\n{}".utf8)), .incomplete)
    }

    func testRejectsGarbage() {
        guard case .invalid = HTTPRequest.parse(Data("hello\r\n\r\n".utf8)) else { return XCTFail() }
        guard case .invalid = HTTPRequest.parse(Data("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n".utf8)) else { return XCTFail() }
        guard case .invalid = HTTPRequest.parse(Data("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)) else { return XCTFail() }
    }

    func testSerializesResponse() {
        let text = String(decoding: HTTPResponse(status: 202).serialized(), as: UTF8.self)
        XCTAssertEqual(text, "HTTP/1.1 202 Accepted\r\nConnection: close\r\nContent-Length: 0\r\n\r\n")
    }
}

final class MCPHTTPHandlerTests: XCTestCase {
    var dir: URL!
    var handler: MCPHTTPHandler!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("todobar-http-\(UUID().uuidString)")
        let store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
        handler = MCPHTTPHandler(server: MCPServer(store: store), token: "secret", port: 4000)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    private func post(_ body: String, headers: [String: String] = [:]) -> HTTPResponse {
        handler.handle(HTTPRequest(
            method: "POST",
            path: "/mcp",
            headers: ["Host": "127.0.0.1:4000", "Authorization": "Bearer secret"].merging(headers) { _, new in new },
            body: Data(body.utf8)
        ))
    }

    private let ping = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#

    func testAuthorizedRequestGetsJSONRPCResponse() throws {
        let response = post(ping)
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.headers["Content-Type"], "application/json")
        XCTAssertEqual(try JSONValue.parse(response.body)["id"], .int(1))
    }

    func testNotificationGets202() {
        XCTAssertEqual(post(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#).status, 202)
    }

    func testTokenIsRequired() {
        XCTAssertEqual(post(ping, headers: ["Authorization": "Bearer wrong!"]).status, 401)
        XCTAssertEqual(post(ping, headers: ["Authorization": ""]).status, 401)
        XCTAssertEqual(post(ping, headers: ["Authorization": "Basic secret"]).status, 401)
    }

    func testBlocksBrowsersAndRebinding() {
        XCTAssertEqual(post(ping, headers: ["Origin": "https://evil.example"]).status, 403)
        XCTAssertEqual(post(ping, headers: ["Host": "evil.example:4000"]).status, 403)
        XCTAssertEqual(post(ping, headers: ["Host": "127.0.0.1:4001"]).status, 403)
        XCTAssertEqual(post(ping, headers: ["Origin": "http://localhost:3000", "Host": "localhost:4000"]).status, 200)
    }

    func testOnlyPostOnMcpPath() {
        let get = handler.handle(HTTPRequest(method: "GET", path: "/mcp", headers: ["Host": "127.0.0.1:4000", "Authorization": "Bearer secret"]))
        XCTAssertEqual(get.status, 405)
        let other = handler.handle(HTTPRequest(method: "POST", path: "/other", headers: ["Host": "127.0.0.1:4000", "Authorization": "Bearer secret"]))
        XCTAssertEqual(other.status, 404)
    }

    func testBadJSONIs400() {
        XCTAssertEqual(post("{nope").status, 400)
    }
}

/// End to end over a real loopback socket, the way Claude Code and Codex connect.
final class LocalHTTPServerTests: XCTestCase {
    func testRoundTripOverLoopback() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("todobar-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TodoStore(fileURL: dir.appendingPathComponent("todos.json"))
        let mcp = MCPServer(store: store)

        // Port 0 = any free port. The handler needs the real port for the Host check,
        // so it reads it from a box filled in once the listener is ready.
        let portBox = PortBox()
        let server = try LocalHTTPServer(port: 0) { request in
            MCPHTTPHandler(server: mcp, token: "tok", port: portBox.port).handle(request)
        }
        let ready = expectation(description: "ready")
        server.start { state in
            if case .ready(let port) = state {
                portBox.port = port
                ready.fulfill()
            }
        }
        wait(for: [ready], timeout: 5)
        defer { server.stop() }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(portBox.port)/mcp")!)
        request.httpMethod = "POST"
        request.setValue("Bearer tok", forHTTPHeaderField: "Authorization")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = Data(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"add_todos","arguments":{"todos":[{"title":"Over HTTP"}]}}}"#.utf8)

        let done = expectation(description: "response")
        var status = 0
        var body = Data()
        URLSession.shared.dataTask(with: request) { data, response, _ in
            status = (response as? HTTPURLResponse)?.statusCode ?? -1
            body = data ?? Data()
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 5)

        XCTAssertEqual(status, 200)
        XCTAssertEqual(try JSONValue.parse(body)["result"]?["isError"], .bool(false))
        XCTAssertEqual(try store.list().map(\.title), ["Over HTTP"])
    }
}

private final class PortBox: @unchecked Sendable {
    var port: UInt16 = 0
}
