import CoreServices
import ExplorerCore
import Foundation
import Synchronization

/// A thin, thread-safe wrapper around one FSEvents stream delivered on a private serial
/// dispatch queue (`FSEventStreamSetDispatchQueue`).
///
/// The C callback is a static, non-capturing function; it forwards to a box that holds the
/// `@Sendable` handler, so no actor isolation is inherited by the callback (INSIGHTS: system
/// callbacks are built in nonisolated contexts). Event paths arrive as CF types
/// (`kFSEventStreamCreateFlagUseCFTypes`).
final class FileSystemEventStream: Sendable {
    /// One FSEvents event.
    struct Event: Sendable, Hashable {
        var path: String
        var flags: FSEventStreamEventFlags
        var id: FSEventStreamEventId

        func has(_ flag: Int) -> Bool { flags & FSEventStreamEventFlags(flag) != 0 }

        /// The event says that events were lost (the watched folders must be listed again).
        var requiresRescan: Bool {
            has(kFSEventStreamEventFlagMustScanSubDirs) || has(kFSEventStreamEventFlagUserDropped)
                || has(kFSEventStreamEventFlagKernelDropped) || has(kFSEventStreamEventFlagEventIdsWrapped)
        }

        /// The replay of historical events requested with `sinceWhen` is complete.
        var isHistoryDone: Bool { has(kFSEventStreamEventFlagHistoryDone) }
        /// A watched root was renamed, moved or deleted (`kFSEventStreamCreateFlagWatchRoot`).
        var isRootChanged: Bool { has(kFSEventStreamEventFlagRootChanged) }
        /// A volume was unmounted below or at the watched path.
        var isUnmount: Bool { has(kFSEventStreamEventFlagUnmount) }
        var isMount: Bool { has(kFSEventStreamEventFlagMount) }
        /// The item at the event path was renamed or moved away (or appeared by a rename), or
        /// it was removed. On a watched root itself this stands in for `RootChanged` in streams
        /// without `WatchRoot`.
        var isRenamedOrRemoved: Bool { has(kFSEventStreamEventFlagItemRenamed) || has(kFSEventStreamEventFlagItemRemoved) }
    }

    /// The descriptors the FSEvents client library opens for one path of a stream created with
    /// `kFSEventStreamCreateFlagWatchRoot` (OPS-G019): every component of the path, the root
    /// folder and its bookkeeping (measured on macOS 27: 14 for an 11-component path). A
    /// stream costs ``watchRootStreamOverhead`` more.
    static func watchRootDescriptorCost(of path: String) -> Int {
        path.split(separator: "/", omittingEmptySubsequences: true).count + 3
    }

    /// The descriptor a `WatchRoot` stream holds besides its paths.
    static let watchRootStreamOverhead = 1

    typealias Handler = @Sendable ([Event]) -> Void

    private final class Box: Sendable {
        let handler: Handler
        let lastEventID: Mutex<FSEventStreamEventId>

        init(handler: @escaping Handler, since: FSEventStreamEventId) {
            self.handler = handler
            lastEventID = Mutex(since)
        }
    }

    private struct StreamReference: @unchecked Sendable {
        // FSEventStreamRef is only touched under `stream`'s lock or on the stream's queue.
        let reference: FSEventStreamRef
    }

    /// The watched paths (as passed to FSEvents).
    let paths: [String]
    let queue: DispatchQueue
    private let box: Box
    private let stream = Mutex<StreamReference?>(nil)

    private static let callback: FSEventStreamCallback = { _, info, count, rawPaths, rawFlags, rawIDs in
        guard let info else { return }
        let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
        let paths = (Unmanaged<CFArray>.fromOpaque(rawPaths).takeUnretainedValue() as NSArray) as? [String] ?? []
        var events: [Event] = []
        events.reserveCapacity(count)
        for index in 0..<min(count, paths.count) {
            events.append(Event(path: paths[index], flags: rawFlags[index], id: rawIDs[index]))
        }
        if let last = events.last?.id, last != 0 {
            box.lastEventID.withLock { $0 = max($0, last) }
        }
        box.handler(events)
    }

    /// Creates (but does not start) a stream for `paths`.
    init(paths: [String], sinceWhen: FSEventStreamEventId = FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency: TimeInterval,
         flags: Int, queue: DispatchQueue, handler: @escaping Handler) {
        self.paths = paths
        self.queue = queue
        box = Box(handler: handler, since: sinceWhen == FSEventStreamEventId(kFSEventStreamEventIdSinceNow) ? FSEventsGetCurrentEventId() : sinceWhen)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(), retain: nil, release: nil,
                                           copyDescription: nil)
        let createFlags = FSEventStreamCreateFlags(flags | kFSEventStreamCreateFlagUseCFTypes)
        if let reference = FSEventStreamCreate(kCFAllocatorDefault, Self.callback, &context, paths as CFArray, sinceWhen, latency, createFlags) {
            FSEventStreamSetDispatchQueue(reference, queue)
            stream.withLock { $0 = StreamReference(reference: reference) }
        }
    }

    /// Starts delivering events; returns `false` when the stream could not be created or started.
    @discardableResult
    func start() -> Bool {
        stream.withLock { reference in
            guard let reference else { return false }
            return FSEventStreamStart(reference.reference)
        }
    }

    /// Stops the stream for good; no callback runs after this returns. The stream is torn down
    /// on its own queue, so a callback that is running finishes first.
    func stop() {
        let reference = stream.withLock { value -> StreamReference? in
            defer { value = nil }
            return value
        }
        guard let reference else { return }
        let teardown = {
            FSEventStreamStop(reference.reference)
            FSEventStreamInvalidate(reference.reference)
            FSEventStreamRelease(reference.reference)
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) == ObjectIdentifier(queue) {
            teardown()
        } else {
            queue.sync(execute: teardown)
        }
    }

    /// Marks the stream queues so ``stop()`` can tell whether it runs on one of them.
    private static let queueKey = DispatchSpecificKey<ObjectIdentifier>()

    /// A private serial queue for FSEvents delivery.
    static func makeQueue(label: String) -> DispatchQueue {
        let queue = DispatchQueue(label: label, qos: .userInitiated)
        queue.setSpecific(key: queueKey, value: ObjectIdentifier(queue))
        return queue
    }

    /// Asks FSEvents to deliver pending events now.
    func flush() {
        stream.withLock { reference in
            if let reference { FSEventStreamFlushAsync(reference.reference) }
        }
    }

    /// The ID of the last delivered event (or of "now" at creation), for `sinceWhen` on recreation.
    var lastEventID: FSEventStreamEventId { box.lastEventID.withLock { $0 } }

    var isRunning: Bool { stream.withLock { $0 != nil } }

    deinit {
        stop()
    }
}
