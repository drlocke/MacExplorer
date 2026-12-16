import Foundation
import Network
import Synchronization

/// A loopback HTTP server that records requests (PANE-086: "checked with a local test server
/// that records hits"). Answers every request with a 1×1 GIF.
final class LocalHTTPServer: Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "de.macexplorer.tests.http")
    private let hitCount = HitCounter()
    private let readyPort = Mutex<UInt16?>(nil)

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    /// Starts listening and returns the port.
    func start() async throws -> UInt16 {
        let listener = listener
        let hits = hitCount
        let queue = queue
        listener.newConnectionHandler = { @Sendable connection in
            hits.increment()
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { @Sendable _, _, _, _ in
                let gif: [UInt8] = [0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0x21, 0xF9, 4, 1, 0, 0, 0, 0,
                                    0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0, 0x3B]
                var response = Data("HTTP/1.1 200 OK\r\nContent-Type: image/gif\r\nContent-Length: \(gif.count)\r\nConnection: close\r\n\r\n".utf8)
                response.append(contentsOf: gif)
                connection.send(content: response, completion: .contentProcessed { @Sendable _ in connection.cancel() })
            }
        }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, any Error>) in
            let resumed = Mutex(false)
            listener.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready:
                    guard resumed.withLock({ let was = $0; $0 = true; return !was }) else { return }
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    guard resumed.withLock({ let was = $0; $0 = true; return !was }) else { return }
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// The number of connections received.
    var hits: Int { hitCount.value }

    func stop() { listener.cancel() }
}

/// A thread-safe connection counter (an `Atomic` cannot be captured by the handlers).
private final class HitCounter: Sendable {
    private let count = Mutex(0)
    func increment() { count.withLock { $0 += 1 } }
    var value: Int { count.withLock { $0 } }
}
