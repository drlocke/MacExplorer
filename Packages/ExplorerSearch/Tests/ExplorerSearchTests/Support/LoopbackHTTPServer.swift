import Foundation
import Network
import Synchronization

/// A minimal HTTP/1.1 server on 127.0.0.1 for connector tests (SRCH-094): answers every GET
/// with the handler's response and records the request targets. Loopback only, so no network
/// traffic leaves the machine.
final class LoopbackHTTPServer: Sendable {
    struct Response: Sendable {
        var status: Int
        var contentType: String
        var body: Data
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "de.macexplorer.tests.http")
    private let targets = Mutex<[String]>([])

    /// The request targets received so far (`/search?q=…`).
    var requestTargets: [String] { targets.withLock { $0 } }

    /// The listening port.
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    /// The base URL (`http://127.0.0.1:<port>`).
    var baseURL: String { "http://127.0.0.1:\(port)" }

    private init(listener: NWListener) {
        self.listener = listener
    }

    deinit {
        listener.cancel()
    }

    /// Starts a server; `nil` when no loopback listener can be created within five seconds.
    static func start(_ handler: @escaping @Sendable (String) -> Response) async -> LoopbackHTTPServer? {
        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        guard let listener = try? NWListener(using: parameters) else { return nil }
        let server = LoopbackHTTPServer(listener: listener)
        // The connection handler must be set before the listener starts (EINVAL otherwise).
        listener.newConnectionHandler = { [weak server] connection in
            guard let server else {
                connection.cancel()
                return
            }
            server.serve(connection, handler: handler)
        }
        let queue = DispatchQueue(label: "de.macexplorer.tests.http.listener")
        let isReady = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = Mutex(false)
            let finish: @Sendable (Bool) -> Void = { value in
                let first = once.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: value) }
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 5) { finish(false) }
        }
        return isReady && server.port != 0 ? server : nil
    }

    private func serve(_ connection: NWConnection, handler: @escaping @Sendable (String) -> Response) {
        connection.start(queue: queue)
        receiveHeader(connection, buffer: Data()) { [weak self] header in
            guard let self, let header else {
                connection.cancel()
                return
            }
            let requestLine = header.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
            let parts = requestLine.split(separator: " ")
            let target = parts.count > 1 ? String(parts[1]) : "/"
            targets.withLock { $0.append(target) }
            let response = handler(target)
            var data = Data("HTTP/1.1 \(response.status) Test\r\nContent-Type: \(response.contentType)\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\n\r\n".utf8)
            data.append(response.body)
            connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private func receiveHeader(_ connection: NWConnection, buffer: Data, completion: @escaping @Sendable (String?) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] content, _, isComplete, error in
            var buffer = buffer
            if let content { buffer.append(content) }
            if let text = String(data: buffer, encoding: .utf8), let end = text.range(of: "\r\n\r\n") {
                completion(String(text[..<end.lowerBound]))
                return
            }
            guard let self, error == nil, !isComplete, buffer.count < 1_048_576 else {
                completion(nil)
                return
            }
            receiveHeader(connection, buffer: buffer, completion: completion)
        }
    }
}
