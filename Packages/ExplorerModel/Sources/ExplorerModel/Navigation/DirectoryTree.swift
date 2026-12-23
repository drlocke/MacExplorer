import ExplorerCore
import ExplorerFileSystem
import Foundation

/// A node of a ``DirectoryTree``: a file-system folder or a folder inside an archive.
public nonisolated enum DirectoryTreeKey: Hashable, Sendable {
    /// A folder (also volume roots, symbolic links to folders).
    case folder(String)
    /// A folder inside an archive (`inner` "" is the archive root).
    case archive(String, inner: String)

    /// The key of a folder URL.
    public static func folder(_ url: URL) -> DirectoryTreeKey { .folder(url.modelPath) }

    /// The location the key shows.
    public var location: Location {
        switch self {
        case .folder(let path): .folderLocation(URL(filePath: path, directoryHint: .isDirectory))
        case .archive(let path, let inner): .archive(archiveURL: URL(filePath: path), innerPath: inner)
        }
    }

    /// The folder URL of a folder key.
    public var folderURL: URL? {
        if case .folder(let path) = self { return URL(filePath: path, directoryHint: .isDirectory) }
        return nil
    }
}

/// One child of a ``DirectoryTree`` node.
public nonisolated struct DirectoryTreeEntry: Hashable, Sendable, Identifiable {
    /// The child's key (its children are listed under it).
    public var key: DirectoryTreeKey
    /// The child item.
    public var item: FileItem
    /// Whether the child can be expanded (archives are expandable; symbolic links follow their
    /// target; packages never).
    public var isExpandable: Bool

    /// An entry.
    public init(key: DirectoryTreeKey, item: FileItem, isExpandable: Bool) {
        self.key = key
        self.item = item
        self.isExpandable = isExpandable
    }

    public var id: DirectoryTreeKey { key }
}

/// The loading state of a node's children (VIEWS-G233).
public nonisolated enum DirectoryTreeChildState: Hashable, Sendable {
    /// Not listed yet.
    case notLoaded
    /// Listing; after 150 ms the "Loading…" row is shown (`showsPlaceholder`).
    case loading(showsPlaceholder: Bool)
    /// Listed.
    case loaded
    /// The folder cannot be read: one row "You don’t have permission to see its contents."
    case accessDenied
    /// Listing failed with a message.
    case failed(String)
    /// The folder is only in the cloud and nobody asked to open it: it was not listed, and
    /// expanding it by hand loads its listing (DEV-067).
    case cloudOnly
}

/// What changed in a ``DirectoryTree``.
public nonisolated enum DirectoryTreeChange: Hashable, Sendable {
    /// The children of a node changed; `renamed` pairs a disappeared child with the child that
    /// replaced it (a rename keeps the selection, PANE-037).
    case children(DirectoryTreeKey, renamed: [DirectoryTreeRename])
    /// The loading state of a node changed.
    case state(DirectoryTreeKey)
    /// Subfolder probes finished (disclosure triangles).
    case probes([DirectoryTreeKey])
}

/// A child that was renamed in place.
public nonisolated struct DirectoryTreeRename: Hashable, Sendable {
    /// The old key.
    public var from: DirectoryTreeKey
    /// The new key.
    public var to: DirectoryTreeKey
}

