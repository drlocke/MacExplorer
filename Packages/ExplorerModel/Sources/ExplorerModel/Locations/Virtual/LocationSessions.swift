import ExplorerCore
import Foundation

// Two reusable ``LocationSession`` implementations for providers of virtual locations:
//
// - ``ComputedLocationSession`` computes a complete snapshot (items, sections, progress) and
//   computes it again on change signals, Refresh and after a cold period; the directory model
//   diffs every snapshot (selection and scroll position stay).
// - ``UnionLocationSession`` merges the sessions of several folders into one list (the
//   Applications and Utilities union folders, libraries), each member's items transformed.

// MARK: - Snapshots

/// The complete state of a computed location.
public nonisolated struct LocationSnapshot: Sendable {
    /// The items.
    public var items: [FileItem]
    /// The sections (Home, This Mac); empty for plain lists.
    public var sections: [LocationSection]
    /// A progress or status line (`nil`: none).
    public var progress: LocationProgress?
    /// A failure instead of items.
    public var failure: LocationFailure?

    /// A snapshot.
    public init(items: [FileItem] = [], sections: [LocationSection] = [], progress: LocationProgress? = nil, failure: LocationFailure? = nil) {
        self.items = items
        self.sections = sections
        self.progress = progress
        self.failure = failure
    }

    /// A failed snapshot.
    public static func failed(_ failure: LocationFailure) -> LocationSnapshot {
        LocationSnapshot(failure: failure)
    }
}

/// A session over a snapshot function.
///
/// The snapshot is computed when the session starts, again (coalesced over ``debounce``) when a
/// registered change signal fires, on Refresh, and when a cold tab becomes visible after changes
/// were signalled. Warm and foreground tabs apply changes live; cold tabs only mark the session
/// dirty (TABS-G12). The first successful snapshot is delivered as one complete batch, later ones
/// as `reset` events.
public final class ComputedLocationSession: LocationSession {
    /// Computes the snapshot (runs on the main actor; blocking work belongs in services).
    public typealias Compute = () async -> LocationSnapshot
    /// Registers change callbacks; the returned tokens are cancelled when the session stops.
    public typealias Observe = (_ changed: @escaping () -> Void) -> [ObserverToken]

    /// The coalescing interval of change signals.
    public let debounce: TimeInterval
    private let scheduler: any ModelScheduling
    private let compute: Compute
    private let observe: Observe
    private let onReload: (() -> Void)?
    private var handler: ((LocationEvent) -> Void)?
    private var tokens: [ObserverToken] = []
    private var task: Task<Void, Never>?
    private var pending: ScheduledWork?
    private var generation = 0
    private var hasDelivered = false
    private var isStopped = false
    private var isDirty = false
    private var lastSections: [LocationSection]?
    private var lastProgress: LocationProgress?
    private var activity = LocationActivity(tier: .cold)

    /// A session.
    ///
    /// - Parameters:
    ///   - scheduler: the model scheduler (debounce).
    ///   - debounce: the coalescing interval of change signals (100 ms by default).
    ///   - observe: registers the change signals of the location.
    ///   - onReload: called before the snapshot is computed again for Refresh (drop caches).
    ///   - compute: computes the snapshot.
    public init(scheduler: any ModelScheduling, debounce: TimeInterval = 0.1, observe: @escaping Observe = { _ in [] },
                onReload: (() -> Void)? = nil, compute: @escaping Compute) {
        self.scheduler = scheduler
        self.debounce = debounce
        self.observe = observe
        self.onReload = onReload
        self.compute = compute
    }

    /// Whether a snapshot was delivered.
    public var hasDeliveredSnapshot: Bool { hasDelivered }

