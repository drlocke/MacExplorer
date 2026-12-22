import ExplorerCore
import Foundation

/// Runs Spotlight queries with `NSMetadataQuery` (SRCH-020, SEARCH-G007).
///
/// Each query lives on its own serial `OperationQueue`: the query is started there, its
/// notifications arrive there (`notificationBatchingInterval` 0.2 s) and `NSMetadataItem`
/// values are copied into Sendable ``SpotlightResult``s immediately. Reads happen between
/// `disableUpdates()` and `enableUpdates()`, and every item's attributes are read in one call:
/// each call is a round trip to the metadata server. Results are delivered in slices, so a large
/// delivery shows its first rows at once and keeps the gathering bound informed. Cancelling the
/// consumer stops the query, also in the middle of a read.
///
/// Gathering is bounded: a query that reports nothing for ``gatheringStallTimeout`` before it
/// finished gathering counts as gathered (see `SpotlightGatheringBound`), so a busy or stuck
/// metadata server never makes a search, Home or a tag view wait without end.
public struct MetadataQueryRunner: SpotlightQuerying {
    /// How long a query may gather without reporting anything (`nil`: unbounded).
    public let gatheringStallTimeout: Duration?

    /// Creates a runner whose queries count as gathered after 30 s without any report.
    public init() {
        self.init(gatheringStallTimeout: SpotlightGatheringBound.defaultStallTimeout)
    }

    /// Creates a runner with an explicit gathering bound (`nil`: unbounded).
    public init(gatheringStallTimeout: Duration?) {
        self.gatheringStallTimeout = gatheringStallTimeout
    }

    /// Runs `request` on a private queue; cancelling the consumer stops the query.
    public func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: SpotlightEvent.self, throwing: (any Error).self)
        let session = MetadataQuerySession(request: request, continuation: continuation, control: control)
        continuation.onTermination = { _ in session.stop() }
        session.start()
        return SpotlightGatheringBound.bounded(stream, request: request, control: control, stallTimeout: gatheringStallTimeout.map { min($0, request.stallTimeout ?? $0) })
    }
}

/// One running `NSMetadataQuery`. All state is confined to `queue`.
final class MetadataQuerySession: @unchecked Sendable {
    private let request: SpotlightQueryRequest
    private let continuation: AsyncThrowingStream<SpotlightEvent, any Error>.Continuation
    private let control: SpotlightQueryControl?
    private let queue: OperationQueue
    private let query = NSMetadataQuery()
    private var observers: [any NSObjectProtocol] = []
    private var deliveredCount = 0
    private var deliveredPaths = Set<String>()
    /// The path of every delivered item: the item of a deleted file has no path any more when
    /// the query reports its removal (SRCH-028, verified by SpotlightIntegrationTests).
    private var pathsByItem: [ObjectIdentifier: String] = [:]
    private var isStopped = false
    /// Set by ``stop()`` at once: a read that is running on `queue` ends at its next item.
    private let cancellation = CancellationFlag()
    private var controlToken: UUID?

    init(request: SpotlightQueryRequest, continuation: AsyncThrowingStream<SpotlightEvent, any Error>.Continuation, control: SpotlightQueryControl?) {
        self.request = request
        self.continuation = continuation
        self.control = control
        queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        queue.name = "de.macexplorer.search.spotlight"
    }

    /// The attributes read besides the path.
    private lazy var attributes = request.attributes.filter { $0 != NSMetadataItemPathKey }

    /// The most results read before they are delivered.
    static let sliceSize = 256

