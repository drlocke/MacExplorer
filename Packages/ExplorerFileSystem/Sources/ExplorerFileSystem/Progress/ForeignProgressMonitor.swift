import ExplorerCore
import Foundation

/// Observes file progress that other apps publish for items in the visible folders
/// (MAC-G050): Safari and browser downloads, copies by other apps, AirDrop.
///
/// - One `Progress.addSubscriber(forFileURL:withPublishingHandler:)` per visible folder (tab
///   folders, folders expanded in Details or List trees, parent folders of visible search
///   results), at most ``maximumSubscriptions``; when more folders are visible, the most
///   recently shown ones win. A folder that leaves the screen is unsubscribed.
/// - Progress published before the subscription is reported too (``Snapshot/isOld``, no start
///   animation). The proxy's `fileURL` can be nil in the first callback, so the URL is also read
///   from `userInfo[.fileURLKey]`.
/// - Progress that MacExplorer's own operations publish (OPS-051) is ignored: the File
///   Operations window already shows it (``isOwnPublication``).
/// - URLs are normalized before matching (standardized, `/private` prefix of `/var`, `/tmp`,
///   `/etc` removed).
/// - ``cancel(_:)`` reaches the publisher's cancellation handler; ``pause(_:)`` and
///   ``resume(_:)`` reach its pausing and resuming handlers.
/// - A pause or resume that MacExplorer asked for shows at once and holds until the proxy
///   reports the requested state (``PauseState``: Foundation's proxy can lose a quick second
///   change); changes the publisher makes on its own show as reported.
///
/// The monitor lives on the main actor and publishes Sendable ``Snapshot``s to its ``updates``
/// stream (ExplorerModel keys them to items by ``Snapshot/fileURL``).
@MainActor
public final class ForeignProgressMonitor {
    /// The largest number of folder subscriptions (MAC-G050).
    public static let maximumSubscriptions = 64

    /// The state of one foreign progress.
    public struct Snapshot: Sendable, Hashable, Identifiable {
        public let id: UUID
        /// The normalized file the progress is about.
        public var fileURL: URL
        /// 0…1.
        public var fraction: Double
        public var isIndeterminate: Bool
        public var additionalDescription: String?
        public var isCancellable: Bool
        public var isPausable: Bool
        /// `Progress.kind` (`NSProgressKindFile`), when set.
        public var kind: String?
        /// `NSProgressFileOperationKind…` (downloading, copying, …), when set.
        public var fileOperationKind: String?
        /// Published before MacExplorer subscribed (no start animation).
        public var isOld: Bool
        /// The publisher unpublished the progress (finished or cancelled).
        public var isFinished: Bool
        /// The progress is paused: the state ``ForeignProgressMonitor/pause(_:)`` or
        /// ``ForeignProgressMonitor/resume(_:)`` asked for until the proxy reports it, otherwise
        /// the state the publisher reports (it can also pause in its own UI).
        public var isPaused: Bool

        /// A snapshot (the monitor builds them from published progress; the Model's tests and
        /// fakes build their own).
        public init(id: UUID = UUID(), fileURL: URL, fraction: Double = 0, isIndeterminate: Bool = false, additionalDescription: String? = nil,
                    isCancellable: Bool = false, isPausable: Bool = false, kind: String? = nil, fileOperationKind: String? = nil,
                    isOld: Bool = false, isFinished: Bool = false, isPaused: Bool = false) {
            self.id = id
            self.fileURL = fileURL
            self.fraction = max(0, min(1, fraction))
            self.isIndeterminate = isIndeterminate
            self.additionalDescription = additionalDescription
            self.isCancellable = isCancellable
            self.isPausable = isPausable
            self.kind = kind
            self.fileOperationKind = fileOperationKind
            self.isOld = isOld
            self.isFinished = isFinished
            self.isPaused = isPaused
        }

