import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerPreview
import Foundation
import Observation

/// Another app's progress for an item, as the views draw it (MAC-G051): the icon bar with
/// percentage, the Status column, the dimmed name, the Preview pane and Properties lines and
/// the VoiceOver value.
public nonisolated struct ForeignItemProgress: Hashable, Sendable {
    /// What the other app does with the file.
    public enum Kind: Hashable, Sendable {
        /// It downloads or receives it (browsers, AirDrop).
        case downloading
        /// It writes it (copies, exports).
        case writing
    }

    /// The publisher's progress identity.
    public var id: UUID
    /// 0…1, `nil` while indeterminate.
    public var fraction: Double?
    /// The publisher's own detail ("12 MB of 80 MB").
    public var additionalDescription: String?
    /// What the other app does.
    public var kind: Kind
    /// Whether (x) cancels it.
    public var isCancellable: Bool
    /// Whether Pause and Resume apply.
    public var isPausable: Bool
    /// Whether it is paused.
    public var isPaused: Bool

    /// The progress of a published snapshot.
    public init(_ snapshot: ForeignProgressMonitor.Snapshot) {
        id = snapshot.id
        fraction = snapshot.isIndeterminate ? nil : snapshot.fraction
        additionalDescription = snapshot.additionalDescription
        kind = snapshot.isDownloading ? .downloading : .writing
        isCancellable = snapshot.isCancellable
        isPausable = snapshot.isPausable
        isPaused = snapshot.isPaused
    }

    /// The whole percentage, `nil` while indeterminate.
    public var percent: Int? { fraction.map { Int(($0 * 100).rounded(.down)) } }

    /// "Being downloaded by another app (45%)" / „Wird von einer anderen App geladen (45 %)“,
    /// "Being written by another app (45%)" / „Wird von einer anderen App geschrieben (45 %)“;
    /// without the percentage while indeterminate (Preview pane, Properties, Status column).
    public var statusText: String {
        guard let fraction else {
            return kind == .downloading ? loc("operation.foreignProgress.downloading") : loc("operation.foreignProgress.writing")
        }
        let percent = fraction.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down).locale(LocalizationOverride.formattingLocale))
        return kind == .downloading ? loc("operation.foreignProgress.downloading.percent \(percent)") : loc("operation.foreignProgress.writing.percent \(percent)")
    }
}

public extension ForeignItemProgress {
    /// The Preview pane's progress bar for this progress (MAC-G051).
    var previewProgress: PreviewForeignProgress {
        PreviewForeignProgress(activity: kind == .downloading ? .downloading : .writing, fraction: fraction,
                               additionalDescription: additionalDescription, isCancellable: isCancellable, isPausable: isPausable, isPaused: isPaused)
    }
}

/// Other apps' progress for files in the visible folders (MAC-G050): browser downloads, copies by
/// other apps, AirDrop.
///
/// - The visible folders are the current folder of the active tab of every visible window,
///   the folders expanded in its Details or List tree, and the parent folders of the visible
///   rows of search results; the key window's come first, at most ``maximumFolders``. A folder
///   that leaves the screen is unsubscribed (``ForeignProgressObserving/setVisibleFolders(_:)``).
/// - The files MacExplorer's own transfers write or read are registered as own publications, so
///   their progress (OPS-051) is not reported twice.
/// - The snapshots are kept per file (canonical path) until the publisher finishes; the views
///   draw them (MAC-G051) and cancel, pause or resume through this center.
@Observable
public final class ForeignProgressCenter {
    /// The most folders observed at once.
    public static let maximumFolders = ForeignProgressMonitor.maximumSubscriptions
    /// Visible-folder changes within this time are applied together.
    public static let refreshDelay: TimeInterval = 0.1
    /// Updates of a file's progress are applied at most this often (10 per second, MAC-G051);
    /// a new progress and a finished one apply at once.
    public static let updateInterval: TimeInterval = 0.1

