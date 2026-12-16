import ExplorerCore
import Foundation
import Synchronization

/// Helpers shared by the system-integration services (apps, default viewer, versions, Git,
/// image and AI actions, permissions).
///
/// Blocking system calls (LaunchServices lookups, ImageIO, Vision, `NSFileVersion`, Security
/// framework assessments) run on **private serial dispatch queues**, never on the Swift
/// cooperative pool and never on global queues: private serial queues overcommit, so a busy
/// process cannot starve them (INSIGHTS.md, "Global dispatch queues do not overcommit").
enum IntegrationSupport {
    /// Creates a private serial queue with the MacExplorer label prefix.
    static func makeQueue(_ name: String, qos: DispatchQoS = .userInitiated) -> DispatchQueue {
        DispatchQueue(label: "de.macexplorer.system.\(name)", qos: qos)
    }

    /// Runs blocking `work` on `queue` and resumes the caller with its result.
    static func run<T: Sendable>(on queue: DispatchQueue, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            queue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    /// Runs blocking, non-throwing `work` on `queue`.
    static func run<T: Sendable>(on queue: DispatchQueue, _ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }

    /// Runs blocking `work` on `queue` with the dataless-file policy off (DEV-067): background
    /// work never downloads cloud-only files.
    static func runWithoutMaterializing<T: Sendable>(on queue: DispatchQueue, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await run(on: queue) {
            try withIOPolicy(.doNotMaterialize) { try work() }
        }
    }

    /// Races `operation` against a timeout; throws ``ExplorerError`` `timeout` when the
    /// operation did not finish in time. The caller resumes at the deadline even when the
    /// operation does not react to cancellation (blocking work on a private queue keeps running
    /// in the background and its result is discarded).
    static func withTimeout<T: Sendable>(
        _ timeout: Duration, itemName: String? = nil, _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let race = TimeoutRace<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
                race.start(continuation: continuation, timeout: timeout, itemName: itemName, operation: operation)
            }
        } onCancel: {
            race.finish(.failure(ExplorerError(.cancelled, itemName: itemName)))
        }
    }

    /// The standardized path of a file URL with symbolic links resolved, for identity comparisons.
    static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Whether `path` equals `ancestor` or lies below it (path-component aware).
    static func path(_ path: String, isInside ancestor: String) -> Bool {
        if path == ancestor { return true }
        let prefix = ancestor.hasSuffix("/") ? ancestor : ancestor + "/"
        return path.hasPrefix(prefix)
    }

    /// Quotes `text` for a POSIX shell with single quotes (`it's` → `'it'\''s'`).
    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The language MacExplorer's own strings currently use ("en" or "de"): the forced
    /// language (tests, debug menu), otherwise the localization the system picked for this
    /// package's bundle.
    static var appLanguage: String {
        let language = LocalizationOverride.effectiveLanguage
            ?? ExplorerSystemResources.bundle.preferredLocalizations.first
            ?? "en"
        return String(language.prefix(2)).lowercased()
    }
}

/// The shared state of ``IntegrationSupport/withTimeout(_:itemName:_:)``: the first result wins
/// and cancels the other contender.
private final class TimeoutRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var tasks: [Task<Void, Never>] = []
        var pending: Result<T, any Error>?
    }

    private let state = Mutex(State())

    func start(continuation: CheckedContinuation<T, any Error>, timeout: Duration, itemName: String?,
               operation: @escaping @Sendable () async throws -> T) {
        let early = state.withLock { state -> Result<T, any Error>? in
            if let pending = state.pending { return pending }
            state.continuation = continuation
            return nil
        }
        if let early {
            continuation.resume(with: early)
            return
        }
        let work = Task { [self] in
            do { finish(.success(try await operation())) } catch { finish(.failure(error)) }
        }
        let timer = Task { [self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            finish(.failure(ExplorerError(.timeout, itemName: itemName)))
        }
        let cancelNow = state.withLock { state -> Bool in
            state.tasks = [work, timer]
            return state.continuation == nil
        }
        if cancelNow {
            work.cancel()
            timer.cancel()
        }
    }

    func finish(_ result: Result<T, any Error>) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>]) in
            guard let continuation = state.continuation else {
                if state.pending == nil { state.pending = result }
                return (nil, [])
            }
            state.continuation = nil
            state.pending = result
            return (continuation, state.tasks)
        }
        guard let continuation else { return }
        for task in tasks { task.cancel() }
        continuation.resume(with: result)
    }
}

/// A cancellable piece of work scheduled by a ``DeferredWorkScheduling`` implementation.
public protocol DeferredWork: Sendable {
    /// Cancels the work; it does not run (again) afterwards.
    func cancel()
}

/// Schedules delayed and repeating work (desktop picture rotation, snapshot idle unmount,
/// Git refresh debouncing). Tests inject a manual scheduler and advance time explicitly.
public protocol DeferredWorkScheduling: Sendable {
    /// Runs `action` once after `delay`.
    @discardableResult
    func schedule(after delay: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork
    /// Runs `action` every `interval` until the returned work is cancelled.
    @discardableResult
    func scheduleRepeating(every interval: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork
}

/// The production scheduler: unstructured tasks that sleep on the continuous clock (sleeping
/// does not block a thread of the cooperative pool).
public struct DeferredWorkScheduler: DeferredWorkScheduling {
    public init() {}

    @discardableResult
    public func schedule(after delay: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork {
        let task = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await action()
        }
        return TaskWork(task: task)
    }

    @discardableResult
    public func scheduleRepeating(every interval: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork {
        let task = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                await action()
            }
        }
        return TaskWork(task: task)
    }

    private struct TaskWork: DeferredWork {
        let task: Task<Void, Never>
        func cancel() { task.cancel() }
    }
}