        /// Another app downloads the file (`NSProgressFileOperationKindDownloading`, Safari and
        /// other browsers); otherwise it writes it (copies, AirDrop, exports).
        public var isDownloading: Bool {
            fileOperationKind == Progress.FileOperationKind.downloading.rawValue
                || fileOperationKind == Progress.FileOperationKind.receiving.rawValue
        }
    }

    /// Snapshots as they change; each change of a progress yields a new snapshot with the same ``Snapshot/id``.
    public let updates: AsyncStream<Snapshot>
    private let continuation: AsyncStream<Snapshot>.Continuation

    private struct Subscription {
        let folder: URL
        let token: SubscriptionToken
    }

    /// Keeps a live proxy and its observations.
    private final class Tracked {
        let progress: ProgressBox
        var snapshot: Snapshot
        var observations: [NSKeyValueObservation] = []
        /// The pause or resume MacExplorer asked for that the proxy has not reported yet.
        var pause = PauseState()

        init(progress: ProgressBox, snapshot: Snapshot) {
            self.progress = progress
            self.snapshot = snapshot
        }
    }

    private var subscriptions: [String: Subscription] = [:]
    private var order: [String] = []
    private var tracked: [UUID: Tracked] = [:]
    private var ownURLs = Set<String>()
    private let isExternallyOwned: @MainActor (URL) -> Bool

    /// Creates a monitor. `isOwnPublication` tells whether a URL belongs to one of MacExplorer's
    /// own jobs (in addition to the URLs registered with ``registerOwnPublication(_:)``).
    public init(isOwnPublication: @escaping @MainActor (URL) -> Bool = { _ in false }) {
        isExternallyOwned = isOwnPublication
        (updates, continuation) = AsyncStream.makeStream(of: Snapshot.self)
    }

    isolated deinit {
        for subscription in subscriptions.values { Progress.removeSubscriber(subscription.token.value) }
        continuation.finish()
    }

    // MARK: - Folders

    /// The subscribed folders, most recently shown first.
    public var subscribedFolders: [URL] { order.compactMap { subscriptions[$0]?.folder } }

    /// The live foreign progresses.
    public var activeSnapshots: [Snapshot] { tracked.values.map(\.snapshot).filter { !$0.isFinished } }

    /// Sets the visible folders, most recently shown first. Folders beyond
    /// ``maximumSubscriptions`` and folders no longer visible are unsubscribed.
    public func setVisibleFolders(_ folders: [URL]) {
        var wanted: [String] = []
        var urls: [String: URL] = [:]
        for folder in folders {
            let key = Self.normalizedPath(folder)
            guard urls[key] == nil else { continue }
            urls[key] = URL(filePath: key, directoryHint: .isDirectory)
            wanted.append(key)
            if wanted.count == Self.maximumSubscriptions { break }
        }
        for key in order where !wanted.contains(key) {
            if let subscription = subscriptions.removeValue(forKey: key) { Progress.removeSubscriber(subscription.token.value) }
        }
        for key in wanted where subscriptions[key] == nil {
            guard let folder = urls[key] else { continue }
            let token = Self.subscribe(to: folder, monitor: WeakMonitor(self))
            subscriptions[key] = Subscription(folder: folder, token: token)
        }
        order = wanted
    }

    /// Unsubscribes every folder.
    public func removeAllSubscriptions() {
        setVisibleFolders([])
    }

    // MARK: - Own publications

    /// Registers a URL that one of MacExplorer's own jobs publishes progress for (OPS-051).
    public func registerOwnPublication(_ url: URL) {
        ownURLs.insert(Self.normalizedPath(url))
    }

    /// Removes a registration.
    public func unregisterOwnPublication(_ url: URL) {
        ownURLs.remove(Self.normalizedPath(url))
    }

    func isOwnPublication(_ url: URL) -> Bool {
        ownURLs.contains(Self.normalizedPath(url)) || isExternallyOwned(url)
    }

    // MARK: - Actions

    /// Cancels a foreign progress (reaches the publisher's cancellation handler).
    public func cancel(_ id: UUID) {
        tracked[id]?.progress.value.cancel()
    }