/// What a tree lists.
public nonisolated struct DirectoryTreeOptions: Hashable, Sendable {
    /// Folders only (the navigation pane) or every item (inline expansion in Details).
    public var foldersOnly: Bool
    /// Archives are expandable nodes (`navigation.pane.archivesAsFolders`).
    public var includesArchives: Bool
    /// Hidden items are listed (`view.showHiddenItems`).
    public var showsHiddenItems: Bool
    /// Protected system items stay hidden (`view.hideProtectedSystemFiles`).
    public var hidesProtectedSystemFiles: Bool
    /// macOS metadata inside archives stays hidden (`files.archives.hideMacMetadata`).
    public var hidesArchiveMacMetadata: Bool
    /// At most this many folder watchers are open (VIEWS-G233); collapsed folders close first.
    public var watchLimit: Int
    /// Network folders without change events are listed again this often while expanded
    /// (PANE-037: 10 s).
    public var networkPollInterval: TimeInterval
    /// The "Loading…" row appears after this delay (VIEWS-G233: 150 ms).
    public var loadingPlaceholderDelay: TimeInterval
    /// Concurrent subfolder probes.
    public var probeConcurrency: Int

    /// Options; the defaults are the navigation pane's.
    public init(foldersOnly: Bool = true, includesArchives: Bool = true, showsHiddenItems: Bool = false, hidesProtectedSystemFiles: Bool = true,
                hidesArchiveMacMetadata: Bool = true, watchLimit: Int = 64, networkPollInterval: TimeInterval = 10,
                loadingPlaceholderDelay: TimeInterval = 0.15, probeConcurrency: Int = 4) {
        self.foldersOnly = foldersOnly
        self.includesArchives = includesArchives
        self.showsHiddenItems = showsHiddenItems
        self.hidesProtectedSystemFiles = hidesProtectedSystemFiles
        self.hidesArchiveMacMetadata = hidesArchiveMacMetadata
        self.watchLimit = watchLimit
        self.networkPollInterval = networkPollInterval
        self.loadingPlaceholderDelay = loadingPlaceholderDelay
        self.probeConcurrency = probeConcurrency
    }
}

/// The result of a recursive expansion (PANE-023, VIEWS-G232).
public nonisolated struct DirectoryTreeExpansion: Hashable, Sendable {
    /// The nodes expanded, parents before children (the view expands its rows in this order).
    public var expanded: [DirectoryTreeKey]
    /// The number of rows the expansion revealed.
    public var rowCount: Int
    /// The row limit stopped the expansion ("Continue expanding?"); expanding again continues.
    public var reachedLimit: Bool
    /// The expansion was cancelled (⎋).
    public var wasCancelled: Bool

    /// "Expanded 10,000 items. Press ⌥→ again to continue." (VIEWS-G232).
    public var limitMessage: String? {
        guard reachedLimit else { return nil }
        let count = rowCount.formatted(.number.locale(LocalizationOverride.formattingLocale))
        return loc("tree.expandLimit.message \(count)")
    }
}

/// The lazily loaded hierarchy of folders under any number of roots (PANE-018, PANE-037,
/// VIEWS-G232, VIEWS-G233), shared by the navigation tree and the inline expansion of Details.
///
/// - Children load on ``expand(_:loadsCloudOnly:)`` off the main actor (listing, filtering, natural sorting),
///   show a "Loading…" state after 150 ms and an access-denied state for unreadable folders.
/// - Expanded folders are watched (at most ``DirectoryTreeOptions/watchLimit`` watchers; the
///   oldest collapsed folders are released first); network folders are polled every 10 s while
///   the tree is active. Changes re-list the folder and report renames.
/// - A folder that is only in the cloud is listed only when the user expands it
///   (``expand(_:loadsCloudOnly:)``); probes, restored expansions, refreshes and the levels below
///   a recursive expansion leave it in the cloud and keep its triangle (DEV-067).
/// - ``probe(_:)`` finds out whether rows have subfolders (the disclosure triangles).
/// - ``expandRecursively(from:rowLimit:depthLimit:)`` expands breadth-first within limits,
///   skipping packages, symbolic links and other volumes.
/// - Automounter trigger points (``AutomountTriggers``: `/home`, `/net`, `autofs` mounts) are
///   never probed, listed or watched: they are folders without subfolders here, so a directory
///   service that does not answer cannot block the volume's listings.
public final class DirectoryTree {
    private final class NodeState {
        var children: [DirectoryTreeEntry]?
        var state: DirectoryTreeChildState = .notLoaded
        var isExpanded = false
        var lastUse = 0
        var watch: ObserverToken?
        var listTask: Task<Void, Never>?
        var placeholderWork: ScheduledWork?
        var relistWork: ScheduledWork?
        var generation = 0
    }

