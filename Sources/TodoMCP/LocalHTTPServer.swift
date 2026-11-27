import Foundation
import Network

/// A tiny HTTP/1.1 server bound to 127.0.0.1 (one request per connection).
public final class LocalHTTPServer: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case starting
        case ready(port: UInt16)
        case failed(String)
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "todobar.http")
    private let handler: @Sendable (HTTPRequest) -> HTTPResponse

    /// `port` 0 picks a free port (used by tests); the real one arrives in `.ready`.
    public init(port: UInt16, handler: @escaping @Sendable (HTTPRequest) -> HTTPResponse) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        listener = try NWListener(using: parameters)
        self.handler = handler
    }

    public func start(onState: @escaping @Sendable (State) -> Void) {
        listener.stateUpdateHandler = { [listener] state in
            switch state {
            case .ready: onState(.ready(port: listener.port?.rawValue ?? 0))
            case .failed(let error): onState(.failed(Self.describe(error)))
            case .waiting(let error): onState(.failed(Self.describe(error)))
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.serve(connection)
        }
        onState(.starting)
        listener.start(queue: queue)
    }

    public func stop() {
        listener.cancel()
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
        // Drop clients that never finish a request.
        queue.asyncAfter(deadline: .now() + 30) { [weak connection] in connection?.cancel() }
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .complete(let request):
                self.respond(connection, self.handler(request))
            case .invalid(let reason):
                self.respond(connection, .text(400, reason))
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(connection, buffer: buffer)
                }
            }
        }
    }

    private func respond(_ connection: NWConnection, _ response: HTTPResponse) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func describe(_ error: NWError) -> String {
        if case .posix(let code) = error, code == .EADDRINUSE {
            return "Port already in use"
        }
        return error.localizedDescription
    }
}