    /// Pauses a foreign progress when the publisher supports it. The snapshot shows the pause
    /// at once (``PauseState``).
    public func pause(_ id: UUID) {
        requestPause(true, for: id)
    }

    /// Resumes a paused foreign progress. The snapshot shows the resume at once.
    public func resume(_ id: UUID) {
        requestPause(false, for: id)
    }

    /// Asks the publisher to pause or resume and records the request (``PauseState``): the
    /// snapshot shows it until the proxy changes to the requested state. A pause of progress
    /// that is not pausable is passed on but not recorded, so the snapshot keeps showing what
    /// the publisher reports.
    private func requestPause(_ isPaused: Bool, for id: UUID) {
        guard let entry = tracked[id] else { return }
        let progress = entry.progress.value
        if !isPaused || progress.isPausable {
            entry.pause.request(isPaused, proxyIsPaused: progress.isPaused)
        }
        if isPaused { progress.pause() } else { progress.resume() }
        changed(id: id)
    }

    // MARK: - Callbacks

    fileprivate func published(_ box: ProgressBox, id: UUID) {
        let progress = box.value
        guard let url = Self.fileURL(of: progress) else { return }
        if isOwnPublication(url) { return }
        let snapshot = Self.snapshot(of: progress, id: id, url: url, isFinished: false)
        let entry = Tracked(progress: box, snapshot: snapshot)
        tracked[id] = entry
        entry.observations = Self.observe(progress, id: id, monitor: WeakMonitor(self))
        continuation.yield(snapshot)
    }

    /// The proxy changed its `isPaused` (``PauseState/proxyChanged(to:)``).
    fileprivate func pauseReported(id: UUID, isPaused: Bool?) {
        guard let entry = tracked[id] else { return }
        if let isPaused { entry.pause.proxyChanged(to: isPaused) }
        changed(id: id)
    }

    fileprivate func changed(id: UUID) {
        guard let entry = tracked[id] else { return }
        let progress = entry.progress.value
        let url = Self.fileURL(of: progress) ?? entry.snapshot.fileURL
        var snapshot = Self.snapshot(of: progress, id: id, url: url, isFinished: false)
        snapshot.isOld = entry.snapshot.isOld
        snapshot.isPaused = entry.pause.shown(proxyIsPaused: snapshot.isPaused)
        guard snapshot != entry.snapshot else { return }
        entry.snapshot = snapshot
        continuation.yield(snapshot)
    }

    fileprivate func unpublished(id: UUID) {
        guard let entry = tracked.removeValue(forKey: id) else { return }
        entry.observations.forEach { $0.invalidate() }
        var snapshot = entry.snapshot
        snapshot.isFinished = true
        continuation.yield(snapshot)
    }

    // MARK: - Nonisolated helpers (system callbacks)

    /// A weak reference to the monitor that system callbacks can carry (read on the main actor).
    fileprivate final class WeakMonitor: Sendable {
        weak let monitor: ForeignProgressMonitor?

        init(_ monitor: ForeignProgressMonitor) {
            self.monitor = monitor
        }
    }

    /// Builds the publishing handler in a nonisolated context: the system may call it on any
    /// thread (it is usually the main thread); the work hops to the main actor.
    private nonisolated static func subscribe(to folder: URL, monitor: WeakMonitor) -> SubscriptionToken {
        let token = Progress.addSubscriber(forFileURL: folder) { @Sendable progress in
            let id = UUID()
            let box = ProgressBox(progress)
            Task { @MainActor in monitor.monitor?.published(box, id: id) }
            return { @Sendable in
                Task { @MainActor in monitor.monitor?.unpublished(id: id) }
            }
        }
        return SubscriptionToken(token)
    }

