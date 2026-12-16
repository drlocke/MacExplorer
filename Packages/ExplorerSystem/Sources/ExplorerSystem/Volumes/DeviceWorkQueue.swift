import ExplorerCore
import Foundation
import Synchronization

/// A private serial dispatch queue for blocking system calls of the volume, network, cloud and
/// device services (plan §4.4).
///
/// Blocking calls (`statfs`, DiskArbitration IPC, resource-value reads, keychain lookups) never
/// run on the Swift cooperative pool. Private serial queues overcommit, so a saturated global
/// pool cannot delay them (INSIGHTS: global queues do not overcommit). Every work item runs with
/// the dataless-file policy "do not materialize" (DEV-067): a background read never downloads
/// a cloud-only file. A language forced with `LocalizationOverride` for the calling task is
/// forced inside the work item too, so texts built there follow it.
final class DeviceWorkQueue: Sendable {
    let label: String
    private let queue: DispatchQueue

    init(label: String) {
        self.label = label
        queue = DispatchQueue(label: label)
    }

    /// Runs `work` on the queue and returns its result.
    func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        let language = LocalizationOverride.language
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            queue.async {
                let result = Result { try Self.execute(language: language, work) }
                continuation.resume(with: result)
            }
        }
    }

    /// Runs non-throwing `work` on the queue.
    func perform<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let language = LocalizationOverride.language
        return await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            queue.async {
                continuation.resume(returning: Self.execute(language: language, work))
            }
        }
    }

    /// Runs `work` with the dataless policy "do not materialize" and the caller's forced language.
    private static func execute<T>(language: String?, _ work: () throws -> T) throws -> T {
        guard let language else { return try withIOPolicy(.doNotMaterialize) { try work() } }
        return try LocalizationOverride.withLanguage(language) { try withIOPolicy(.doNotMaterialize) { try work() } }
    }

    /// The non-throwing variant of ``execute(language:_:)``.
    private static func execute<T>(language: String?, _ work: () -> T) -> T {
        guard let language else { return withIOPolicy(.doNotMaterialize) { work() } }
        return LocalizationOverride.withLanguage(language) { withIOPolicy(.doNotMaterialize) { work() } }
    }

    /// Runs `work` on the queue and gives up after `timeout`: the caller gets
    /// ``ExplorerError/Kind/timeout`` and a late result is dropped. A hung call keeps blocking
    /// this queue only, so callers use one queue per volume or server ("one call in flight").
    func run<T: Sendable>(timeout: Duration, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        let gate = ResumeOnce<T>()
        let language = LocalizationOverride.language
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            gate.install(continuation)
            queue.async {
                let result = Result { try Self.execute(language: language, work) }
                gate.resume(with: result)
            }
            DeviceWorkQueue.timerQueue.asyncAfter(deadline: .now() + DeviceSupport.seconds(timeout)) {
                gate.resume(with: .failure(ExplorerError(.timeout, itemName: nil, domain: "de.macexplorer.DeviceWorkQueue")))
            }
        }
    }

    /// The queue that fires timeouts (private and serial, so it overcommits).
    private static let timerQueue = DispatchQueue(label: "de.macexplorer.system.timeouts")
}

/// Resumes a continuation exactly once (whichever of result and timeout comes first).
final class ResumeOnce<T: Sendable>: Sendable {
    private let state = Mutex<(continuation: CheckedContinuation<T, any Error>?, done: Bool)>((nil, false))

    func install(_ continuation: CheckedContinuation<T, any Error>) {
        state.withLock { $0.continuation = continuation }
    }

    func resume(with result: Result<T, any Error>) {
        let continuation: CheckedContinuation<T, any Error>? = state.withLock { state in
            guard !state.done else { return nil }
            state.done = true
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(with: result)
    }
}

// MARK: - Event fan-out

/// A multi-subscriber `AsyncStream` fan-out: every subscriber gets every event published after it
/// subscribed. Used by the monitors (volumes, network hosts, devices, displays, uploads).
final class DeviceEventHub<Event: Sendable>: Sendable {
    private let subscribers = Mutex<[UUID: AsyncStream<Event>.Continuation]>([:])
    private let bufferSize: Int

