import ExplorerCore
import Foundation
import Synchronization

/// Runs blocking work (ImageIO, PDFKit, file reads, `stat`, extended attributes) off the Swift
/// cooperative pool on private serial dispatch queues.
///
/// Private serial queues overcommit, so a saturated global pool (for example during parallel
/// tests) never delays thumbnail or preview work (INSIGHTS: global queues do not overcommit).
/// Every job runs with the dataless-file I/O policy of the calling service, by default
/// ``DatalessIOPolicy/doNotMaterialize``, so no background read downloads a cloud-only file
/// (DEV-067, VIEWS-G274). The policy is thread state, which is why the work is synchronous.
public final class BlockingWorkQueue: Sendable {
    /// A flag that blocking work polls to stop early when the awaiting task is cancelled.
    public final class CancellationFlag: Sendable {
        private let cancelled = Atomic<Bool>(false)

        public init() {}

        /// Whether the awaiting task was cancelled.
        public var isCancelled: Bool { cancelled.load(ordering: .relaxed) }

        /// Throws ``ExplorerError`` (`cancelled`) when the awaiting task was cancelled.
        public func check() throws(ExplorerError) {
            if isCancelled { throw ExplorerError(.cancelled) }
        }

        func cancel() { cancelled.store(true, ordering: .relaxed) }
    }

    private let queues: [DispatchQueue]
    private let next = Atomic<Int>(0)
    private let policy: DatalessIOPolicy

    /// Creates `width` serial queues labelled `label.<n>`.
    public init(label: String, width: Int = 1, qos: DispatchQoS = .userInitiated, policy: DatalessIOPolicy = .doNotMaterialize) {
        let count = max(1, width)
        queues = (0..<count).map { DispatchQueue(label: "\(label).\($0)", qos: qos) }
        self.policy = policy
    }

    /// The number of serial queues.
    public var width: Int { queues.count }

    /// Runs `body` on the next queue (round robin) and returns its result.
    ///
    /// Task cancellation sets the flag passed to `body`; the result is still delivered, so
    /// callers decide how to treat work that finished after cancellation.
    public func run<T: Sendable>(_ body: @escaping @Sendable (CancellationFlag) throws -> T) async throws -> T {
        let index = next.add(1, ordering: .relaxed).oldValue
        let queue = queues[index % queues.count]
        let flag = CancellationFlag()
        let policy = policy
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                queue.async {
                    do {
                        let value = try withIOPolicy(policy) { try body(flag) }
                        continuation.resume(returning: value)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// Runs a non-throwing `body` on the next queue and returns its result. Cancellation only
    /// sets the flag passed to `body`.
    public func probe<T: Sendable>(_ body: @escaping @Sendable (CancellationFlag) -> T) async -> T {
        let index = next.add(1, ordering: .relaxed).oldValue
        let queue = queues[index % queues.count]
        let flag = CancellationFlag()
        let policy = policy
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
                queue.async {
                    continuation.resume(returning: withIOPolicy(policy) { body(flag) })
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// Runs `body` synchronously on one of the queues (for callers that already run on a
    /// dedicated thread, such as dispatch callbacks). Never call it from the main thread.
    public func sync<T>(_ body: () throws -> T) rethrows -> T {
        let index = next.add(1, ordering: .relaxed).oldValue
        let policy = policy
        return try queues[index % queues.count].sync {
            try withIOPolicy(policy) { try body() }
        }
    }
}

/// The shared queues of the preview package for short metadata probes and file reads that are
/// not thumbnails (thumbnails and icons have their own queues).
public enum PreviewWork {
    /// Four serial queues with the dataless policy off (DEV-067).
    public static let shared = BlockingWorkQueue(label: "de.macexplorer.preview.work", width: 4, qos: .userInitiated)
}

/// A box that moves a non-`Sendable` reference across isolation domains when the object is
/// only ever used by one domain at a time (PDFKit documents created on a worker and handed to
/// the main actor, `NSImage` built off the main thread).
public final class UncheckedSendableBox<Value>: @unchecked Sendable {
    /// The wrapped value.
    public let value: Value

    public init(_ value: Value) { self.value = value }
}