    /// The options; changing them filters the loaded folders again.
    public var options: DirectoryTreeOptions {
        didSet {
            guard options != oldValue else { return }
            reloadAll()
        }
    }

    private let lister: any FolderListing
    private let watcher: any FolderWatching
    private let subfolders: (any SubfolderProbing)?
    private let archives: ArchiveTreeCache?
    private let scheduler: any ModelScheduling
    private let usesPolling: (URL) -> Bool
    private let automountTriggers: AutomountTriggers
    private var nodes: [DirectoryTreeKey: NodeState] = [:]
    private var probes: [DirectoryTreeKey: Bool] = [:]
    private var probeQueue: [DirectoryTreeKey] = []
    private var runningProbes = 0
    private var clock = 0
    private var pollTimer: RepeatingTimer?
    /// Whether network folders may be polled (their window or tab is visible, TABS-G12).
    private var isPollingAllowed = true
    private var isActive = true
    private let observers = ObserverList<DirectoryTreeChange>()

    /// A tree.
    ///
    /// - Parameters:
    ///   - lister: lists folders.
    ///   - watcher: watches expanded folders.
    ///   - subfolders: the subfolder probe (`nil`: the first listing batch decides).
    ///   - archives: archive trees (`nil`: archives are leaves).
    ///   - scheduler: timers.
    ///   - options: what is listed.
    ///   - usesPolling: whether a folder is on a volume without change events (network).
    ///   - automountTriggers: the automounter trigger points that are never touched.
    public init(lister: any FolderListing, watcher: any FolderWatching, subfolders: (any SubfolderProbing)?, archives: ArchiveTreeCache?,
                scheduler: any ModelScheduling, options: DirectoryTreeOptions = DirectoryTreeOptions(), usesPolling: @escaping (URL) -> Bool = { _ in false },
                automountTriggers: AutomountTriggers = AutomountTriggers()) {
        self.lister = lister
        self.watcher = watcher
        self.subfolders = subfolders
        self.archives = archives
        self.scheduler = scheduler
        self.options = options
        self.usesPolling = usesPolling
        self.automountTriggers = automountTriggers
    }