    public func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        tokens = observe { [weak self] in self?.noteChange() }
        emit(.status(.loading))
        run()
    }

    public func stop() {
        isStopped = true
        generation += 1
        task?.cancel()
        pending?.cancel()
        for token in tokens { token.cancel() }
        tokens = []
        handler = nil
    }

    public func stopLoading() {
        generation += 1
        task?.cancel()
        if hasDelivered {
            emit(.status(.loaded))
        } else {
            hasDelivered = true
            emit(.batch(LocationBatch(items: [], isFirst: true, isFinal: true)))
        }
    }

    public func reload(invalidatingCaches: Bool) {
        pending?.cancel()
        onReload?()
        run()
    }

    public func setActivity(_ newActivity: LocationActivity) {
        let old = activity
        activity = newActivity
        if old.tier == .cold, newActivity.tier > .cold, isDirty {
            isDirty = false
            run()
        }
    }

    /// Signals a change (the observers call it; providers may call it directly).
    public func noteChange() {
        guard !isStopped else { return }
        if activity.tier == .cold, hasDelivered {
            isDirty = true
            return
        }
        pending?.cancel()
        guard debounce > 0 else {
            // The source coalesces already (Home, Trash): compute at once.
            run()
            return
        }
        pending = scheduler.schedule(after: debounce) { [weak self] in
            self?.pending = nil
            self?.run()
        }
    }

    private func emit(_ event: LocationEvent) {
        guard !isStopped else { return }
        handler?(event)
    }

    private func run() {
        generation += 1
        let current = generation
        task?.cancel()
        let compute = compute
        task = Task { [weak self] in
            let snapshot = await compute()
            guard let self, !self.isStopped, self.generation == current, !Task.isCancelled else { return }
            self.deliver(snapshot)
        }
    }

    private func deliver(_ snapshot: LocationSnapshot) {
        if let failure = snapshot.failure {
            emit(.failed(failure))
            return
        }
        if lastSections != snapshot.sections || !hasDelivered {
            lastSections = snapshot.sections
            if !snapshot.sections.isEmpty || hasDelivered { emit(.sections(snapshot.sections)) }
        }
        if lastProgress != snapshot.progress {
            lastProgress = snapshot.progress
            emit(.progress(snapshot.progress))
        }
        if hasDelivered {
            emit(.reset(snapshot.items, isCatchUp: false))
        } else {
            hasDelivered = true
            emit(.batch(LocationBatch(items: snapshot.items, isFirst: true, isFinal: true)))
        }
    }
}

// MARK: - Unions

/// A session that merges the sessions of several folders (union folders, libraries).
///
/// Members are resolved when the session starts (libraries resolve their bookmarks first) and
/// again when a registered change signal fires (a library location was added or removed). A
/// member that fails, is deleted or loses its volume contributes no items; the union fails only
/// when every member fails. The union reports its first batch when the first member answers and
/// is loaded when every member is.
public final class UnionLocationSession: LocationSession {
    /// One folder of the union.
    public struct Member {
        /// A stable key (the folder path).
        public var key: String
        /// The folder's session (not started).
        public var session: any LocationSession
        /// Adds member facts to each item (`libraryLocation`).
        public var transform: (FileItem) -> FileItem

        /// A member.
        public init(key: String, session: any LocationSession, transform: @escaping (FileItem) -> FileItem = { $0 }) {
            self.key = key
            self.session = session
            self.transform = transform
        }
    }

    /// Resolves the members (or the failure of the whole location).
    public typealias Resolve = () async -> Result<[Member], LocationFailure>

    private final class State {
        let member: Member
        var items: [FileItem] = []
        var isFinal = false
        var failure: LocationFailure?

        init(member: Member) {
            self.member = member
        }
    }

    private let resolve: Resolve
    private let observe: ComputedLocationSession.Observe
    private var handler: ((LocationEvent) -> Void)?
    private var members: [State] = []
    private var tokens: [ObserverToken] = []
    private var resolveTask: Task<Void, Never>?
    private var generation = 0
    private var hasDeliveredFirst = false
    private var hasDeliveredFinal = false
    private var collectsReset = false
    private var isStopped = false
    private var activity = LocationActivity(tier: .cold)

    /// A union session.
    public init(observe: @escaping ComputedLocationSession.Observe = { _ in [] }, resolve: @escaping Resolve) {
        self.observe = observe
        self.resolve = resolve
    }

    /// The keys of the running members (tests, diagnostics).
    public var memberKeys: [String] { members.map(\.member.key) }

