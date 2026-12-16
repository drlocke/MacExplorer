import CoreServices
import ExplorerCore
import Foundation
import Synchronization

// MARK: - Live results of crawled scopes (SRCH-028)

/// What a live crawl has entered and reported: the folders it walked (only their changes are
/// re-evaluated, so the traversal rules of the walk keep applying) and the hits it reported
/// with a signature of their values (unchanged items send no update).
final class CrawlLiveState: Sendable {
    /// The value signature of a reported hit.
    struct Signature: Hashable, Sendable {
        var name: String
        var size: Int64?
        var modified: Date?
        var tags: [String]
        var flags: UInt32
        var kind: ItemKind

        init(_ item: FileItem) {
            name = item.name
            size = item.size
            modified = item.dateModified
            tags = item.tags.map(\.name)
            flags = item.flags.rawValue
            kind = item.kind
        }
    }

    struct Reported: Sendable {
        var id: ItemID
        var signature: Signature
    }

    /// A watched root: its canonical path and the resolved path FSEvents reports.
    struct Root: Sendable {
        var path: String
        var resolvedPath: String
    }

    private struct State {
        var entered = Set<String>()
        var reported: [String: Reported] = [:]
    }

    let roots: [Root]
    private let state = Mutex(State())

    init(roots: [URL]) {
        self.roots = roots.map { url in
            let path = SearchPaths.path(of: url)
            return Root(path: path, resolvedPath: NameIndex.resolvedPath(path))
        }
    }

    /// The canonical path of an event path, `nil` outside every root.
    func path(ofEvent eventPath: String) -> String? {
        for root in roots {
            if let path = NameIndex.indexPath(ofEvent: eventPath, location: root.path, resolvedLocation: root.resolvedPath) { return path }
        }
        return nil
    }

    func enter(_ directory: String) {
        state.withLock { _ = $0.entered.insert(directory) }
    }

    func isEntered(_ directory: String) -> Bool {
        state.withLock { $0.entered.contains(directory) }
    }

    /// The entered folders directly inside `directory`.
    func enteredChildren(of directory: String) -> [String] {
        state.withLock { state in state.entered.filter { ($0 as NSString).deletingLastPathComponent == directory && $0 != directory } }
    }

    func record(_ hits: [SearchHit]) {
        state.withLock { state in
            for hit in hits where hit.item.archivePath == nil {
                state.reported[SearchPaths.path(of: hit.item.url)] = Reported(id: hit.id, signature: Signature(hit.item))
            }
        }
    }

    func reported(_ path: String) -> Reported? {
        state.withLock { $0.reported[path] }
    }

    /// The reported hits directly inside `directory`.
    func reportedChildren(of directory: String) -> [String: Reported] {
        state.withLock { state in state.reported.filter { ($0.key as NSString).deletingLastPathComponent == directory } }
    }

    /// Forgets `path` and everything below it; returns the reported hits that disappeared.
    func removeSubtree(_ path: String) -> [ItemID] {
        state.withLock { state in
            state.entered = state.entered.filter { !SearchPaths.isPath($0, inside: path) }
            let removed = state.reported.filter { SearchPaths.isPath($0.key, inside: path) }
            for key in removed.keys { state.reported.removeValue(forKey: key) }
            return removed.values.map(\.id)
        }
    }

    /// Forgets the reported hits at `paths`.
    func forget(_ paths: [String]) -> [ItemID] {
        state.withLock { state in paths.compactMap { state.reported.removeValue(forKey: $0)?.id } }
    }

    /// The reported hits below `path` (inclusive).
    func reportedPaths(inside path: String) -> Set<String> {
        state.withLock { state in Set(state.reported.keys.filter { SearchPaths.isPath($0, inside: path) }) }
    }
}

/// The FSEvents stream of a live crawl: file-level events of every root on a private queue,
/// delivered as an `AsyncStream` of batches. Without `WatchRoot` (OPS-G019): a root's own
/// rename or removal is an `ItemRenamed`/`ItemRemoved` event on the root path, which walks the
/// root again (``CrawlerBackend/affectedFolders(of:live:)``).
final class CrawlWatcher: Sendable {
    let events: AsyncStream<[FileEventStream.Event]>
    private let continuation: AsyncStream<[FileEventStream.Event]>.Continuation
    private let stream: FileEventStream
    private let queue: DispatchQueue

