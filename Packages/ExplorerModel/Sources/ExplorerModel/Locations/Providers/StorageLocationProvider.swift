import ExplorerCore
import ExplorerFileSystem
import Foundation

/// The provider of a disk space analysis `Location.storage` (DEV-206 … DEV-209).
///
/// - Folders: the live contents of the folder shown, with the measured size of every item and its
///   share; hidden items are listed too, because they take space.
/// - Largest files: the largest files and packages below the folder.
/// - Duplicates: the groups of files with the same contents.
///
/// Items can be opened, renamed, cut, copied and moved to the Trash like everywhere else; deleting
/// permanently is not offered.
public final class StorageLocationProvider: LocationProvider {
    public let identifier = "storage"
    private unowned let app: AppModel
    private let folders: FolderLocationProvider

    /// A provider.
    public init(app: AppModel, folders: FolderLocationProvider) {
        self.app = app
        self.folders = folders
    }

    public func handles(_ location: Location) -> Bool {
        if case .storage = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        guard case .storage(let view) = location else { return .none }
        return LocationCapabilities(
            canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: false, canCutItems: true, dropBehavior: .refuse,
            supportsSearch: true, supportsFilters: true, supportsHiddenItems: false, isLive: true,
            viewTemplate: FolderTemplates.templateID(for: location), itemsComeFromSeveralFolders: view.mode != .folders
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .storage(let view) = location else { return EmptyLocationSession() }
        let center = app.storage
        switch view.mode {
        case .folders:
            let inner = folders.makeSession(for: .folder(view.folder), configuration: configuration)
            return StorageFolderSession(view: view, inner: inner, analysis: center.analysis(of: view.root), center: center)
        case .largestFiles:
            return largestFiles(view, center: center)
        case .duplicates:
            return duplicates(view, center: center)
        }
    }

    // MARK: Lists

    /// The most files of the list.
    static let largestFileLimit = 500

    private func largestFiles(_ view: StorageView, center: StorageCenter) -> any LocationSession {
        let analysis = center.analysis(of: view.root)
        let fileSystem = app.services.fileSystem
        let scheduler = app.scheduler
        let path = view.folderPath
        return ComputedLocationSession(scheduler: scheduler, debounce: 0, observe: { [weak center] changed in
            center?.shownListsDidChange()
            // A running analysis changes several times a second; the list follows once a second.
            var last = -TimeInterval.infinity
            return [
                analysis.changes.add {
                    guard !analysis.isRunning || scheduler.now - last >= 1 else { return }
                    last = scheduler.now
                    changed()
                },
                ObserverToken { [weak center] in center?.shownListsDidChange() },
            ]
        }, compute: {
            let limit = Self.largestFileLimit
            let found = await analysis.read { ($0.largestFiles(in: path, limit: limit), $0.summary(of: path)?.allocatedSize ?? 0) }
            guard let (entries, total) = found else { return LocationSnapshot() }
            let values = Dictionary(entries.map { ($0.path, $0.allocatedSize) }, uniquingKeysWith: { first, _ in first })
            var items = await Self.items(at: entries.map(\.path), fileSystem: fileSystem)
            for index in items.indices {
                items[index].setStorage(size: values[items[index].url.modelPath], total: total)
            }
            return LocationSnapshot(items: items)
        })
    }

    private func duplicates(_ view: StorageView, center: StorageCenter) -> any LocationSession {
        let search = center.duplicates(in: view.folder)
        let fileSystem = app.services.fileSystem
        var known: [String: FileItem] = [:]
        return ComputedLocationSession(scheduler: app.scheduler, debounce: 0, observe: { [weak center] changed in
            center?.shownListsDidChange()
            return [search.changes.add { changed() }, ObserverToken { [weak center] in center?.shownListsDidChange() }]
        }, onReload: { known = [:] }, compute: { [weak app] in
            let groups = search.groups
            let unread = groups.flatMap(\.files).map(\.path).filter { known[$0] == nil }
            for item in await Self.items(at: unread, fileSystem: fileSystem) { known[item.url.modelPath] = item }
            guard let app else { return LocationSnapshot() }
            let sizes = SizeFormatter(units: app.settings[AppSettings.Keys.viewSizeUnits], locale: LocalizationOverride.formattingLocale)
            var items: [FileItem] = []
            for (rank, group) in groups.enumerated() {
                let each = sizes.string(fromByteCount: group.fileSize), gain = sizes.string(fromByteCount: group.reclaimableSize)
                let label = RankedLabel(rank: rank, id: group.id, label: loc("storage.duplicates.group \(each) \(gain)"))
                for file in group.files {
                    guard var item = known[file.path] else { continue }
                    item.extra[.duplicateGroup] = label.value
                    item.extra[.duplicateStatus] = .string(search.isMarked(item.id) ? loc("storage.duplicates.goes") : loc("storage.duplicates.stays"))
                    items.append(item)
                }
            }
            return LocationSnapshot(items: items)
        })
    }

    /// Reads the items at `paths` in order; vanished ones are left out.
    private nonisolated static func items(at paths: [String], fileSystem: any FileSystemAccess) async -> [FileItem] {
        guard !paths.isEmpty else { return [] }
        let chunk = max(1, (paths.count + 7) / 8)
        return await withTaskGroup(of: (Int, [FileItem]).self) { group in
            for start in stride(from: 0, to: paths.count, by: chunk) {
                let part = paths[start..<min(start + chunk, paths.count)]
                group.addTask {
                    var items: [FileItem] = []
                    for path in part {
                        guard !Task.isCancelled else { break }
                        if let item = try? await fileSystem.item(at: URL(filePath: path)) { items.append(item) }
                    }
                    return (start, items)
                }
            }
            var parts: [(Int, [FileItem])] = []
            for await part in group { parts.append(part) }
            return parts.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }
}

extension FileItem {
    /// Stores the measured size and the share of the folder shown.
    nonisolated mutating func setStorage(size: Int64?, total: Int64) {
        extra[.storageSize] = size.map(PropertyValue.size)
        extra[.storageShare] = size.flatMap { total > 0 ? .number(min(1, Double($0) / Double(total))) : nil }
    }
}

/// The contents of a folder inside an analysis: the live listing of the folder, every item with
/// its measured size and share. The sizes follow the analysis while it runs.
final class StorageFolderSession: LocationSession {
    private let view: StorageView
    private let inner: any LocationSession
    private let analysis: StorageAnalysis
    private weak var center: StorageCenter?
    private var handler: ((LocationEvent) -> Void)?
    private var token: ObserverToken?
    private var items: [ItemID: FileItem] = [:]
    private var sizes: [String: Int64] = [:]
    private var total: Int64 = 0
    private var isStopped = false
    private var readTask: Task<Void, Never>?
    private var needsRead = false

    /// The shortest time between two updates while the analysis runs.
    static let updateInterval: Duration = .milliseconds(400)

    init(view: StorageView, inner: any LocationSession, analysis: StorageAnalysis, center: StorageCenter) {
        self.view = view
        self.inner = inner
        self.analysis = analysis
        self.center = center
    }

    func start(_ handler: @escaping (LocationEvent) -> Void) {
        self.handler = handler
        center?.shownListsDidChange()
        token = analysis.changes.add { [weak self] in self?.sizesDidChange() }
        inner.start { [weak self] event in self?.forward(event) }
        sizesDidChange()
    }

    func stop() {
        isStopped = true
        token = nil
        readTask?.cancel()
        inner.stop()
        handler = nil
        center?.shownListsDidChange()
    }

    func stopLoading() { inner.stopLoading() }

    func reload(invalidatingCaches: Bool) {
        inner.reload(invalidatingCaches: invalidatingCaches)
        analysis.foldersDidChange([view.folderPath])
    }

    func setActivity(_ activity: LocationActivity) { inner.setActivity(activity) }

    // MARK: Events

    private func forward(_ event: LocationEvent) {
        guard !isStopped else { return }
        switch event {
        case .batch(var batch):
            batch.items = batch.items.map(remember)
            handler?(.batch(batch))
        case .changes(var changes):
            changes.added = changes.added.map(remember)
            changes.updated = changes.updated.map(remember)
            for id in changes.removed { items[id] = nil }
            handler?(.changes(changes))
        case .reset(let list, let isCatchUp):
            items = [:]
            handler?(.reset(list.map(remember), isCatchUp: isCatchUp))
        case .identity(.moved(let location)):
            // A renamed folder stays in the analysis; its new name is read with its parent.
            guard let url = location.folderURL, Location.path(url.modelPath, isInside: view.rootPath) else {
                handler?(.identity(.deleted))
                return
            }
            handler?(.identity(.moved(to: .storage(view.showing(url)))))
        case .sections, .status, .progress, .identity, .failed:
            handler?(event)
        }
    }

    private func remember(_ item: FileItem) -> FileItem {
        let measured = measured(item)
        items[measured.id] = measured
        return measured
    }

    private func measured(_ item: FileItem) -> FileItem {
        var item = item
        let size: Int64? = switch item.kind {
        case .folder, .package: sizes[item.name]
        case .volume: nil
        default: item.allocatedSize ?? item.size
        }
        item.setStorage(size: size, total: total)
        return item
    }

    // MARK: Sizes

    private func sizesDidChange() {
        guard !isStopped else { return }
        needsRead = true
        guard readTask == nil else { return }
        readTask = Task { [weak self] in
            while let self, self.needsRead, !self.isStopped {
                self.needsRead = false
                await self.readSizes()
                if self.analysis.isRunning { try? await Task.sleep(for: Self.updateInterval) }
            }
            self?.readTask = nil
        }
    }

    private func readSizes() async {
        let path = view.folderPath
        guard let (sizes, total) = await analysis.read({ ($0.folderSizes(in: path), $0.summary(of: path)?.allocatedSize ?? 0) }), !isStopped,
              sizes != self.sizes || total != self.total else { return }
        self.sizes = sizes
        self.total = total
        var updated: [FileItem] = []
        for (id, item) in items {
            let measured = measured(item)
            guard measured.extra != item.extra else { continue }
            items[id] = measured
            updated.append(measured)
        }
        if !updated.isEmpty { handler?(.changes(LocationChangeSet(updated: updated))) }
    }
}