    public func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        tokens = observe { [weak self] in self?.restartMembers() }
        emit(.status(.loading))
        startMembers(isRestart: false)
    }

    public func stop() {
        isStopped = true
        generation += 1
        resolveTask?.cancel()
        for token in tokens { token.cancel() }
        tokens = []
        for state in members { state.member.session.stop() }
        members = []
        handler = nil
    }

    public func stopLoading() {
        for state in members { state.member.session.stopLoading() }
        if !hasDeliveredFinal {
            hasDeliveredFinal = true
            emit(.batch(LocationBatch(items: [], isFirst: !hasDeliveredFirst, isFinal: true)))
            hasDeliveredFirst = true
        }
    }

    public func reload(invalidatingCaches: Bool) {
        for state in members { state.member.session.reload(invalidatingCaches: invalidatingCaches) }
    }

    public func setActivity(_ newActivity: LocationActivity) {
        activity = newActivity
        for state in members { state.member.session.setActivity(newActivity) }
    }

    private func emit(_ event: LocationEvent) {
        guard !isStopped else { return }
        handler?(event)
    }

    private func restartMembers() {
        guard !isStopped else { return }
        startMembers(isRestart: true)
    }

    private func startMembers(isRestart: Bool) {
        generation += 1
        let current = generation
        resolveTask?.cancel()
        let resolve = resolve
        resolveTask = Task { [weak self] in
            let result = await resolve()
            guard let self, !self.isStopped, self.generation == current else { return }
            self.install(result, isRestart: isRestart)
        }
    }

    private func install(_ result: Result<[Member], LocationFailure>, isRestart: Bool) {
        for state in members { state.member.session.stop() }
        members = []
        switch result {
        case .failure(let failure):
            emit(.failed(failure))
            return
        case .success(let resolved):
            members = resolved.map(State.init)
        }
        collectsReset = isRestart && hasDeliveredFirst
        if members.isEmpty {
            collectsReset = false
            deliverUnion()
            return
        }
        for state in members {
            state.member.session.start { [weak self, weak state] event in
                guard let self, let state else { return }
                self.handle(event, from: state)
            }
            state.member.session.setActivity(activity)
        }
    }

    private var unionItems: [FileItem] { members.flatMap(\.items) }
    private var allFinal: Bool { members.allSatisfy(\.isFinal) }

    private func deliverUnion() {
        if hasDeliveredFirst {
            emit(.reset(unionItems, isCatchUp: false))
        } else {
            hasDeliveredFirst = true
            emit(.batch(LocationBatch(items: unionItems, isFirst: true, isFinal: true)))
        }
        hasDeliveredFinal = true
    }

    /// After a membership change the members' lists are collected silently and replace the
    /// union at once when every member answered.
    private func finishCollectingIfReady() {
        guard collectsReset, allFinal else { return }
        collectsReset = false
        deliverUnion()
    }

    private func handle(_ event: LocationEvent, from state: State) {
        let transform = state.member.transform
        switch event {
        case .batch(let batch):
            let items = batch.items.map(transform)
            state.items += items
            if batch.isFinal { state.isFinal = true }
            if collectsReset { finishCollectingIfReady() } else { emitProgress(adding: items) }
        case .changes(let changes):
            let added = changes.added.map(transform)
            let updated = changes.updated.map(transform)
            let removed = Set(changes.removed)
            state.items.removeAll { removed.contains($0.id) }
            for item in updated {
                if let index = state.items.firstIndex(where: { $0.id == item.id }) { state.items[index] = item }
            }
            state.items += added.filter { item in !state.items.contains { $0.id == item.id } }
            guard hasDeliveredFirst, !collectsReset else { return }
            emit(.changes(LocationChangeSet(added: added, updated: updated, removed: Array(removed), isCatchUp: changes.isCatchUp)))
        case .reset(let items, _):
            state.items = items.map(transform)
            state.isFinal = true
            memberListReplaced()
        case .failed(let failure):
            state.failure = failure
            state.items = []
            state.isFinal = true
            if members.allSatisfy({ $0.failure != nil }), let first = members.first?.failure {
                collectsReset = false
                emit(.failed(first))
                return
            }
            memberListReplaced()
        case .identity:
            state.items = []
            state.isFinal = true
            state.member.session.stop()
            memberListReplaced()
        case .status(let status):
            if case .slow = status { emit(event) }
        case .progress:
            emit(event)
        case .sections:
            break
        }
    }

    /// A member's list was replaced (reset, failure, identity change).
    private func memberListReplaced() {
        if collectsReset {
            finishCollectingIfReady()
        } else if hasDeliveredFirst {
            emit(.reset(unionItems, isCatchUp: false))
            if allFinal { hasDeliveredFinal = true }
        } else {
            emitProgress(adding: [])
        }
    }

    /// Emits the next batch of the union (first, intermediate or final).
    private func emitProgress(adding items: [FileItem]) {
        let isFinal = allFinal
        guard !hasDeliveredFinal else {
            if !items.isEmpty { emit(.changes(LocationChangeSet(added: items))) }
            return
        }
        if !hasDeliveredFirst || !items.isEmpty || isFinal {
            emit(.batch(LocationBatch(items: items, isFirst: !hasDeliveredFirst, isFinal: isFinal)))
            hasDeliveredFirst = true
            if isFinal { hasDeliveredFinal = true }
        }
    }
}