    init?(roots: [CrawlLiveState.Root], latency: TimeInterval) {
        guard !roots.isEmpty else { return nil }
        let (events, continuation) = AsyncStream.makeStream(of: [FileEventStream.Event].self, bufferingPolicy: .unbounded)
        let queue = DispatchQueue(label: "de.macexplorer.search.crawler.watch", qos: .utility)
        let handler: @Sendable ([FileEventStream.Event]) -> Void = { batch in continuation.yield(batch) }
        guard let stream = FileEventStream(
            paths: roots.map(\.resolvedPath), sinceWhen: FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency: latency, queue: queue, handler: handler
        ), stream.start() else {
            Log.search.error("Live results cannot watch the crawled folders")
            continuation.finish()
            return nil
        }
        self.events = events
        self.continuation = continuation
        self.stream = stream
        self.queue = queue
    }

    /// Stops the stream (on its queue, so no callback runs during the invalidation).
    func stop() {
        let stream = stream
        queue.sync { stream.stop() }
        continuation.finish()
    }
}

extension CrawlerBackend {
    /// Re-evaluates the folders of every event batch until the search is cancelled.
    func followChanges(
        _ events: AsyncStream<[FileEventStream.Event]>, context: CrawlContext, live: CrawlLiveState,
        continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation
    ) async {
        for await batch in events {
            if Task.isCancelled { break }
            await apply(batch, context: context, live: live, continuation: continuation)
        }
    }

    /// The folders a batch touches: the parents of changed items and changed folders that were
    /// walked (re-listed), and folders whose events were coalesced or roots that were renamed,
    /// moved or removed themselves (walked again).
    static func affectedFolders(of batch: [FileEventStream.Event], live: CrawlLiveState) -> (relist: [String], rescan: [String]) {
        var relist = Set<String>()
        var rescan = Set<String>()
        for event in batch where !event.isHistoryDone {
            guard let path = live.path(ofEvent: event.path) else { continue }
            if event.isRenamedOrRemoved, live.roots.contains(where: { $0.path == path }) {
                // A root was renamed, moved away or back, or removed: the stream has no
                // WatchRoot (OPS-G019), so this replaces RootChanged. Walking it again drops the
                // results of a vanished root and brings back those of a returned one.
                rescan.insert(path)
                continue
            }
            if event.mustRescan {
                // Lost events: walk the nearest walked folder again.
                var folder = path
                while !live.isEntered(folder), folder != "/", !live.roots.contains(where: { $0.path == folder }) {
                    folder = (folder as NSString).deletingLastPathComponent
                }
                rescan.insert(folder)
                continue
            }
            if live.isEntered(path) { relist.insert(path) }
            let parent = (path as NSString).deletingLastPathComponent
            if live.isEntered(parent) { relist.insert(parent) }
        }
        let rescans = rescan.sorted().filter { candidate in !rescan.contains { $0 != candidate && SearchPaths.isPath(candidate, inside: $0) } }
        let relists = relist.sorted().filter { folder in !rescans.contains { SearchPaths.isPath(folder, inside: $0) } }
        return (relists, rescans)
    }

    func apply(_ batch: [FileEventStream.Event], context: CrawlContext, live: CrawlLiveState,
               continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) async {
        let (relists, rescans) = Self.affectedFolders(of: batch, live: live)
        for folder in rescans {
            guard !Task.isCancelled else { return }
            await rescan(folder, context: context, live: live, continuation: continuation)
        }
        for folder in relists {
            guard !Task.isCancelled else { return }
            await relist(folder, context: context, live: live, continuation: continuation)
        }
    }