    /// The live foreign progresses by file (canonical path).
    public private(set) var snapshots: [String: ForeignProgressMonitor.Snapshot] = [:]

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var refreshWork: ScheduledWork?
    @ObservationIgnored private var appliedFolders: [String] = []
    @ObservationIgnored private var ownURLs: [UUID: [URL]] = [:]
    @ObservationIgnored private var pendingUpdates: [String: ForeignProgressMonitor.Snapshot] = [:]
    @ObservationIgnored private var updateWork: ScheduledWork?
    @ObservationIgnored private let observers = ObserverList<Set<ItemID>>()

    init(app: AppModel) {
        self.app = app
    }

    private var monitor: (any ForeignProgressObserving)? { app.services.foreignProgress }

    // MARK: Lifecycle

    /// Starts receiving snapshots (the app model calls it once).
    func start() {
        guard updatesTask == nil, let monitor else { return }
        let updates = monitor.updates
        updatesTask = Task { [weak self] in
            for await snapshot in updates {
                guard let self else { return }
                self.received(snapshot)
            }
        }
    }

    /// Stops observing (the app tears down).
    func stop() {
        updatesTask?.cancel()
        updatesTask = nil
        refreshWork?.cancel()
        refreshWork = nil
        updateWork?.cancel()
        updateWork = nil
        pendingUpdates = [:]
        monitor?.setVisibleFolders([])
    }

    // MARK: Reading

    /// The foreign progress of a file shown in a view, `nil` when no other app reports one.
    public func progress(of item: FileItem) -> ForeignProgressMonitor.Snapshot? {
        snapshots[Self.key(item.url)]
    }

    /// The foreign progress of an item as the views draw it (MAC-G051), `nil` when no other app
    /// reports one.
    public func itemProgress(of item: FileItem) -> ForeignItemProgress? {
        progress(of: item).map(ForeignItemProgress.init)
    }