    func start() {
        queue.addOperation { [self] in
            guard !cancellation.isCancelled else { return }
            guard let predicate = request.predicate.makePredicate() else {
                Log.search.error("Spotlight predicate does not parse")
                continuation.finish(throwing: ExplorerError(.unsupported, itemName: "Spotlight"))
                return
            }
            query.operationQueue = queue
            query.predicate = predicate
            query.searchScopes = request.scopes.map(Self.scopeValue)
            query.notificationBatchingInterval = request.batchingInterval
            if !request.valueListAttributes.isEmpty { query.valueListAttributes = request.valueListAttributes }
            if let sortAttribute = request.sortAttribute {
                query.sortDescriptors = [NSSortDescriptor(key: sortAttribute, ascending: request.sortAscending)]
            }
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: .NSMetadataQueryGatheringProgress, object: query, queue: queue) { [self] _ in
                gatheringProgressed()
            })
            observers.append(center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: queue) { [self] _ in
                gatheringFinished()
            })
            observers.append(center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: queue) { [self] notification in
                updated(notification.userInfo ?? [:])
            })
            if let control {
                controlToken = control.register { [weak self] paused in
                    self?.queue.addOperation { [weak self] in self?.setPaused(paused) }
                }
            }
            if !query.start() {
                Log.search.error("NSMetadataQuery did not start")
                finish()
                continuation.finish(throwing: ExplorerError(.unsupported, itemName: "Spotlight"))
            }
        }
    }

    func stop() {
        cancellation.cancel()
        queue.addOperation { [self] in finish() }
    }

    private func finish() {
        guard !isStopped else { return }
        isStopped = true
        query.stop()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        if let controlToken { control?.unregister(controlToken) }
    }

    private func setPaused(_ paused: Bool) {
        guard !isStopped else { return }
        if paused { query.disableUpdates() } else { query.enableUpdates() }
    }

    static func scopeValue(_ scope: SpotlightScope) -> Any {
        switch scope {
        case .localComputer: NSMetadataQueryLocalComputerScope
        case .indexedLocalComputer: NSMetadataQueryIndexedLocalComputerScope
        case .indexedNetwork: NSMetadataQueryIndexedNetworkScope
        case .folder(let url): url
        }
    }

    // MARK: - Reading

    private func gatheringProgressed() {
        guard !isStopped, request.sortAttribute == nil, request.limit == nil else { return }
        query.disableUpdates()
        let count = query.resultCount
        deliverResults(from: deliveredCount, to: count)
        deliveredCount = count
        query.enableUpdates()
    }

    private func gatheringFinished() {
        guard !isStopped else { return }
        query.disableUpdates()
        let count = query.resultCount
        if let limit = request.limit {
            deliverResults(from: 0, to: min(limit, count))
        } else {
            deliverResults(from: deliveredCount, to: count)
            // Reconcile: results may have moved while gathering.
            if deliveredPaths.count < count { deliverResults(from: 0, to: count) }
        }
        deliveredCount = count
        guard !cancellation.isCancelled else { return }
        var valueLists: [String: [SpotlightValueCount]] = [:]
        for attribute in request.valueListAttributes {
            let tuples = query.valueLists[attribute] ?? []
            valueLists[attribute] = tuples.compactMap { tuple in
                guard let value = tuple.value.flatMap({ SpotlightValue($0)?.string }) else { return nil }
                return SpotlightValueCount(value: value, count: tuple.count)
            }
        }
        query.enableUpdates()
        continuation.yield(.finishedGathering(valueLists: valueLists))
        if !request.isLive {
            finish()
            continuation.finish()
        }
    }

    private func updated(_ userInfo: [AnyHashable: Any]) {
        guard !isStopped, request.isLive else { return }
        query.disableUpdates()
        let added = (userInfo[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []).compactMap { read($0, relevance: nil) }
        let changed = (userInfo[NSMetadataQueryUpdateChangedItemsKey] as? [NSMetadataItem] ?? []).compactMap { read($0, relevance: nil) }
        let removed = (userInfo[NSMetadataQueryUpdateRemovedItemsKey] as? [NSMetadataItem] ?? []).compactMap { item -> URL? in
            let known = pathsByItem.removeValue(forKey: ObjectIdentifier(item))
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String ?? known else { return nil }
            return URL(fileURLWithPath: path)
        }
        deliveredCount = query.resultCount
        query.enableUpdates()
        for result in added { deliveredPaths.insert(result.url.path(percentEncoded: false)) }
        for url in removed { deliveredPaths.remove(url.path(percentEncoded: false)) }
        if !added.isEmpty || !removed.isEmpty || !changed.isEmpty {
            continuation.yield(.changes(added: added, removed: removed, changed: changed))
        }
    }

    /// Reads the results of a range that were not delivered yet and yields them in slices.
    private func deliverResults(from start: Int, to end: Int) {
        guard start < end else { return }
        var slice: [SpotlightResult] = []
        for index in start..<end {
            if cancellation.isCancelled { return }
            guard let item = query.result(at: index) as? NSMetadataItem, let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  deliveredPaths.insert(URL(fileURLWithPath: path).path(percentEncoded: false)).inserted else { continue }
            let relevance = (query.value(ofAttribute: NSMetadataQueryResultContentRelevanceAttribute, forResultAt: index) as? NSNumber)?.doubleValue
            slice.append(result(of: item, path: path, relevance: relevance))
            if slice.count == Self.sliceSize {
                continuation.yield(.results(slice))
                slice.removeAll(keepingCapacity: true)
            }
        }
        if !slice.isEmpty { continuation.yield(.results(slice)) }
    }

    private func read(_ item: NSMetadataItem, relevance: Double?) -> SpotlightResult? {
        guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
        return result(of: item, path: path, relevance: relevance)
    }

    private func result(of item: NSMetadataItem, path: String, relevance: Double?) -> SpotlightResult {
        if request.isLive { pathsByItem[ObjectIdentifier(item)] = path }
        // One round trip for every attribute: reading them one by one took 7 s for the 1,700
        // items of a Downloads folder, in one call 0.4 s.
        let values = attributes.isEmpty ? [:] : (item.values(forAttributes: attributes) ?? [:])
        return SpotlightResult(url: URL(fileURLWithPath: path), attributes: values.compactMapValues { SpotlightValue($0) }, relevance: relevance)
    }
}
