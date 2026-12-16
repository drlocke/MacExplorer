import CoreServices
import Foundation

/// An FSEvents stream with file-level events on a private serial queue (name index
/// maintenance, SRCH-106; live crawl results, SRCH-028). The callback is a C function built in
/// this nonisolated file; events are handed to a `@Sendable` handler.
///
/// The stream is created without `kFSEventStreamCreateFlagWatchRoot` (OPS-G019): with it, the
/// FSEvents client library opens a descriptor on every component of each watched path
/// ((components + 3) per path, outside ExplorerCore's `DescriptorBudget`), and these streams
/// exist per indexed location and per live search root. The watched folder's own rename or
/// removal still arrives as a file event on the root path itself (`ItemRenamed`/`ItemRemoved`,
/// see ``Event/isRenamedOrRemoved``); owners treat it as a root change. Renames of the folder's
/// ancestors are not reported.
final class FileEventStream: @unchecked Sendable {
    /// One file-system event.
    struct Event: Sendable, Hashable {
        var path: String
        var flags: FSEventStreamEventFlags
        var id: FSEventStreamEventId

        /// Events were coalesced or lost below the path: walk it again. (`RootChanged` needs
        /// `WatchRoot`, which these streams do not use; root changes are
        /// ``isRenamedOrRemoved`` events on the root path.)
        var mustRescan: Bool {
            flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0
                || flags & FSEventStreamEventFlags(kFSEventStreamEventFlagUserDropped) != 0
                || flags & FSEventStreamEventFlags(kFSEventStreamEventFlagKernelDropped) != 0
                || flags & FSEventStreamEventFlags(kFSEventStreamEventFlagEventIdsWrapped) != 0
        }

        var isHistoryDone: Bool { flags & FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) != 0 }

        /// The item at the path was renamed (moved away, moved in) or removed. On a watched
        /// root's own path this is how a stream without `WatchRoot` reports a root change.
        var isRenamedOrRemoved: Bool {
            flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed) != 0
                || flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRemoved) != 0
        }
    }

    /// The creation flags: file-level events as CF types, delivered without deferral, and
    /// deliberately without `kFSEventStreamCreateFlagWatchRoot` (OPS-G019, see the type
    /// description).
    static let creationFlags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)

    /// Holds the handler for the C callback (the stream keeps an unretained pointer to it).
    final class Box {
        let handler: @Sendable ([Event]) -> Void

        init(handler: @escaping @Sendable ([Event]) -> Void) {
            self.handler = handler
        }
    }

    private let queue: DispatchQueue
    private let box: Box
    private var stream: FSEventStreamRef?

    /// - Parameters:
    ///   - sinceWhen: the last event id already processed (catch-up after a relaunch), or
    ///     `kFSEventStreamEventIdSinceNow`.
    ///   - flags: the creation flags; production streams use ``creationFlags`` (tests measure
    ///     the cost of other flags).
    init?(
        paths: [String], sinceWhen: FSEventStreamEventId, latency: TimeInterval, flags: FSEventStreamCreateFlags = FileEventStream.creationFlags,
        queue: DispatchQueue, handler: @escaping @Sendable ([Event]) -> Void
    ) {
        self.queue = queue
        box = Box(handler: handler)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(box).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
            guard let info else { return }
            let box = Unmanaged<FileEventStream.Box>.fromOpaque(info).takeUnretainedValue()
            let array = unsafeBitCast(paths, to: NSArray.self)
            var events: [FileEventStream.Event] = []
            events.reserveCapacity(count)
            for index in 0..<count {
                guard let path = array[index] as? String else { continue }
                events.append(FileEventStream.Event(path: path, flags: flags[index], id: ids[index]))
            }
            box.handler(events)
        }
        guard let created = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, paths as CFArray, sinceWhen, latency, flags) else { return nil }
        stream = created
    }

    deinit {
        stop()
    }

    /// Starts delivering events on the queue.
    @discardableResult
    func start() -> Bool {
        guard let stream else { return false }
        FSEventStreamSetDispatchQueue(stream, queue)
        return FSEventStreamStart(stream)
    }

    /// Stops and releases the stream.
    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// The newest event id of the system (the starting point of new locations).
    static var currentEventID: FSEventStreamEventId { FSEventsGetCurrentEventId() }
}