    init(bufferSize: Int = 256) {
        self.bufferSize = bufferSize
    }

    /// A new stream of the events published from now on.
    func subscribe() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self, bufferingPolicy: .bufferingNewest(bufferSize))
        let id = UUID()
        subscribers.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.subscribers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    /// Delivers `event` to every subscriber.
    func publish(_ event: Event) {
        let continuations = subscribers.withLock { Array($0.values) }
        for continuation in continuations { continuation.yield(event) }
    }

    /// The number of live subscribers.
    var subscriberCount: Int { subscribers.withLock { $0.count } }

    /// Ends every stream.
    func finish() {
        let continuations = subscribers.withLock { table -> [AsyncStream<Event>.Continuation] in
            defer { table.removeAll() }
            return Array(table.values)
        }
        for continuation in continuations { continuation.finish() }
    }
}

// MARK: - Clock

/// The time source of the monitoring services (capacity refresh, probes with back-off, upload
/// monitoring, reconnect spacing, display debouncing). Production uses the system clocks; tests
/// inject a manual clock so rules such as "at most once per 60 s" or "back off from 30 s to
/// 5 min" are verified without waiting.
public protocol MonitoringClock: Sendable {
    /// Monotonic time since an arbitrary reference (does not jump with the wall clock).
    var now: Duration { get }
    /// The wall-clock time, for persisted timestamps ("Updated 7 minutes ago").
    var wallNow: Date { get }
    /// Suspends the calling task for `duration`; throws `CancellationError` when cancelled.
    func sleep(for duration: Duration) async throws
}

/// The production clock: `ContinuousClock` for monotonic time and sleeping, `Date()` for
/// wall-clock time.
public struct SystemMonitoringClock: MonitoringClock {
    private let clock = ContinuousClock()
    private let reference: ContinuousClock.Instant

    public init() {
        reference = ContinuousClock().now
    }

    /// The monotonic time since the clock was created.
    public var now: Duration { clock.now - reference }
    /// The current date.
    public var wallNow: Date { Date() }

    public func sleep(for duration: Duration) async throws {
        try await clock.sleep(for: duration)
    }
}

// MARK: - Helpers

/// Small helpers shared by the device services.
enum DeviceSupport {
    /// A duration in seconds as a `TimeInterval`.
    static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    /// A string from a fixed-size C character array (`statfs.f_mntonname` …).
    static func string<T>(fixedCString tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let length = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: UnsafeBufferPointer(rebasing: bytes[0..<length]), as: UTF8.self)
        }
    }

    /// The property list in a tool's output, which may be preceded by other text (license
    /// agreements, warnings). `nil` when the output contains no property list.
    static func propertyList(in output: Data) -> Any? {
        // Plain text would parse as an old-style (OpenStep) property list string: only XML and
        // binary property lists count.
        var format = PropertyListSerialization.PropertyListFormat.xml
        if let value = try? PropertyListSerialization.propertyList(from: output, options: [], format: &format), format != .openStep {
            return value
        }
        guard let start = output.range(of: Data("<?xml".utf8)) else { return nil }
        return try? PropertyListSerialization.propertyList(from: output.subdata(in: start.lowerBound..<output.endIndex), format: nil)
    }

    /// The standard POSIX path of a URL without a trailing slash ("/" stays "/").
    static func normalizedPath(_ url: URL) -> String {
        normalizedPath(url.standardizedFileURL.path(percentEncoded: false))
    }

    /// A path without a trailing slash ("/" stays "/").
    static func normalizedPath(_ path: String) -> String {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path.isEmpty ? "/" : path
    }

    /// Whether `path` equals `root` or lies below it (component-wise).
    static func isPath(_ path: String, inside root: String) -> Bool {
        let path = normalizedPath(path)
        let root = normalizedPath(root)
        if root == "/" { return true }
        return path == root || path.hasPrefix(root + "/")
    }

    /// The major version of the running macOS.
    static var operatingSystemMajorVersion: Int { ProcessInfo.processInfo.operatingSystemVersion.majorVersion }
}