    /// Observes changes.
    public func addObserver(_ handler: @escaping (DirectoryTreeChange) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    // MARK: Reading

    /// The loaded children of a node (`[]` while not loaded).
    public func children(of key: DirectoryTreeKey) -> [DirectoryTreeEntry] { nodes[key]?.children ?? [] }

    /// Whether the children of a node are loaded.
    public func isLoaded(_ key: DirectoryTreeKey) -> Bool { nodes[key]?.children != nil }

    /// The loading state of a node's children.
    public func state(of key: DirectoryTreeKey) -> DirectoryTreeChildState { nodes[key]?.state ?? .notLoaded }

    /// Whether a node is expanded.
    public func isExpanded(_ key: DirectoryTreeKey) -> Bool { nodes[key]?.isExpanded ?? false }

    /// Whether a node has children: known after loading or probing; `nil` while unknown (a
    /// provisional triangle may disappear later).
    public func hasChildren(_ key: DirectoryTreeKey) -> Bool? {
        if let children = nodes[key]?.children { return !children.isEmpty || nodes[key]?.state == .accessDenied }
        return probes[key]
    }

    /// The number of open folder watchers (tests, diagnostics).
    public var watcherCount: Int { nodes.values.filter { $0.watch != nil }.count }

    /// "Loading…" / „Wird geladen …“ (the placeholder row).
    public nonisolated static var loadingText: String { loc("tree.loading") }
    /// "You don’t have permission to see its contents." (the access-denied row).
    public nonisolated static var accessDeniedText: String { loc("tree.accessDenied") }
    /// "This folder isn’t available." (the error row of a folder that failed to list, VIEWS-G233).
    public nonisolated static var unavailableText: String { loc("tree.unavailable") }

    // MARK: Expanding

    /// Expands a node: lists its children (again when they were dropped) and watches it.
    /// `loadsCloudOnly` says that the user expanded it: the listing of a folder that is only in
    /// the cloud is loaded for that, never for a restored or revealed expansion (DEV-067).
    public func expand(_ key: DirectoryTreeKey, loadsCloudOnly: Bool = false) {
        let node = state(for: key)
        clock += 1
        node.lastUse = clock
        node.isExpanded = true
        if node.children == nil, node.listTask == nil { list(key, loadsCloudOnly: loadsCloudOnly) }
        if node.watch == nil { startWatching(key) }
        enforceWatchLimit()
        updatePolling()
    }

    /// Collapses a node (its watcher stays until the limit needs it).
    public func collapse(_ key: DirectoryTreeKey) {
        guard let node = nodes[key] else { return }
        node.isExpanded = false
        clock += 1
        node.lastUse = clock
        updatePolling()
    }

    /// Lists an expanded node's children again (Refresh).
    public func reload(_ key: DirectoryTreeKey) {
        guard nodes[key] != nil else { return }
        list(key)
    }

    /// Lists every loaded node again (⌘R re-lists the expanded nodes of the tree, PANE-037).
    public func reloadAll() {
        probes.removeAll()
        for (key, node) in nodes where node.children != nil || node.listTask != nil {
            if node.isExpanded { list(key) } else { drop(key) }
        }
    }

    /// Waits until the children of a node are loaded (reveal, recursive expansion, tests).
    public func waitUntilLoaded(_ key: DirectoryTreeKey) async {
        while let task = nodes[key]?.listTask { await task.value }
    }

    /// Like ``waitUntilLoaded(_:)``, but returns as soon as the calling task is cancelled (⎋
    /// during a recursive expansion stops at once even while a slow listing is running,
    /// VIEWS-G232); the listing itself continues and fills the node.
    func waitUntilLoadedOrCancelled(_ key: DirectoryTreeKey) async {
        while !Task.isCancelled, let task = nodes[key]?.listTask {
            let wait = CancellableWait()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    wait.install(continuation)
                    Task {
                        await task.value
                        wait.resume()
                    }
                }
            } onCancel: {
                wait.resume()
            }
        }
    }

    /// Activates or deactivates the tree (the navigation pane hides): watchers and polling stop
    /// while inactive; the next expansion re-lists.
    public func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            for (key, node) in nodes where node.isExpanded {
                startWatching(key)
                list(key)
            }
        } else {
            for node in nodes.values {
                node.watch?.cancel()
                node.watch = nil
            }
        }
        updatePolling()
    }

    /// Releases the cached children of collapsed nodes (critical memory pressure, VIEWS-G284):
    /// they are listed again when expanded; expanded nodes keep their children and watchers.
    /// Returns the number of released nodes.
    @discardableResult
    public func releaseCollapsedNodes() -> Int {
        let collapsed = nodes.filter { !$0.value.isExpanded && ($0.value.children != nil || $0.value.watch != nil) }.map(\.key)
        for key in collapsed { drop(key) }
        return collapsed.count
    }

    /// The number of nodes whose children are cached (diagnostics and tests).
    public var cachedNodeCount: Int { nodes.values.filter { $0.children != nil }.count }

    /// Releases everything (the window closed).
    public func tearDown() {
        for node in nodes.values {
            node.watch?.cancel()
            node.listTask?.cancel()
            node.placeholderWork?.cancel()
            node.relistWork?.cancel()
        }
        nodes.removeAll()
        pollTimer?.stop()
        pollTimer = nil
    }

    private func state(for key: DirectoryTreeKey) -> NodeState {
        if let node = nodes[key] { return node }
        let node = NodeState()
        nodes[key] = node
        return node
    }

    private func drop(_ key: DirectoryTreeKey) {
        guard let node = nodes[key] else { return }
        node.listTask?.cancel()
        node.placeholderWork?.cancel()
        node.watch?.cancel()
        nodes[key] = nil
    }

    // MARK: Listing

    private func list(_ key: DirectoryTreeKey, loadsCloudOnly: Bool = false) {
        let node = state(for: key)
        node.generation += 1
        let generation = node.generation
        node.listTask?.cancel()
        let wasLoaded = node.children != nil
        if !wasLoaded {
            node.state = .loading(showsPlaceholder: false)
            observers.send(.state(key))
            node.placeholderWork?.cancel()
            node.placeholderWork = scheduler.schedule(after: options.loadingPlaceholderDelay) { [weak self, weak node] in
                guard let self, let node, node.generation == generation, case .loading(false) = node.state else { return }
                node.state = .loading(showsPlaceholder: true)
                self.observers.send(.state(key))
            }
        }
        let options = options
        let lister = lister
        let archives = archives
        let triggers = automountTriggers
        let signpost = ModelSignposts.begin(.expandFolder, wasLoaded ? "relist" : "expand")
        node.listTask = Task { [weak self, weak node] in
            let result = await Self.load(key, options: options, lister: lister, archives: archives, triggers: triggers, loadsCloudOnly: loadsCloudOnly)
            if case .children(let entries) = result { ModelSignposts.end(signpost, "\(entries.count) children") } else { ModelSignposts.end(signpost, "failed") }
            guard let self, let node, node.generation == generation else { return }
            node.listTask = nil
            node.placeholderWork?.cancel()
            self.apply(result, to: key, node: node)
        }
    }

    private enum LoadResult {
        case children([DirectoryTreeEntry])
        case denied
        case failed(String)
        /// The folder is only in the cloud and was not expanded by the user.
        case cloudOnly
        /// The node is an automounter trigger: it has no children here and is not watched.
        case automountTrigger
    }

    private func apply(_ result: LoadResult, to key: DirectoryTreeKey, node: NodeState) {
        switch result {
        case .children(let entries):
            let old = node.children
            node.children = entries
            node.state = .loaded
            let renames = old.map { Self.renames(from: $0, to: entries) } ?? []
            for rename in renames {
                if let moved = nodes.removeValue(forKey: rename.from) { nodes[rename.to] = moved }
            }
            if let old {
                let remaining = Set(entries.map(\.key))
                for gone in old.map(\.key) where !remaining.contains(gone) && !renames.contains(where: { $0.from == gone }) {
                    dropSubtree(gone)
                }
            }
            observers.send(.children(key, renamed: renames))
        case .denied:
            node.children = []
            node.state = .accessDenied
            observers.send(.children(key, renamed: []))
        case .failed(let message):
            node.children = []
            node.state = .failed(message)
            observers.send(.children(key, renamed: []))
        case .cloudOnly:
            // Without children the next expansion lists the folder; the triangle stays.
            node.children = nil
            node.state = .cloudOnly
            probes[key] = true
            observers.send(.children(key, renamed: []))
        case .automountTrigger:
            node.watch?.cancel()
            node.watch = nil
            node.children = []
            node.state = .loaded
            probes[key] = false
            observers.send(.children(key, renamed: []))
        }
    }

    private func dropSubtree(_ key: DirectoryTreeKey) {
        let prefix: String
        switch key {
        case .folder(let path): prefix = path + "/"
        case .archive(let path, let inner): prefix = path + "#" + inner + "/"
        }
        for candidate in nodes.keys {
            let text: String
            switch candidate {
            case .folder(let path): text = path + "/"
            case .archive(let path, let inner): text = path + "#" + inner + "/"
            }
            if candidate == key || text.hasPrefix(prefix) { drop(candidate) }
        }
        probes[key] = nil
    }

    /// A single removed child replaced by a single added child of the same kind is a rename.
    nonisolated static func renames(from old: [DirectoryTreeEntry], to new: [DirectoryTreeEntry]) -> [DirectoryTreeRename] {
        let oldKeys = Set(old.map(\.key))
        let newKeys = Set(new.map(\.key))
        let removed = old.filter { !newKeys.contains($0.key) }
        let added = new.filter { !oldKeys.contains($0.key) }
        guard removed.count == 1, added.count == 1, removed[0].item.kind == added[0].item.kind else { return [] }
        return [DirectoryTreeRename(from: removed[0].key, to: added[0].key)]
    }

    private nonisolated static func load(_ key: DirectoryTreeKey, options: DirectoryTreeOptions, lister: any FolderListing,
                                         archives: ArchiveTreeCache?, triggers: AutomountTriggers, loadsCloudOnly: Bool = false) async -> LoadResult {
        switch key {
        case .folder(let path):
            let mountTable = triggers.snapshot()
            guard !mountTable.contains(path) else { return .automountTrigger }
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            var items: [FileItem] = []
            do {
                let listing = ListingOptions(includesHiddenItems: options.showsHiddenItems, loadsCloudOnlyFolder: loadsCloudOnly)
                for try await batch in lister.list(folder, options: listing) { items += batch.items }
            } catch {
                let kind = error.asExplorerError.kind
                if case .accessDenied = kind { return .denied }
                if case .privacyDenied = kind { return .denied }
                if kind == .notDownloaded, !loadsCloudOnly { return .cloudOnly }
                return .failed(error.asExplorerError.message)
            }
            if Task.isCancelled { return .children([]) }
            return .children(entries(for: items, options: options).map { entry in
                // A trigger below the folder (`/home` in `/`) shows no disclosure triangle.
                guard entry.isExpandable, case .folder(let childPath) = entry.key, mountTable.contains(childPath) else { return entry }
                var leaf = entry
                leaf.isExpandable = false
                return leaf
            })
        case .archive(let path, let inner):
            guard let archives else { return .children([]) }
            do {
                let tree = try await archives.tree(of: URL(filePath: path))
                let items = tree.items(in: inner, hidesMacMetadata: options.hidesArchiveMacMetadata) ?? []
                let entries = items.filter { !options.foldersOnly || $0.kind == .archiveFolder }.map { item in
                    let childInner = item.archivePath ?? (inner.isEmpty ? item.name : inner + "/" + item.name)
                    let hasFolders = tree.node(at: childInner)?.children.contains { tree.isFolder($0) } ?? false
                    return DirectoryTreeEntry(key: .archive(path, inner: childInner), item: item, isExpandable: item.kind == .archiveFolder && hasFolders)
                }
                return .children(sorted(entries))
            } catch {
                return .failed(error.asExplorerError.message)
            }
        }
    }

    /// The listed children of a folder: filtered (folders only, packages never, archives while
    /// enabled, hidden and protected items per the settings) and in natural name order.
    public nonisolated static func entries(for items: [FileItem], options: DirectoryTreeOptions) -> [DirectoryTreeEntry] {
        var result: [DirectoryTreeEntry] = []
        result.reserveCapacity(items.count)
        for item in items {
            if !options.showsHiddenItems, item.isHiddenByFlagOrName { continue }
            if options.hidesProtectedSystemFiles, item.flags.contains(.system), !options.showsHiddenItems { continue }
            let isArchive = options.includesArchives && item.kind == .file && ArchiveFormat(fileName: item.name) != nil
            let isFolder = item.kind == .folder || item.kind == .volume || (item.kind == .symlink && item.flags.contains(.linkTargetIsDirectory))
            if options.foldersOnly, !isFolder, !isArchive { continue }
            let key: DirectoryTreeKey = isArchive ? .archive(item.url.modelPath, inner: "") : .folder(item.url)
            result.append(DirectoryTreeEntry(key: key, item: item, isExpandable: isFolder || isArchive))
        }
        return sorted(result)
    }

    private nonisolated static func sorted(_ entries: [DirectoryTreeEntry]) -> [DirectoryTreeEntry] {
        let compare = NaturalCompare(numeric: true)
        let keyed = entries.map { (compare.sortKey(for: $0.item.displayName), $0) }
        return keyed.sorted { compare.compare($0.0, $1.0) == .orderedAscending }.map(\.1)
    }

    // MARK: Watching and polling

    private func startWatching(_ key: DirectoryTreeKey) {
        guard isActive, let node = nodes[key], node.watch == nil else { return }
        switch key {
        case .folder(let path):
            // Triggers are never watched (other autofs mounts are found when the node lists).
            guard !AutomountTriggers.isStandardTrigger(path) else { return }
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            node.watch = .watchingContents(of: folder, watcher: watcher) { [weak self] changes in
                guard !changes.isEmpty else { return }
                self?.scheduleRelist(key)
            }
        case .archive(let path, _):
            let archive = URL(filePath: path)
            node.watch = ArchiveLocationProvider.watchArchive(archive, watcher: watcher) { [weak self] in
                self?.archives?.invalidate(archive)
                self?.scheduleRelist(key)
            }
        }
    }

    private func scheduleRelist(_ key: DirectoryTreeKey) {
        guard let node = nodes[key] else { return }
        probes[key] = nil
        node.relistWork?.cancel()
        node.relistWork = scheduler.schedule(after: 0.1) { [weak self] in
            guard let self, let node = self.nodes[key] else { return }
            node.relistWork = nil
            if node.isExpanded { self.list(key) } else { self.drop(key) }
        }
    }

    private func enforceWatchLimit() {
        let watched = nodes.filter { $0.value.watch != nil }
        guard watched.count > options.watchLimit else { return }
        let order = watched.sorted { lhs, rhs in
            if lhs.value.isExpanded != rhs.value.isExpanded { return !lhs.value.isExpanded }
            return lhs.value.lastUse < rhs.value.lastUse
        }
        for (key, node) in order.prefix(watched.count - options.watchLimit) {
            node.watch?.cancel()
            node.watch = nil
            if !node.isExpanded { drop(key) }
        }
    }

    /// Allows or suspends the polling of expanded network folders: an occluded or minimized
    /// window, or a tab that is not in the foreground, polls nothing (TABS-G12: no timer fires
    /// while every window is occluded). Expanded folders are listed again when it resumes.
    public func setPollingAllowed(_ allowed: Bool) {
        guard allowed != isPollingAllowed else { return }
        isPollingAllowed = allowed
        updatePolling()
        if allowed, isActive { poll() }
    }

    private func updatePolling() {
        let polled = isActive && isPollingAllowed && nodes.contains { key, node in
            guard node.isExpanded, case .folder(let path) = key else { return false }
            return usesPolling(URL(filePath: path, directoryHint: .isDirectory))
        }
        guard polled else {
            pollTimer?.stop()
            return
        }
        if pollTimer == nil {
            pollTimer = RepeatingTimer(scheduler: scheduler, interval: options.networkPollInterval) { [weak self] in self?.poll() }
        }
        pollTimer?.start()
    }

    private func poll() {
        for (key, node) in nodes where node.isExpanded && node.listTask == nil {
            guard case .folder(let path) = key, usesPolling(URL(filePath: path, directoryHint: .isDirectory)) else { continue }
            list(key)
        }
    }

    // MARK: Probing

    /// Finds out whether nodes have children (visible rows ask; results arrive as
    /// ``DirectoryTreeChange/probes(_:)``).
    public func probe(_ keys: [DirectoryTreeKey]) {
        for key in keys where probes[key] == nil && nodes[key]?.children == nil && !probeQueue.contains(key) {
            probeQueue.append(key)
        }
        startProbes()
    }

    private func startProbes() {
        while runningProbes < options.probeConcurrency, !probeQueue.isEmpty {
            let key = probeQueue.removeFirst()
            runningProbes += 1
            let options = options
            let lister = lister
            let subfolders = subfolders
            let archives = archives
            let triggers = automountTriggers
            Task { [weak self] in
                let result = await Self.probeResult(key, options: options, lister: lister, subfolders: subfolders, archives: archives, triggers: triggers)
                guard let self else { return }
                self.runningProbes -= 1
                self.probes[key] = result
                self.observers.send(.probes([key]))
                self.startProbes()
            }
        }
    }

    private nonisolated static func probeResult(_ key: DirectoryTreeKey, options: DirectoryTreeOptions, lister: any FolderListing,
                                                subfolders: (any SubfolderProbing)?, archives: ArchiveTreeCache?, triggers: AutomountTriggers) async -> Bool {
        switch key {
        case .folder(let path):
            // Opening a trigger can block its volume's listing lane for good.
            guard !triggers.contains(path) else { return false }
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            // The bounded metadata-lane probe answers first; only a folder without subfolders
            // is listed when archives count as folders (an archive inside gives it a triangle).
            if options.foldersOnly, let subfolders,
               let answer = await subfolders.hasSubfolders(folder, showsHiddenItems: options.showsHiddenItems),
               answer || !options.includesArchives {
                return answer
            }
            do {
                for try await batch in lister.list(folder, options: ListingOptions(includesHiddenItems: options.showsHiddenItems, firstBatchSize: 200)) {
                    if !entries(for: batch.items, options: options).isEmpty { return true }
                }
            } catch {
                // The triangle of a folder that is only in the cloud stays: expanding it by hand
                // loads its listing.
                return error.asExplorerError.kind == .notDownloaded
            }
            return false
        case .archive:
            if case .children(let children) = await load(key, options: options, lister: lister, archives: archives, triggers: triggers) { return !children.isEmpty }
            return false
        }
    }

    // MARK: Recursive expansion

    /// Expands a node and its descendants breadth-first (⌥→, keypad `*`): at most `rowLimit`
    /// new rows and `depthLimit` levels; packages, symbolic links, archives and folders on other
    /// volumes (mount points) are not expanded, nor are folders below the starting node that are
    /// only in the cloud (DEV-067). Cancelling the calling task stops within one
    /// listing. Only rows that become visible count; `rootIsNew` counts the children of the
    /// starting node too when its caller expanded it just before (it was collapsed).
    public func expandRecursively(from key: DirectoryTreeKey, rowLimit: Int = 10_000, depthLimit: Int = 16,
                                  rootIsNew: Bool = false) async -> DirectoryTreeExpansion {
        var result = DirectoryTreeExpansion(expanded: [], rowCount: 0, reachedLimit: false, wasCancelled: false)
        var level: [DirectoryTreeKey] = [key]
        var depth = 0
        while !level.isEmpty, depth < depthLimit {
            var next: [DirectoryTreeKey] = []
            for current in level {
                if Task.isCancelled {
                    result.wasCancelled = true
                    return result
                }
                // Only rows that become visible now count towards the limit, so ⌥→ on a
                // partly expanded tree continues where the last expansion stopped (VIEWS-G232).
                let wasExpanded = isExpanded(current) && !(rootIsNew && current == key)
                if !wasExpanded {
                    if !isExpanded(current) { expand(current, loadsCloudOnly: current == key) }
                    result.expanded.append(current)
                } else if current == key, state(of: current) == .cloudOnly {
                    expand(current, loadsCloudOnly: true)
                }
                await waitUntilLoadedOrCancelled(current)
                if Task.isCancelled {
                    result.wasCancelled = true
                    return result
                }
                let children = children(of: current)
                if !wasExpanded { result.rowCount += children.count }
                if result.rowCount >= rowLimit {
                    result.reachedLimit = true
                    return result
                }
                for child in children where child.isExpandable {
                    guard case .folder = child.key, child.item.kind != .symlink, !child.item.flags.contains(.mountPoint), child.item.kind != .volume,
                          !child.item.flags.contains(.dataless) else { continue }
                    next.append(child.key)
                }
            }
            level = next
            depth += 1
        }
        return result
    }
}

/// A continuation that is resumed once, by whichever comes first: the awaited work or the
/// cancellation of the waiting task.
nonisolated final class CancellableWait: @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var isResumed = false

    /// Installs the continuation; resumes it at once when the wait already ended.
    func install(_ continuation: CheckedContinuation<Void, Never>) {
        let resumeNow = lock.withLock {
            if isResumed { return true }
            self.continuation = continuation
            return false
        }
        if resumeNow { continuation.resume() }
    }

    /// Ends the wait (idempotent).
    func resume() {
        let pending: CheckedContinuation<Void, Never>? = lock.withLock {
            guard !isResumed else { return nil }
            isResumed = true
            defer { continuation = nil }
            return continuation
        }
        pending?.resume()
    }
}
