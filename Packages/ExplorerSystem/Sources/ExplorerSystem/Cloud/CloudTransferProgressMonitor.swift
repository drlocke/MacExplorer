import ExplorerCore
import Foundation
import Synchronization

/// A transfer published for a file by a File Provider, iCloud or another app (DEV-062,
/// DEV-066, MAC-G051).
public struct CloudTransferProgress: Sendable, Hashable {
    /// What the publisher does.
    public enum Kind: String, Sendable, Hashable {
        case downloading
        case uploading
        case copying
        case other
    }

    /// The file the progress is published for.
    public var url: URL
    /// What the publisher does.
    public var kind: Kind
    /// 0…1, `nil` while indeterminate.
    public var fractionCompleted: Double?
    /// Whether the publisher accepts cancellation.
    public var isCancellable: Bool
    /// Whether the publisher accepts pausing.
    public var isPausable: Bool
    /// "12 MB of 80 MB — 2 minutes remaining".
    public var additionalDescription: String?
}

/// An event of the transfer monitor.
public enum CloudTransferEvent: Sendable, Hashable {
    case updated(CloudTransferProgress)
    /// The publisher removed its progress (finished or cancelled).
    case ended(URL)
}

/// Observes published file progress under a folder with `Progress.addSubscriber(forFileURL:)`,
/// throttled to ten updates per second per item. Cancelling calls `cancel()` on the publisher's
/// proxy.
public final class CloudTransferProgressMonitor: Sendable {
    /// The shortest interval between two updates of one item.
    public static let minimumUpdateInterval: Duration = .milliseconds(100)

    public init() {}

    /// The transfers under `folder` until the consumer cancels the stream.
    public func observe(_ folder: URL) -> AsyncStream<CloudTransferEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CloudTransferEvent.self, bufferingPolicy: .bufferingNewest(512))
        let registry = TransferRegistry(continuation: continuation)
        let subscriber = Progress.addSubscriber(forFileURL: folder) { @Sendable progress in
            registry.published(progress)
            return { @Sendable in registry.unpublished(progress) }
        }
        let token = SubscriberToken(subscriber)
        continuation.onTermination = { @Sendable _ in
            token.remove()
            registry.stop()
        }
        return stream
    }

    /// Cancels the published transfer of an item seen by any running observation.
    public func cancel(_ url: URL) {
        TransferRegistry.cancel(url)
    }

    /// The transfer kind of a published file operation.
    static func transferKind(of operation: Progress.FileOperationKind?) -> CloudTransferProgress.Kind {
        switch operation {
        case .some(.downloading), .some(.receiving): .downloading
        case .some(.uploading): .uploading
        case .some(.copying), .some(.duplicating): .copying
        default: .other
        }
    }
}

/// Keeps the observed progress objects and their KVO observations.
private final class TransferRegistry: @unchecked Sendable {
    // @unchecked: all mutable state is guarded by `lock`; Progress is thread-safe.
    private let lock = NSLock()
    private let continuation: AsyncStream<CloudTransferEvent>.Continuation
    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var lastEmit: [URL: ContinuousClock.Instant] = [:]
    private var stopped = false

    /// The progress objects of every running observation (for ``CloudTransferProgressMonitor/cancel(_:)``).
    private static let active = Mutex<[URL: Progress]>([:])

    init(continuation: AsyncStream<CloudTransferEvent>.Continuation) {
        self.continuation = continuation
    }

    static func cancel(_ url: URL) {
        let progress = active.withLock { $0[url.standardizedFileURL] }
        progress?.cancel()
    }

    /// The file of a published progress. Subscriber proxies carry it in the user info while
    /// their `fileURL` property is `nil`.
    static func fileURL(of progress: Progress) -> URL? {
        (progress.fileURL ?? progress.userInfo[.fileURLKey] as? URL)?.standardizedFileURL
    }

    func published(_ progress: Progress) {
        guard let url = Self.fileURL(of: progress) else { return }
        Self.active.withLock { $0[url] = progress }
        let observation = progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self] progress, _ in
            self?.emit(progress, url: url)
        }
        let keep = lock.withLock { () -> Bool in
            guard !stopped else { return false }
            observations[ObjectIdentifier(progress)] = observation
            return true
        }
        if !keep { observation.invalidate() }
    }

    func unpublished(_ progress: Progress) {
        let observation = lock.withLock { observations.removeValue(forKey: ObjectIdentifier(progress)) }
        observation?.invalidate()
        guard let url = Self.fileURL(of: progress) else { return }
        Self.active.withLock { _ = $0.removeValue(forKey: url) }
        lock.withLock { _ = lastEmit.removeValue(forKey: url) }
        continuation.yield(.ended(url))
    }

    func stop() {
        let all = lock.withLock { () -> [NSKeyValueObservation] in
            stopped = true
            defer { observations.removeAll() }
            return Array(observations.values)
        }
        for observation in all { observation.invalidate() }
    }

    private func emit(_ progress: Progress, url: URL) {
        let clock = ContinuousClock()
        let now = clock.now
        let finished = progress.fractionCompleted >= 1
        let allowed = lock.withLock { () -> Bool in
            if let last = lastEmit[url], now - last < CloudTransferProgressMonitor.minimumUpdateInterval, !finished { return false }
            lastEmit[url] = now
            return true
        }
        guard allowed else { return }
        let kind = CloudTransferProgressMonitor.transferKind(of: progress.fileOperationKind)
        continuation.yield(.updated(CloudTransferProgress(
            url: url, kind: kind, fractionCompleted: progress.isIndeterminate ? nil : progress.fractionCompleted,
            isCancellable: progress.isCancellable, isPausable: progress.isPausable,
            additionalDescription: progress.localizedAdditionalDescription
        )))
    }
}

/// Holds the subscriber object returned by `Progress.addSubscriber` until removal.
private final class SubscriberToken: @unchecked Sendable {
    // @unchecked: the opaque subscriber is removed once under `lock`.
    private let lock = NSLock()
    private var subscriber: Any?

    init(_ subscriber: Any) {
        self.subscriber = subscriber
    }

    func remove() {
        let value = lock.withLock { () -> Any? in
            defer { subscriber = nil }
            return subscriber
        }
        if let value { Progress.removeSubscriber(value) }
    }
}
