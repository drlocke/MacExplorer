import CoreServices
import ExplorerCore
import Foundation
import Synchronization

/// Watches a repository's git directory with FSEvents and reports changes of `HEAD`, `index`,
/// `refs/…` and `packed-refs`, debounced by 500 ms (DEV-127).
///
/// The FSEvents callback is a C function; it runs on a private serial queue and never touches
/// actor-isolated state directly.
public final class GitMetadataWatcher: Sendable {
    /// The debounce interval of DEV-127.
    public static let debounce: Duration = .milliseconds(500)

    private let gitDirectory: URL
    private let debounceInterval: Duration
    private let onChange: @Sendable () -> Void
    private let queue = IntegrationSupport.makeQueue("gitWatcher", qos: .utility)
    private let state = Mutex(State())

    private struct State {
        var stream: StreamHandle?
        var generation = 0
    }

    /// The stream reference; only used under the lock or on the watcher's queue.
    private struct StreamHandle: @unchecked Sendable {
        let reference: FSEventStreamRef
    }

    /// - Parameters:
    ///   - gitDirectory: the repository's git directory.
    ///   - debounce: the quiet time before `onChange` runs.
    ///   - onChange: called once per burst of metadata changes.
    public init(gitDirectory: URL, debounce: Duration = GitMetadataWatcher.debounce, onChange: @escaping @Sendable () -> Void) {
        self.gitDirectory = gitDirectory
        self.debounceInterval = debounce
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    /// Whether a changed path inside the git directory affects the status.
    public static func isRelevant(_ path: String, gitDirectory: String) -> Bool {
        guard IntegrationSupport.path(path, isInside: gitDirectory) else { return false }
        let relative = path == gitDirectory ? "" : String(path.dropFirst(gitDirectory.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if relative.isEmpty { return true }
        if relative.hasSuffix(".lock") { return false }
        return relative == "HEAD" || relative == "index" || relative == "packed-refs" || relative == "MERGE_HEAD"
            || relative == "refs" || relative.hasPrefix("refs/")
    }

    /// Starts watching; calling it again has no effect.
    public func start() {
        guard state.withLock({ $0.stream == nil }) else { return }
        let info = Unmanaged.passUnretained(self).toOpaque()
        var context = FSEventStreamContext(version: 0, info: info, retain: nil, release: nil, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(kCFAllocatorDefault, gitMetadataWatcherCallback, &context,
                                               [IntegrationSupport.canonicalPath(gitDirectory)] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1, flags)
        else {
            Log.system.error("The Git metadata watcher could not be created")
            return
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        let handle = StreamHandle(reference: stream)
        state.withLock { $0.stream = handle }
    }

    /// Stops watching.
    public func stop() {
        guard let handle = state.withLock({ state -> StreamHandle? in
            defer { state.stream = nil }
            return state.stream
        }) else { return }
        let stream = handle.reference
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    fileprivate func handle(paths: [String]) {
        let directory = IntegrationSupport.canonicalPath(gitDirectory)
        guard paths.contains(where: { Self.isRelevant($0, gitDirectory: directory) }) else { return }
        let generation = state.withLock { state -> Int in
            state.generation += 1
            return state.generation
        }
        let seconds = Double(debounceInterval.components.seconds) + Double(debounceInterval.components.attoseconds) / 1e18
        let onChange = onChange
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.state.withLock({ $0.generation == generation && $0.stream != nil }) else { return }
            onChange()
        }
    }
}

/// The C callback of the FSEvents stream (nonisolated; runs on the watcher's private queue).
private func gitMetadataWatcherCallback(
    _ stream: ConstFSEventStreamRef, _ info: UnsafeMutableRawPointer?, _ count: Int,
    _ paths: UnsafeMutableRawPointer, _ flags: UnsafePointer<FSEventStreamEventFlags>, _ ids: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    let watcher = Unmanaged<GitMetadataWatcher>.fromOpaque(info).takeUnretainedValue()
    let array = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
    watcher.handle(paths: array.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
}