    /// Observes the items whose foreign progress appeared, changed or ended (at most
    /// ``updateInterval`` apart per file); the handler runs until the token is cancelled.
    public func addObserver(_ handler: @escaping (Set<ItemID>) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    /// Items left their folders or were renamed (their identity changed): a progress published
    /// under the old name is dropped, the new name gets its own.
    func itemsDisappeared(_ ids: [ItemID]) {
        var gone = Set<ItemID>()
        for id in ids {
            let key = Self.key(URL(filePath: id.rawValue))
            if snapshots.removeValue(forKey: key) != nil { gone.insert(id) }
            pendingUpdates[key] = nil
        }
        if !gone.isEmpty { observers.send(gone) }
    }

    /// Cancels another app's progress for a file (its cancellation handler runs).
    public func cancel(_ item: FileItem) {
        guard let snapshot = progress(of: item), snapshot.isCancellable else { return }
        monitor?.cancel(snapshot.id)
    }

    /// Pauses another app's pausable progress.
    public func pause(_ item: FileItem) {
        guard let snapshot = progress(of: item), snapshot.isPausable else { return }
        monitor?.pause(snapshot.id)
    }

    /// Resumes another app's paused progress.
    public func resume(_ item: FileItem) {
        guard let snapshot = progress(of: item), snapshot.isPausable else { return }
        monitor?.resume(snapshot.id)
    }

    /// The folders observed now, most recently shown first.
    public var observedFolders: [URL] { appliedFolders.map { URL(filePath: $0, directoryHint: .isDirectory) } }

    nonisolated static func key(_ url: URL) -> String { Location.canonicalPath(url.modelPath) }

    private func received(_ snapshot: ForeignProgressMonitor.Snapshot) {
        let key = Self.key(snapshot.fileURL)
        let id = ItemID(url: snapshot.fileURL)
        if snapshot.isFinished {
            pendingUpdates[key] = nil
            if snapshots[key]?.id == snapshot.id {
                snapshots[key] = nil
                observers.send([id])
            }
        } else if snapshots[key] == nil || snapshots[key]?.id != snapshot.id {
            // A new progress is shown at once.
            pendingUpdates[key] = nil
            snapshots[key] = snapshot
            observers.send([id])
        } else if snapshots[key] != snapshot {
            // Updates of a shown progress are applied together, ten times a second at most.
            pendingUpdates[key] = snapshot
            scheduleUpdates()
        }
    }

    private func scheduleUpdates() {
        guard updateWork == nil else { return }
        updateWork = app.scheduler.schedule(after: Self.updateInterval, tolerance: 0.02) { [weak self] in
            guard let self else { return }
            self.updateWork = nil
            let updates = self.pendingUpdates
            self.pendingUpdates = [:]
            var changed = Set<ItemID>()
            for (key, snapshot) in updates where self.snapshots[key]?.id == snapshot.id && self.snapshots[key] != snapshot {
                self.snapshots[key] = snapshot
                changed.insert(ItemID(url: snapshot.fileURL))
            }
            if !changed.isEmpty { self.observers.send(changed) }
        }
    }

    // MARK: Visible folders

    /// Something that decides the visible folders changed (a navigation, a tier change, an
    /// expansion, scrolled search results): they are applied shortly after.
    func visibleFoldersChanged() {
        guard monitor != nil, refreshWork == nil else { return }
        refreshWork = app.scheduler.schedule(after: Self.refreshDelay, tolerance: 0.05) { [weak self] in
            guard let self else { return }
            self.refreshWork = nil
            self.applyVisibleFolders()
        }
    }

    /// Applies the visible folders now.
    func applyVisibleFolders() {
        guard let monitor else { return }
        let folders = Array(visibleFolders().prefix(Self.maximumFolders))
        let keys = folders.map(Self.key)
        guard keys != appliedFolders else { return }
        appliedFolders = keys
        monitor.setVisibleFolders(folders)
        // Progress of files in folders no longer shown is dropped.
        let shown = Set(keys)
        snapshots = snapshots.filter { shown.contains(Self.key(URL(filePath: $0.key).deletingLastPathComponent())) }
    }

    /// The visible folders, the key window's first, then the other windows front to back.
    func visibleFolders() -> [URL] {
        var windows = app.windows.filter { app.activity.isEffectivelyVisible($0) }
        if let key = app.keyWindowID, let index = windows.firstIndex(where: { $0.id == key }) {
            windows.insert(windows.remove(at: index), at: 0)
        }
        var folders: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            if seen.insert(Self.key(url)).inserted { folders.append(url) }
        }
        for window in windows {
            guard let tab = window.activeTab else { continue }
            if let folder = tab.folderURL { add(folder) }
            for id in tab.expandedFolders { add(URL(filePath: id.rawValue, directoryHint: .isDirectory)) }
            if case .search = tab.location {
                for id in tab.metadata.visibleItemIDs {
                    if let item = tab.contents.item(withID: id) { add(item.url.deletingLastPathComponent()) }
                }
            }
        }
        return folders
    }

    // MARK: Own publications (OPS-051)

    /// A transfer was submitted: the files it reads and writes are MacExplorer's own.
    func jobSubmitted(_ id: UUID, intent: FileOperationIntent) {
        guard let monitor else { return }
        var urls: [URL] = []
        switch intent {
        case .copy(let sources, let destination), .move(let sources, let destination):
            for source in sources { urls += [source, destination.appending(component: source.lastPathComponent)] } // posix-name: the source's name
        case .transfer(_, let items), .ruleTransfer(_, let items), .comparisonCopy(let items, _):
            for item in items {
                let name = item.destinationName.map { FileNameCodec.posix(fromDisplay: $0) } ?? item.source.lastPathComponent
                urls += [item.source, item.destinationFolder.appending(component: name)] // posix-name: the final name
            }
        case .duplicate(let items):
            urls = items
        default:
            return
        }
        ownURLs[id] = urls
        for url in urls { monitor.registerOwnPublication(url) }
    }

    /// A job ended: its files are no longer MacExplorer's own publications.
    func jobFinished(_ id: UUID) {
        guard let urls = ownURLs.removeValue(forKey: id), let monitor else { return }
        for url in urls { monitor.unregisterOwnPublication(url) }
    }
}