// MARK: - Wrapping

/// A session around another one that filters its items and replaces it when a change signal
/// fires (the Gallery restarts its query when the collection changes; packages such as the
/// Photos library are filtered out, PANE-058).
///
/// After a replacement the new session's items are collected until its final batch and then
/// replace the list at once, so the old items stay visible meanwhile.
public final class WrappingLocationSession: LocationSession {
    private let make: () -> any LocationSession
    private let isIncluded: (FileItem) -> Bool
    private let observe: ComputedLocationSession.Observe
    private var inner: (any LocationSession)?
    private var handler: ((LocationEvent) -> Void)?
    private var tokens: [ObserverToken] = []
    private var activity = LocationActivity(tier: .cold)
    private var generation = 0
    private var collecting: [FileItem]?
    private var isStopped = false

    /// A wrapper; `make` creates the inner session (again after every change signal).
    public init(observe: @escaping ComputedLocationSession.Observe = { _ in [] }, isIncluded: @escaping (FileItem) -> Bool = { _ in true },
                make: @escaping () -> any LocationSession) {
        self.observe = observe
        self.isIncluded = isIncluded
        self.make = make
    }

    public func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        tokens = observe { [weak self] in self?.replaceInner() }
        startInner(collecting: false)
    }

    public func stop() {
        isStopped = true
        for token in tokens { token.cancel() }
        tokens = []
        inner?.stop()
        inner = nil
        handler = nil
    }

    public func stopLoading() { inner?.stopLoading() }
    public func reload(invalidatingCaches: Bool) { inner?.reload(invalidatingCaches: invalidatingCaches) }

    public func setActivity(_ newActivity: LocationActivity) {
        activity = newActivity
        inner?.setActivity(newActivity)
    }

    private func replaceInner() {
        guard !isStopped else { return }
        inner?.stop()
        startInner(collecting: true)
    }

    private func startInner(collecting: Bool) {
        generation += 1
        let current = generation
        self.collecting = collecting ? [] : nil
        let session = make()
        inner = session
        session.start { [weak self] event in
            guard let self, self.generation == current else { return }
            self.forward(event)
        }
        session.setActivity(activity)
    }

    private func forward(_ event: LocationEvent) {
        guard !isStopped else { return }
        if collecting != nil {
            switch event {
            case .batch(let batch):
                collecting? += batch.items.filter(isIncluded)
                if batch.isFinal, let items = collecting {
                    collecting = nil
                    handler?(.reset(items, isCatchUp: false))
                }
            case .reset(let items, let isCatchUp):
                collecting = nil
                handler?(.reset(items.filter(isIncluded), isCatchUp: isCatchUp))
            case .changes(let changes):
                collecting? += changes.added.filter(isIncluded)
            case .failed, .identity, .status, .progress, .sections:
                if case .failed = event { collecting = nil }
                handler?(event)
            }
            return
        }
        switch event {
        case .batch(var batch):
            batch.items = batch.items.filter(isIncluded)
            handler?(.batch(batch))
        case .changes(var changes):
            changes.added = changes.added.filter(isIncluded)
            changes.updated = changes.updated.filter(isIncluded)
            guard !changes.isEmpty else { return }
            handler?(.changes(changes))
        case .reset(let items, let isCatchUp):
            handler?(.reset(items.filter(isIncluded), isCatchUp: isCatchUp))
        case .failed, .identity, .status, .progress, .sections:
            handler?(event)
        }
    }
}