    private nonisolated static func observe(_ progress: Progress, id: UUID, monitor: WeakMonitor) -> [NSKeyValueObservation] {
        let handler: @Sendable () -> Void = {
            Task { @MainActor in monitor.monitor?.changed(id: id) }
        }
        // The new value travels with the change, so a request is confirmed by the change to
        // the requested state, not by a later read of the proxy.
        let pauseHandler: @Sendable (Bool?) -> Void = { isPaused in
            Task { @MainActor in monitor.monitor?.pauseReported(id: id, isPaused: isPaused) }
        }
        return [
            progress.observe(\.fractionCompleted) { _, _ in handler() },
            progress.observe(\.isIndeterminate) { _, _ in handler() },
            progress.observe(\.localizedAdditionalDescription) { _, _ in handler() },
            progress.observe(\.isCancellable) { _, _ in handler() },
            progress.observe(\.isPausable) { _, _ in handler() },
            progress.observe(\.isPaused, options: [.new]) { _, change in pauseHandler(change.newValue) },
            progress.observe(\.fileURL) { _, _ in handler() },
        ]
    }

    nonisolated static func fileURL(of progress: Progress) -> URL? {
        if let url = progress.fileURL { return URL(filePath: normalizedPath(url)) }
        if let url = progress.userInfo[.fileURLKey] as? URL { return URL(filePath: normalizedPath(url)) }
        return nil
    }

    nonisolated static func snapshot(of progress: Progress, id: UUID, url: URL, isFinished: Bool) -> Snapshot {
        let description = progress.localizedAdditionalDescription
        return Snapshot(
            id: id, fileURL: url, fraction: max(0, min(1, progress.fractionCompleted)), isIndeterminate: progress.isIndeterminate,
            additionalDescription: description?.isEmpty == false ? description : nil, isCancellable: progress.isCancellable,
            isPausable: progress.isPausable, kind: progress.kind?.rawValue,
            fileOperationKind: (progress.fileOperationKind ?? progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind)?.rawValue,
            isOld: progress.isOld, isFinished: isFinished, isPaused: progress.isPaused
        )
    }

    /// The normalized form of a file URL for matching.
    nonisolated static func normalizedPath(_ url: URL) -> String {
        var path = Location.normalizedPath(url.standardizedFileURL.path(percentEncoded: false))
        for alias in ["tmp", "var", "etc"] where Location.path(path, isInside: "/private/" + alias) {
            path = String(path.dropFirst("/private".count))
        }
        return path
    }
}

/// Whether a foreign progress shows as paused (MAC-G051). Foundation's proxy can lose the second
/// of two pause changes its publisher makes within a few milliseconds: after a pause and an
/// immediate resume the proxy stays paused for good while the publisher runs (macOS 27). So a
/// pause or resume that MacExplorer asked for is shown until the proxy changes to it; changes away
/// from it are stale reports of an earlier state. Once the proxy has reported the requested
/// state, the proxy's value shows again, including changes the publisher makes on its own.
struct PauseState: Hashable, Sendable {
    /// The requested state the proxy has not reported yet.
    private(set) var requested: Bool?

    /// Records a request. With no request pending and the proxy already in that state there is
    /// nothing to wait for; otherwise the newest request replaces a pending one.
    mutating func request(_ isPaused: Bool, proxyIsPaused: Bool) {
        if requested != nil || proxyIsPaused != isPaused { requested = isPaused }
    }

    /// The proxy changed its `isPaused` to `isPaused`: a change to the requested state confirms
    /// the request.
    mutating func proxyChanged(to isPaused: Bool) {
        if requested == isPaused { requested = nil }
    }

    /// The state to show while the proxy reports `proxyIsPaused`.
    func shown(proxyIsPaused: Bool) -> Bool {
        requested ?? proxyIsPaused
    }
}

/// Carries the opaque subscriber token.
final class SubscriptionToken: @unchecked Sendable {
    // Created once and handed back to `Progress.removeSubscriber`.
    let value: Any

    init(_ value: Any) {
        self.value = value
    }
}

/// Carries a progress proxy to the main actor; it is only used there afterwards.
final class ProgressBox: Sendable {
    let value: Progress

    init(_ value: Progress) {
        self.value = value
    }
}