    /// Lists one walked folder again and reports what changed among its direct children; new
    /// subfolders are walked, removed ones drop their results.
    func relist(_ folder: String, context: CrawlContext, live: CrawlLiveState, continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) async {
        let subPlan = context.subPlan
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        let options = DirectoryEnumerationOptions(
            includesHiddenItems: subPlan.includesHiddenItems, isRecursive: false, descendsIntoPackages: subPlan.includesSystemFiles,
            crossesMountPoints: subPlan.crossesMountPoints, excludedPaths: context.excludedPaths, firstBatchSize: 500, batchSize: 2_000,
            includesTags: subPlan.tag != nil || context.matcher.readsTags
        )
        let items: [FileItem]
        do {
            items = try await read(url, options: options)
        } catch {
            if Task.isCancelled { return }
            if ExplorerError(error).kind == .notFound {
                let removed = live.removeSubtree(folder)
                if !removed.isEmpty { continuation.yield(.removed(removed)) }
            }
            return
        }
        var candidates: [FileItem] = []
        var descendable = Set<String>()
        var newFolders: [URL] = []
        for item in items {
            let path = SearchPaths.path(of: item.url)
            if shouldDescend(into: item, path: path, subPlan: subPlan, job: context.job, excludedPaths: context.excludedPaths) {
                descendable.insert(path)
                if !live.isEntered(path) { newFolders.append(item.url) }
            }
            if context.filter.accepts(item) { candidates.append(item) }
        }
        let hits = candidates.isEmpty ? [] : await evaluate(candidates, matcher: context.matcher, job: context.job, subPlan: subPlan)
        guard !Task.isCancelled else { return }
        report(hits, replacing: live.reportedChildren(of: folder), live: live, continuation: continuation)
        // Walked subfolders that are gone (deleted, renamed, now hidden) drop their results.
        var removed: [ItemID] = []
        for child in live.enteredChildren(of: folder) where !descendable.contains(child) {
            removed += live.removeSubtree(child)
        }
        if !removed.isEmpty { continuation.yield(.removed(removed)) }
        if !newFolders.isEmpty {
            await crawl(newFolders, context: context, live: live, seen: SeenPaths(), continuation: continuation) { hits in
                continuation.yield(.hits(hits))
            }
        }
    }

    /// Walks a folder again after lost events and reports the difference to what it reported.
    func rescan(_ folder: String, context: CrawlContext, live: CrawlLiveState, continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) async {
        let before = live.reportedPaths(inside: folder)
        var previous: [String: CrawlLiveState.Reported] = [:]
        for path in before { previous[path] = live.reported(path) }
        _ = live.removeSubtree(folder)
        var found: [SearchHit] = []
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        await crawl([url], context: context, live: live, seen: SeenPaths(), continuation: continuation) { hits in found += hits }
        guard !Task.isCancelled else { return }
        var added: [SearchHit] = []
        var updated: [SearchHit] = []
        var seen = Set<String>()
        for hit in found {
            let path = SearchPaths.path(of: hit.item.url)
            seen.insert(path)
            if let old = previous[path] {
                if old.signature != CrawlLiveState.Signature(hit.item) { updated.append(hit) }
            } else {
                added.append(hit)
            }
        }
        let removed = before.subtracting(seen).compactMap { previous[$0]?.id }
        if !added.isEmpty { continuation.yield(.hits(added)) }
        if !updated.isEmpty { continuation.yield(.updated(updated)) }
        if !removed.isEmpty { continuation.yield(.removed(removed)) }
    }

    /// Reports the hits of a re-listed folder against what it reported before.
    func report(_ hits: [SearchHit], replacing previous: [String: CrawlLiveState.Reported], live: CrawlLiveState,
                continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation) {
        var added: [SearchHit] = []
        var updated: [SearchHit] = []
        var current = Set<String>()
        for hit in hits {
            let path = SearchPaths.path(of: hit.item.url)
            current.insert(path)
            if let old = previous[path] {
                if old.signature != CrawlLiveState.Signature(hit.item) { updated.append(hit) }
            } else {
                added.append(hit)
            }
        }
        live.record(hits)
        let removed = live.forget(previous.keys.filter { !current.contains($0) })
        if !added.isEmpty { continuation.yield(.hits(added)) }
        if !updated.isEmpty { continuation.yield(.updated(updated)) }
        if !removed.isEmpty { continuation.yield(.removed(removed)) }
    }
}

// MARK: - Owner (SRCH-060)

/// The owner account of a file from its `lstat` record: crawled listings carry T0 data without
/// the owner (Spotlight results carry `kMDItemFSOwnerUserID`). An unknown uid is the number, as
/// the Owner column shows it. Blocking; runs on the crawler's queues.
enum FileOwnerReader {
    static func owner(of url: URL) -> String? {
        var info = stat()
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return lstat(path, &info)
        }
        guard result == 0 else { return nil }
        return AccountNames.userName(forID: info.st_uid) ?? String(info.st_uid)
    }

    /// The item with its owner, unless it has one already or is an archive entry.
    static func withOwner(_ item: FileItem) -> FileItem {
        guard item.extra[.owner] == nil, item.archivePath == nil, let owner = owner(of: item.url) else { return item }
        var copy = item
        copy.extra[.owner] = .string(owner)
        return copy
    }
}
