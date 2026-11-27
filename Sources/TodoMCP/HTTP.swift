import Foundation

public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    /// Header names are lowercased.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        self.body = body
    }

    public enum ParseResult: Equatable {
        case incomplete
        case invalid(String)
        case complete(HTTPRequest)
    }

    public static let maxBodySize = 1 << 20

    /// Parses one HTTP/1.1 request from the bytes received so far.
    public static func parse(_ data: Data) -> ParseResult {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > 64 * 1024 ? .invalid("Headers too large") : .incomplete
        }
        guard let head = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .utf8) else {
            return .invalid("Headers are not UTF-8")
        }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1.") else { return .invalid("Bad request line") }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid("Bad header line") }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .invalid("Chunked bodies are not supported") }

        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard (0...maxBodySize).contains(length) else { return .invalid("Bad Content-Length") }
        let bodyStart = headerEnd.upperBound
        guard data.count - (bodyStart - data.startIndex) >= length else { return .incomplete }

        return .complete(HTTPRequest(
            method: String(requestLine[0]).uppercased(),
            path: String(requestLine[1]),
            headers: headers,
            body: Data(data[bodyStart..<(bodyStart + length)])
        ))
    }
}

public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    static func text(_ status: Int, _ message: String, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: status, headers: headers.merging(["Content-Type": "text/plain; charset=utf-8"]) { a, _ in a }, body: Data(message.utf8))
    }

    public func serialized() -> Data {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        var headers = headers
        headers["Content-Length"] = String(body.count)
        headers["Connection"] = "close"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            head += "\(name): \(value)\r\n"
        }
        head += "\r\n"
        return Data(head.utf8) + body
    }

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 413: "Payload Too Large"
        default: "Error"
        }
    }
}

/// MCP "Streamable HTTP" transport, JSON-response flavour (no SSE streams).
///
/// Only answers loopback clients that present the bearer token. `Host` and `Origin` are
/// checked so a web page in the browser can't reach it through DNS rebinding or CSRF.
public struct MCPHTTPHandler: Sendable {
    public let server: MCPServer
    public let token: String
    public let port: UInt16
    public static let path = "/mcp"

    public init(server: MCPServer, token: String, port: UInt16) {
        self.server = server
        self.token = token
        self.port = port
    }

    public func handle(_ request: HTTPRequest) -> HTTPResponse {
        guard isLoopback(host: request.headers["host"]) else {
            return .text(403, "Forbidden host")
        }
        if let origin = request.headers["origin"], !isLoopbackOrigin(origin) {
            return .text(403, "Forbidden origin")
        }
        guard request.path.split(separator: "?").first.map(String.init) == Self.path else {
            return .text(404, "Not found. The MCP endpoint is \(Self.path)")
        }
        guard authorized(request.headers["authorization"]) else {
            return .text(401, "Missing or wrong bearer token", headers: ["WWW-Authenticate": "Bearer"])
        }
        guard request.method == "POST" else {
            // No server-initiated SSE stream and no sessions to DELETE.
            return .text(405, "Use POST", headers: ["Allow": "POST"])
        }

        let message: JSONValue
        do {
            message = try JSONValue.parse(request.body)
        } catch {
            return json(400, MCPServer.error(id: .null, code: -32700, message: "Parse error"))
        }
        guard let response = server.handle(message) else {
            return HTTPResponse(status: 202) // notification or client response
        }
        return json(200, response)
    }

    private func json(_ status: Int, _ value: JSONValue) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: Data(value.serialized().utf8))
    }

    private func authorized(_ header: String?) -> Bool {
        guard let header, header.lowercased().hasPrefix("bearer ") else { return false }
        let presented = Array(header.dropFirst(7).trimmingCharacters(in: .whitespaces).utf8)
        let expected = Array(token.utf8)
        guard !expected.isEmpty, presented.count == expected.count else { return false }
        // Constant-time comparison.
        return zip(presented, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "[::1]"]

    private func isLoopback(host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        if Self.loopbackHosts.contains(host) { return true }
        return Self.loopbackHosts.contains { host == "\($0):\(port)" }
    }

    private func isLoopbackOrigin(_ origin: String) -> Bool {
        guard let url = URL(string: origin), let scheme = url.scheme, ["http", "https"].contains(scheme),
              let host = url.host else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(host.lowercased())
    }
}
