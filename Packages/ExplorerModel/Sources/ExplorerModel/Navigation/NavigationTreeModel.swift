import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// The navigation pane's tree of one window (PANE-002 … PANE-037, MAC-G020): the root rows in
/// the Windows 11 order or the one the user gave the sections (or the Windows 10 layout, Show All
/// Folders, headings style), the lazily loaded children of every node, the per-tab expansion, Expand to Open Folder, pin
/// insertion and reordering, drag expansion and live updates from the stores, volumes, cloud
/// roots, devices, the network browser and the watched folders.
///
/// The model is the data source of ChromeUI's `NavigationPaneViewController`: it reads
/// ``rootNodes`` and ``children(of:)``, calls ``expand(_:)``/``collapse(_:)`` from the outline
/// view, ``probe(_:)`` for visible rows, and reloads on ``NavigationTreeChange``s.
@Observable
public final class NavigationTreeModel {
    /// The root rows (with separators or headings).
    public private(set) var rootNodes: [NavigationNode] = []
    /// The sections in ``rootNodes``, top to bottom (PANE-169). Empty and hidden ones are missing.
    public private(set) var sectionSpans: [NavigationSectionSpan] = []
    /// The expanded nodes.
    public private(set) var expandedIDs: Set<String> = []
    /// Increments with every change.
    public private(set) var revision = 0

    /// The folder hierarchy behind the folder rows.
    @ObservationIgnored public let tree: DirectoryTree
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private weak var window: WindowModel?
    @ObservationIgnored private var nodes: [String: NavigationNode] = [:]
    @ObservationIgnored private var parents: [String: String] = [:]
    @ObservationIgnored private var childIDs: [String: [String]] = [:]
    @ObservationIgnored private var treeKeys: [String: DirectoryTreeKey] = [:]
    @ObservationIgnored private var nodesForTreeKey: [DirectoryTreeKey: Set<String>] = [:]
    @ObservationIgnored private var resolvedPins: [QuickAccessStore.ResolvedPin]?
    @ObservationIgnored private var frequentFolders: [RecentItemsStore.FrequentFolder] = []
    @ObservationIgnored private var shares: [String: [NetworkShare]] = [:]
    @ObservationIgnored private var networkToken: ObserverToken?
    @ObservationIgnored private var tokens: [ObserverToken] = []
    @ObservationIgnored private var dragExpanded: [String] = []
    @ObservationIgnored private let observers = ObserverList<NavigationTreeChange>()
    @ObservationIgnored private let rebuildDebouncer: Debouncer
    @ObservationIgnored private var pinTask: Task<Void, Never>?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var pinsArea: (parentID: String?, start: Int)?
    /// The order that ``rootNodes`` shows.
    @ObservationIgnored private var shownOrder = NavigationSectionOrder.standard
    /// Sections that a reveal or a drag unfolded for now; the setting still has them folded.
    @ObservationIgnored private var unfoldedForNow: Set<NavigationSection> = []
    @ObservationIgnored private var shareTasks: [String: Task<Void, Never>] = [:]

    /// The identities of the fixed roots.
    public enum RootID {
        public static let home = "home"
        public static let gallery = "gallery"
        public static let quickAccess = "quickAccess"
        public static let thisMac = "thisMac"
        public static let systemRoot = "systemRoot"
        public static let network = "network"
        public static let libraries = "libraries"
        public static let tags = "tags"
        public static let allTags = "allTags"
        public static let trash = "trash"
        public static let desktop = "desktop"
        public static let systemSettings = "systemSettings"
    }

    /// A tree for a window (`nil`: expansion is not saved into a tab).
    public init(app: AppModel, window: WindowModel? = nil) {
        self.app = app
        self.window = window
        rebuildDebouncer = Debouncer(scheduler: app.scheduler, delay: 0.05)
        let usesPolling: (URL) -> Bool = { [weak app] url in app?.volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy ?? false }
        tree = DirectoryTree(lister: app.services.lister, watcher: app.services.watcher, subfolders: app.services.locations.subfolders,
                             archives: app.archiveTrees, scheduler: app.scheduler, options: Self.treeOptions(app.settings), usesPolling: usesPolling)
        rebuildRoots()
    }

    private static func treeOptions(_ settings: AppSettings) -> DirectoryTreeOptions {
        DirectoryTreeOptions(
            foldersOnly: true, includesArchives: settings[AppSettings.Keys.navigationPaneArchivesAsFolders],
            showsHiddenItems: settings[AppSettings.Keys.viewShowHiddenItems], hidesProtectedSystemFiles: settings[AppSettings.Keys.viewHideProtectedSystemFiles],
            hidesArchiveMacMetadata: settings[AppSettings.Keys.filesArchivesHideMacMetadata]
        )
    }

    // MARK: Lifecycle

    /// Starts live updates (the pane became visible); the first call resolves the pins.
    public func activate() {
        guard !isActive else { return }
        isActive = true
        tree.setActive(true)
        let stores = app.stores
        tokens = [
            .observing(stores.quickAccess.changes()) { [weak self] _ in self?.refreshPins() },
            .observing(stores.workspaces.changes(), skipsFirst: true) { [weak self] _ in self?.workspacesChanged() },
            app.servers.addObserver { [weak self] in self?.setNeedsRebuild() },
            .observing(stores.servers.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRebuild() },
            .observing(stores.libraries.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRebuild() },
            .observing(stores.tags.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRebuild() },
            .observing(stores.recentItems.changes(), skipsFirst: true) { [weak self] _ in self?.refreshFrequentFolders() },
            .observing(stores.networkLocations.changes(), skipsFirst: true) { [weak self] _ in self?.setNeedsRebuild() },
            app.addObserver { [weak self] event in self?.handle(event) },
            app.devices.addObserver { [weak self] event in
                switch event {
                case .devicesChanged, .mtpDevicesChanged: self?.setNeedsRebuild()
                default: break
                }
            },
            app.network.addObserver { [weak self] in self?.recomputeExpanded(kinds: [.network]) },
            app.trash.addObserver { [weak self] in self?.setNeedsRebuild() },
            tree.addObserver { [weak self] change in self?.treeChanged(change) },
        ]
        if app.settings[AppSettings.Keys.navigationPaneShowDevices] { app.devices.activate() }
        if app.settings[AppSettings.Keys.navigationPaneLayout] == .windows10 { refreshFrequentFolders() }
        rebuildRoots()
    }

    /// Stops live updates (the pane was hidden); expansion is kept.
    public func deactivate() {
        guard isActive else { return }
        isActive = false
        for token in tokens { token.cancel() }
        tokens = []
        networkToken?.cancel()
        networkToken = nil
        tree.setActive(false)
        pinTask?.cancel()
        rebuildDebouncer.cancel()
    }

    /// The window became visible or invisible: expanded network folders are polled only while
    /// it is visible (TABS-G12).
    func windowVisibilityChanged(isVisible: Bool) {
        tree.setPollingAllowed(isVisible)
    }

    /// Releases everything (the window closed).
    public func tearDown() {
        deactivate()
        tree.tearDown()
    }

    /// Observes changes.
    public func addObserver(_ handler: @escaping (NavigationTreeChange) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    private func send(_ change: NavigationTreeChange) {
        revision += 1
        observers.send(change)
    }

    private func handle(_ event: AppModelEvent) {
        switch event {
        case .settingsChanged(let keys):
            let options = Self.treeOptions(app.settings)
            if tree.options != options { tree.options = options }
            if keys.isEmpty || keys.contains(where: { $0.hasPrefix("navigation.") || $0.hasPrefix("privacy.") || $0.hasPrefix("view.") }) {
                if app.settings[AppSettings.Keys.navigationPaneShowDevices] { app.devices.activate() }
                if keys.contains(AppSettings.Keys.navigationPaneLayout.name) || keys.contains(AppSettings.Keys.navigationHomeFrequentFolderLimit.name) {
                    refreshFrequentFolders()
                }
                // The order of the sections alone needs no new rows: it applies at once.
                if keys != [AppSettings.Keys.navigationPaneSectionOrder.name] { setNeedsRebuild() }
            }
            if app.navigationSectionOrder.sections != shownOrder.sections { rebuildRoots() }
            syncSectionFolds()
        case .volumesChanged, .cloudRootsChanged:
            setNeedsRebuild()
        case .volume, .didBecomeActive, .fullDiskAccessChanged, .memoryPressure, .historyCleared:
            break
        }
    }

    private func setNeedsRebuild() {
        rebuildDebouncer.call { [weak self] in
            self?.rebuildRoots()
            self?.recomputeExpanded(kinds: nil)
        }
    }

    private func refreshPins() {
        pinTask?.cancel()
        let store = app.stores.quickAccess
        pinTask = Task { [weak self] in
            let pins = await store.resolvedPins()
            guard let self, !Task.isCancelled else { return }
            self.resolvedPins = pins
            self.rebuildRoots()
            self.recomputeExpanded(kinds: [.quickAccessGroup, .heading(.quickAccess)])
        }
    }

    private func refreshFrequentFolders() {
        guard app.settings[AppSettings.Keys.navigationPaneLayout] == .windows10, app.settings[AppSettings.Keys.privacyShowFrequentFolders] else {
            if !frequentFolders.isEmpty {
                frequentFolders = []
                recomputeExpanded(kinds: [.quickAccessGroup])
            }
            return
        }
        let recent = app.stores.recentItems
        let limit = app.settings[AppSettings.Keys.navigationHomeFrequentFolderLimit]
        let pinned = Set((resolvedPins ?? []).compactMap { $0.url?.modelPath })
        Task { [weak self] in
            let folders = await recent.frequentFolders(limit: limit, excluding: pinned)
            guard let self else { return }
            self.frequentFolders = folders
            self.recomputeExpanded(kinds: [.quickAccessGroup])
        }
    }

    /// Waits until the pins are resolved and the roots reflect them (tests, first display).
    public func waitUntilReady() async {
        if resolvedPins == nil, pinTask == nil { refreshPins() }
        while let task = pinTask {
            await task.value
            if pinTask == task { pinTask = nil }
        }
    }

    // MARK: Reading

    /// A node by identity.
    public func node(_ id: String) -> NavigationNode? { nodes[id] }

    /// The parent of a node (`nil` for roots).
    public func parentID(of id: String) -> String? { parents[id] }

    /// The children of a node: loaded folder children, or the computed children of virtual
    /// nodes (empty until expanded and loaded).
    public func children(of id: String) -> [NavigationNode] {
        (childIDs[id] ?? []).compactMap { nodes[$0] }
    }

    /// The loading state of a node's children ("Loading…" and access-denied rows).
    public func childState(of id: String) -> DirectoryTreeChildState {
        if let key = treeKeys[id] { return tree.state(of: key) }
        if let node = nodes[id], node.kind == .networkHost, shares[id] == nil, expandedIDs.contains(id) { return .loading(showsPlaceholder: true) }
        return childIDs[id] == nil ? .notLoaded : .loaded
    }

    /// Whether a node is expanded.
    public func isExpanded(_ id: String) -> Bool { expandedIDs.contains(id) }

    // MARK: Roots (PANE-002, PANE-013, PANE-015, PANE-017, PANE-169)

    private func rebuildRoots() {
        let settings = app.settings
        let showAllFolders = settings[AppSettings.Keys.navigationPaneShowAllFolders]
        let windows10 = settings[AppSettings.Keys.navigationPaneLayout] == .windows10
        let headings = settings[AppSettings.Keys.navigationPaneSectionStyle] == .headings && !showAllFolders && !windows10
        let order = app.navigationSectionOrder

        var top: [NavigationNode] = []
        if windows10 {
            top.append(quickAccessGroupNode())
        } else {
            if settings[AppSettings.Keys.navigationPaneShowHome] { top.append(virtualNode(RootID.home, kind: .home, location: .home)) }
            if settings[AppSettings.Keys.navigationPaneShowGallery] { top.append(virtualNode(RootID.gallery, kind: .gallery, location: .gallery)) }
        }
        let showsPins = !windows10 && settings[AppSettings.Keys.navigationPaneShowQuickAccess]

        // Home, Gallery and the pins stay beside the Desktop tree of Show All Folders; everything
        // else lives under Desktop (PANE-013).
        var groups: [NavigationSection: [NavigationNode]] = [
            .quickAccess: showsPins ? pinNodes(parentID: nil) : [],
            .workspaces: settings[AppSettings.Keys.navigationPaneShowWorkspaces] ? [headingNode(.workspaces, members: workspaceRows())] : [],
            .servers: settings[AppSettings.Keys.navigationPaneShowServers] ? [headingNode(.servers, members: serverRows())] : [],
        ]
        if showAllFolders {
            groups[.locations] = [desktopRootNode()]
        } else {
            groups[.cloud] = settings[AppSettings.Keys.navigationPaneShowCloudProviders] ? cloudNodes() : []
            groups[.locations] = locationNodes()
            let showsTags = settings[AppSettings.Keys.navigationPaneShowTags]
            let trash = settings[AppSettings.Keys.navigationPaneShowTrash] ? [trashNode()] : []
            if headings {
                groups[.locations, default: []] += trash
                for section in [NavigationSection.cloud, .quickAccess, .locations] {
                    if let members = groups[section], !members.isEmpty { groups[section] = [headingNode(section, members: members)] }
                }
                if showsTags { groups[.tags] = [headingNode(.tags, members: tagRows(parentID: Self.nodeID(of: .tags)))] }
            } else {
                groups[.tags] = showsTags ? [tagsNode()] : []
                // The Trash ends the list of places: it follows the lower one of these two sections.
                let lower = order.sections.last { $0 == .locations || $0 == .tags } ?? .tags
                groups[lower, default: []] += trash
            }
        }

        // Separators only between non-empty groups: hidden roots never leave two adjacent
        // separators or one at the top or bottom (PANE-017).
        var rows = top
        var spans: [NavigationSectionSpan] = []
        for section in order.sections {
            guard let group = groups[section], let first = group.first else { continue }
            // A heading separates its group by itself; the cloud continues Home and Gallery.
            let hasHeading = if case .heading = first.kind { true } else { false }
            let hasSeparator = !rows.isEmpty && !hasHeading && !(section == .cloud && spans.isEmpty)
            if hasSeparator { rows.append(separatorNode(rows.filter { $0.kind == .separator }.count + 1)) }
            spans.append(NavigationSectionSpan(section: section, rows: rows.count..<(rows.count + group.count), hasSeparator: hasSeparator, hasHeading: hasHeading))
            rows += group
        }

        if windows10 {
            pinsArea = (RootID.quickAccess, 0)
        } else if headings {
            pinsArea = spans.contains { $0.section == .quickAccess } ? (Self.nodeID(of: .quickAccess), 0) : nil
        } else if let span = spans.first(where: { $0.section == .quickAccess }) {
            pinsArea = (nil, span.rows.lowerBound)
        } else if showsPins, let place = order.sections.firstIndex(of: .quickAccess) {
            // No pins yet: the first one goes above the section that follows.
            let below = Set(order.sections[place...])
            pinsArea = (nil, spans.first { below.contains($0.section) }?.rows.lowerBound ?? rows.count)
        } else {
            pinsArea = nil
        }

        let current = Set(rows.map(\.id))
        for old in rootNodes where !current.contains(old.id) {
            forget(old.id)
            expandedIDs = expandedIDs.filter { $0 != old.id && !$0.hasPrefix(old.id + "/") }
        }
        for node in rows {
            nodes[node.id] = node
            parents[node.id] = nil
        }
        rootNodes = rows
        sectionSpans = spans
        shownOrder = order
        send(.roots)
    }

    /// This Mac, drives, devices, Network and Libraries.
    private func locationNodes() -> [NavigationNode] {
        let settings = app.settings
        var locations: [NavigationNode] = []
        if settings[AppSettings.Keys.navigationPaneShowThisMac] { locations.append(thisMacNode()) }
        if settings[AppSettings.Keys.navigationPaneRemovableDrivesAtTopLevel] { locations += removableVolumeNodes() }
        if settings[AppSettings.Keys.navigationPaneShowDevices] {
            locations += app.devices.devices.map(deviceNode)
            locations += app.devices.mtpDevices.map(phoneNode)
        }
        if settings[AppSettings.Keys.navigationPaneShowSystemRoot] { locations.append(systemRootNode()) }
        if settings[AppSettings.Keys.navigationPaneShowNetwork] { locations.append(virtualNode(RootID.network, kind: .network, location: .network, expandable: true)) }
        if settings[AppSettings.Keys.navigationPaneShowLibraries] {
            locations.append(virtualNode(RootID.libraries, kind: .libraries, location: .libraries, expandable: !app.stores.libraries.navigationPaneLibraries.isEmpty))
        }
        return locations
    }

    // MARK: Order of the sections (PANE-169)

    /// The row of a section's heading.
    public nonisolated static func nodeID(of section: NavigationSection) -> String { "heading:" + section.rawValue }

    /// The place of a section among the listed ones.
    public func sectionPosition(_ section: NavigationSection) -> (index: Int, count: Int)? {
        sectionSpans.firstIndex { $0.section == section }.map { ($0, sectionSpans.count) }
    }

    /// Whether the user can move a section by `offset` places: it shows a heading and has a listed
    /// section on that side.
    public func canMoveSection(_ section: NavigationSection, by offset: Int) -> Bool {
        guard app.canOrderNavigationSections, let position = sectionPosition(section), sectionSpans[position.index].hasHeading else { return false }
        return sectionSpans.indices.contains(position.index + offset)
    }

    /// Moves a section past the listed ones next to it and saves the order for every window.
    /// Returns the new place.
    public func moveSection(_ section: NavigationSection, by offset: Int) -> (index: Int, count: Int)? {
        guard canMoveSection(section, by: offset), let position = sectionPosition(section) else { return nil }
        // Gaps count before the move.
        return moveSection(section, toGap: offset > 0 ? position.index + offset + 1 : position.index + offset) ? sectionPosition(section) : nil
    }

    /// Whether a section can move to a gap between the listed ones: 0 lies above the first one,
    /// `sectionSpans.count` below the last one. The gaps beside its own place are none.
    public func canMoveSection(_ section: NavigationSection, toGap gap: Int) -> Bool {
        app.canOrderNavigationSections && sectionSpans.contains { $0.section == section && $0.hasHeading }
            && shownOrder.moving(section, toGap: gap, among: sectionSpans.map(\.section)) != nil
    }

    /// Moves a section to a gap between the listed ones (drag and drop).
    @discardableResult
    public func moveSection(_ section: NavigationSection, toGap gap: Int) -> Bool {
        guard canMoveSection(section, toGap: gap), let order = shownOrder.moving(section, toGap: gap, among: sectionSpans.map(\.section)),
              app.stores.settings.set(order.names, for: AppSettings.Keys.navigationPaneSectionOrder) else { return false }
        rebuildRoots()
        return true
    }

    // MARK: Folding the sections (PANE-169)

    private func isUnfolded(_ section: NavigationSection) -> Bool {
        app.isNavigationSectionExpanded(section) || unfoldedForNow.contains(section)
    }

    /// Follows the saved folding, which another window or an import may have changed.
    private func syncSectionFolds() {
        unfoldedForNow = unfoldedForNow.filter { !app.isNavigationSectionExpanded($0) }
        var changed = false
        for case .heading(let section) in rootNodes.map(\.kind) {
            let id = Self.nodeID(of: section)
            guard isUnfolded(section) != expandedIDs.contains(id) else { continue }
            if isUnfolded(section) { expandedIDs.insert(id) } else { expandedIDs.remove(id) }
            changed = true
        }
        if changed { send(.expansion) }
    }

    /// Unfolds the section of a row that is about to be shown, for now only.
    private func unfoldSection(of id: String) {
        var ancestor = parents[id]
        while let current = ancestor {
            if case .heading? = nodes[current]?.kind, !expandedIDs.contains(current) { expand(current, byUser: false) }
            ancestor = parents[current]
        }
    }

    /// Lists the workspaces again at once (a new row is about to be renamed).
    public func workspacesChanged() {
        rebuildRoots()
        let heading = Self.workspacesHeadingID
        if nodes[heading] != nil { send(.children(parentID: heading, renamed: [])) }
    }

    /// The row of the workspaces' heading; both section styles show it.
    public nonisolated static let workspacesHeadingID = nodeID(of: .workspaces)

    /// The row of a workspace.
    public nonisolated static func nodeID(ofWorkspace id: UUID) -> String { workspacesHeadingID + "/" + id.uuidString }

    /// The saved workspaces, then "Save Current Tabs" (TAB-085).
    private func workspaceRows() -> [NavigationNode] {
        var rows = app.stores.workspaces.workspaces.map { workspace in
            var node = NavigationNode(id: Self.nodeID(ofWorkspace: workspace.id), kind: .workspace, title: workspace.name,
                                      item: WorkspaceItems.item(for: workspace), symbolName: workspace.symbolName, isExpandable: false,
                                      toolTip: workspace.tabs.map { app.titles.info(for: $0.history.current.location, cachedTitle: nil).baseTitle }
                                          .joined(separator: ", "))
            node.workspaceID = workspace.id
            node.capabilities.canRename = true
            return node
        }
        let title = CommandCatalog.title(of: .workspaceSaveTabs)
        rows.append(NavigationNode(id: Self.workspacesHeadingID + "/save", kind: .saveWorkspace, title: title,
                                   item: VirtualItems.item(id: VirtualItems.id("node", "saveWorkspace"), target: nil, name: title, symbolName: "plus"),
                                   symbolName: "plus", isExpandable: false))
        return rows
    }

    // MARK: Servers (SRV-001)

    /// The row of the servers' heading; both section styles show it.
    public nonisolated static let serversHeadingID = nodeID(of: .servers)

    /// The row of a server or group as it is listed now.
    public func nodeID(of target: ServerTarget) -> String? {
        let list = app.servers.list
        func id(ofServer id: UUID) -> String? {
            list.server(id).map { server in
                (list.groupID(of: server).map { Self.serversHeadingID + "/group:" + $0.uuidString } ?? Self.serversHeadingID) + "/server:" + id.uuidString
            }
        }
        return switch target {
        case .group(let group): list.group(group).map { _ in Self.serversHeadingID + "/group:" + group.uuidString }
        case .server(let server): id(ofServer: server)
        case .way(let way, let server): id(ofServer: server).map { $0 + "/way:" + way.uuidString }
        }
    }

    /// Lists the servers again at once (a new row is about to be renamed).
    public func serversChanged() {
        rebuildRoots()
        guard nodes[Self.serversHeadingID] != nil else { return }
        for id in [Self.serversHeadingID] + children(of: Self.serversHeadingID).map(\.id) { send(.children(parentID: id, renamed: [])) }
    }

    /// The groups with their servers, then the servers without a group; "New Server…" while there
    /// are none. The groups are folded as the store says, in every window alike.
    private func serverRows() -> [NavigationNode] {
        let list = app.servers.list
        guard !list.isEmpty else {
            let title = CommandCatalog.title(of: .serverNew)
            return [NavigationNode(id: Self.serversHeadingID + "/new", kind: .newServer, title: title,
                                   item: VirtualItems.item(id: VirtualItems.id("node", "newServer"), target: nil, name: title, symbolName: "plus"),
                                   symbolName: "plus", isExpandable: false)]
        }
        let groups = list.groups.map { group in
            let id = Self.serversHeadingID + "/group:" + group.id.uuidString
            let members = list.servers(in: group.id).map { serverNode($0, parentID: id) }
            var node = NavigationNode(id: id, kind: .serverGroup, title: group.name, item: ServerItems.item(for: group), symbolName: "folder",
                                      location: .servers(group: group.id), isExpandable: !members.isEmpty)
            node.serverTarget = .group(group.id)
            node.capabilities.canRename = true
            setChildren(of: id, to: members)
            if group.isCollapsed || members.isEmpty { expandedIDs.remove(id) } else { expandedIDs.insert(id) }
            return node
        }
        return groups + list.servers(in: nil).map { serverNode($0, parentID: Self.serversHeadingID) }
    }

    private func serverNode(_ server: ServerEntry, parentID: String) -> NavigationNode {
        let id = parentID + "/server:" + server.id.uuidString
        let ways = server.usableWays
        let status = app.servers.status(of: server)
        var node = NavigationNode(id: id, kind: .server, title: server.name, item: ServerItems.item(for: server), symbolName: server.system.symbolName,
                                  isExpandable: ways.count > 1)
        node.serverTarget = .server(server.id)
        node.capabilities.canRename = true
        node.dropDestination = app.servers.dropFolder(of: .server(server.id)).map { .folder($0) } ?? .refuse
        node.status = app.servers.mountedVolumes(of: server).isEmpty ? nil : .connected
        var lines = [server.address]
        if !status.ways.isEmpty {
            node.reachability = status.reachability(of: server)
            let text = [status.title(of: server), status.detail(of: server)].compactMap { $0 }.joined(separator: ". ")
            lines.append(text)
            node.accessibilityLabel = server.name + ", " + text // lint:allow VoiceOver label: the name, then its state
        }
        node.toolTip = lines.joined(separator: "\n")
        setChildren(of: id, to: ways.count > 1 ? ways.map { wayNode($0, of: server, parentID: id) } : [])
        if ways.count < 2 { expandedIDs.remove(id) }
        return node
    }

    private func wayNode(_ way: ServerWay, of server: ServerEntry, parentID: String) -> NavigationNode {
        let title = server.title(of: way)
        var node = NavigationNode(id: parentID + "/way:" + way.id.uuidString, kind: .serverWay, title: title, item: ServerItems.item(for: way, of: server),
                                  symbolName: way.kind.symbolName, isExpandable: false)
        node.serverTarget = .way(way.id, server: server.id)
        let folder = app.servers.mountedFolder(of: way, in: server)
        node.dropDestination = folder.map { .folder($0) } ?? .refuse
        node.status = folder == nil ? nil : .connected
        let status = app.servers.status(of: server).text(of: way, in: server)
        node.toolTip = status ?? way.kind.detailedTitle
        if let status { node.accessibilityLabel = title + ", " + status } // lint:allow VoiceOver label: the name, then its state
        return node
    }

    private func separatorNode(_ index: Int) -> NavigationNode {
        NavigationNode(id: "separator:\(index)", kind: .separator, title: "", item: VirtualItems.item(id: VirtualItems.id("separator", "\(index)"), target: nil, name: ""),
                       location: nil, isExpandable: false, accessibilityLabel: "")
    }

    private func headingNode(_ section: NavigationSection, members: [NavigationNode]) -> NavigationNode {
        let id = Self.nodeID(of: section)
        let node = NavigationNode(id: id, kind: .heading(section), title: section.title,
                                  item: VirtualItems.item(id: VirtualItems.id("heading", section.rawValue), target: nil, name: section.title),
                                  location: nil, isExpandable: true, accessibilityLabel: section.title)
        setChildren(of: id, to: members)
        if isUnfolded(section) { expandedIDs.insert(id) } else { expandedIDs.remove(id) }
        return node
    }

    private func virtualNode(_ id: String, kind: NavigationNodeKind, location: Location, expandable: Bool = false, title: String? = nil) -> NavigationNode {
        let name = title ?? app.titles.info(for: location, cachedTitle: nil).baseTitle
        var node = NavigationNode(id: id, kind: kind, title: name,
                                  item: VirtualItems.item(id: VirtualItems.id("node", id), target: .location(location), name: name, symbolName: location.symbolName),
                                  symbolName: location.symbolName, location: location, isExpandable: expandable, accessibilityLabel: name)
        node.capabilities.canPin = pinCapability(for: location)
        return node
    }

    private func pinCapability(for location: Location) -> Bool {
        switch location {
        case .trash, .libraries, .thisMac, .network, .tag, .search, .folder: !app.stores.quickAccess.isPinned(location)
        default: false
        }
    }

    private func quickAccessGroupNode() -> NavigationNode {
        let title = HomeModel.title(of: .quickAccess)
        return NavigationNode(id: RootID.quickAccess, kind: .quickAccessGroup, title: title,
                              item: VirtualItems.item(id: VirtualItems.id("node", RootID.quickAccess), target: .location(.home), name: title, symbolName: "star"),
                              symbolName: "star", location: .home, isExpandable: true, accessibilityLabel: title)
    }

    private func cloudNodes() -> [NavigationNode] {
        app.cloudRoots.map { root in
            let url = URL(filePath: root.path, directoryHint: .isDirectory)
            let isICloud = root.path.contains("com~apple~CloudDocs")
            var node = folderNode(id: "cloud:" + root.path, kind: .cloudRoot, url: url, title: root.name, symbolName: isICloud ? "icloud" : "cloud")
            node.toolTip = PathText.abbreviated(root.path, home: app.homeDirectory.modelPath)
            return node
        }
    }

    private struct PinFacts {
        var pin: QuickAccessPin
        var url: URL?
        var isAvailable: Bool
        var displayName: String?
    }

    private func pinNodes(parentID: String?) -> [NavigationNode] {
        let facts: [PinFacts]
        if let resolvedPins {
            facts = resolvedPins.map { PinFacts(pin: $0.pin, url: $0.url, isAvailable: $0.isAvailable, displayName: $0.displayName) }
        } else {
            // Before the bookmarks are resolved: the stored paths.
            facts = app.stores.quickAccess.pins.map { pin in
                PinFacts(pin: pin, url: pin.target.bookmark.map { LibraryLocationProvider.url(of: $0, home: app.homeDirectory) }, isAvailable: true)
            }
        }
        return facts.map { pinNode($0, parentID: parentID) }
    }

    private func pinNode(_ pin: PinFacts, parentID: String?) -> NavigationNode {
        let id = "pin:" + pin.pin.id.uuidString
        var node: NavigationNode
        switch pin.pin.target {
        case .folder(let bookmark):
            let url = pin.url ?? LibraryLocationProvider.url(of: bookmark, home: app.homeDirectory)
            let title = pin.displayName ?? app.displayName(ofFolder: url)
            node = folderNode(id: id, kind: .pin, url: url, title: title, symbolName: app.specialFolders.symbolName(forFolderAt: url) ?? "folder")
            node.isAvailable = pin.isAvailable
            if !pin.isAvailable {
                node.isExpandable = false
                node.toolTip = url.modelPath
                if let key = treeKeys.removeValue(forKey: id) { nodesForTreeKey[key]?.remove(id) }
                node.dropDestination = .refuse
                node.capabilities = NavigationNodeCapabilities(canUnpin: true)
                node.accessibilityLabel = title + ", " + loc("navigationPane.notAvailable") // lint:allow VoiceOver label: the name, then its state
            }
        case .location(let location):
            node = virtualNode(id, kind: .pin, location: location)
            node.tagColor = location.tagRef?.color
        case .savedSearch(let bookmark):
            let url = pin.url ?? URL(filePath: bookmark.path)
            let title = (url.lastPathComponent as NSString).deletingPathExtension
            node = NavigationNode(id: id, kind: .pin, title: title, item: FileItem(url: url, name: url.lastPathComponent, displayName: title, kind: .file),
                                  symbolName: "gearshape", location: nil, isExpandable: false, accessibilityLabel: title)
            node.isAvailable = pin.isAvailable
        }
        node.kind = .pin
        node.isPinned = true
        node.pinID = pin.pin.id
        node.capabilities.canUnpin = true
        node.capabilities.canPin = false
        node.capabilities.canCut = false
        if node.isAvailable { node.accessibilityLabel = node.title + ", " + loc("navigationPane.pinned") } // lint:allow VoiceOver label: the name, then its state
        return node
    }

    private func thisMacNode() -> NavigationNode {
        let title = app.titles.info(for: .thisMac, cachedTitle: nil).baseTitle
        var node = virtualNode(RootID.thisMac, kind: .thisMac, location: .thisMac, expandable: true, title: title)
        node.symbolName = "desktopcomputer"
        return node
    }

    private func removableVolumeNodes() -> [NavigationNode] {
        app.volumes.topLevelVolumes.filter { !$0.isNetworkVolume }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map {
            volumeNode($0, parentID: nil)
        }
    }

    private func volumeNode(_ volume: VolumeRecord, parentID: String?) -> NavigationNode {
        let item = ThisMacContents.item(for: volume, settings: app.settings,
                                        mappingLabel: app.stores.networkLocations.mapping(mountedAt: volume.mountPoint.modelPath)?.label)
        let id = (parentID.map { $0 + "/" } ?? "") + "volume:" + volume.mountPoint.modelPath
        var node = folderNode(id: id, kind: .volume, url: item.url, title: item.displayName, symbolName: VolumeNaming.symbolName(for: volume))
        node.item = item
        node.isEjectable = volume.capabilities.isEjectable && !volume.isStartupVolume
        node.capabilities.canEject = node.isEjectable
        node.capabilities.canRename = volume.capabilities.isRenamable
        node.capabilities.canMoveToTrash = false
        node.capabilities.canCut = false
        node.capabilities.canPaste = volume.isWritable
        if let capacity = volume.capacity {
            let formatter = SizeFormatter(units: app.settings[AppSettings.Keys.viewSizeUnits], locale: LocalizationOverride.formattingLocale)
            node.toolTip = loc("navigationPane.volume.capacity \(formatter.string(fromByteCount: capacity.free)) \(formatter.string(fromByteCount: capacity.total))")
        }
        if node.isEjectable { node.accessibilityLabel = node.title + ", " + loc("navigationPane.ejectable") } // lint:allow VoiceOver label: the name, then its state
        return node
    }

    /// A disk without a mounted file system under This Mac, the same as its tile (DEV-005):
    /// a locked encrypted volume shows its padlock, VoiceOver reads "Vault, Locked", and
    /// opening it asks for the password (DEV-024).
    private func unmountedDiskNode(_ item: FileItem, parentID: String) -> NavigationNode {
        let label = item.typeDescription.isEmpty ? item.displayName : item.displayName + ", " + item.typeDescription // lint:allow VoiceOver label: the name, then its state
        var node = NavigationNode(id: parentID + "/" + item.id.rawValue, kind: .device, title: item.displayName, item: item,
                                  symbolName: VirtualItems.symbolName(of: item), isExpandable: false, accessibilityLabel: label)
        node.status = VirtualItems.status(of: item)
        node.toolTip = item.typeDescription
        return node
    }

    /// The label of a node's ⏏ button: "Eject “USB”" / „„USB“ auswerfen“ (PANE-038).
    public func ejectAccessibilityLabel(for node: NavigationNode) -> String { loc("navigationPane.eject \(node.title)") }

    /// The node of a phone in MTP mode (DEV-030): its page explains how to switch it to PTP.
    private func phoneNode(_ phone: MTPDevice) -> NavigationNode {
        let id = DevicesModel.deviceID(of: phone)
        var node = NavigationNode(id: "device:" + id.rawValue, kind: .device, title: phone.name, item: DevicesModel.item(for: phone),
                                  symbolName: DevicesModel.phoneSymbol, location: .device(id, innerPath: ""), isExpandable: false,
                                  accessibilityLabel: phone.name)
        node.toolTip = phone.name
        return node
    }

    private func deviceNode(_ device: CaptureDevice) -> NavigationNode {
        let item = DevicesModel.item(for: device)
        let location = Location.device(device.id, innerPath: "")
        var node = NavigationNode(id: "device:" + device.id.rawValue, kind: .device, title: device.displayName, item: item, symbolName: device.symbolName,
                                  location: location, isExpandable: false, accessibilityLabel: device.displayName)
        node.toolTip = device.displayName
        return node
    }

    private func systemRootNode() -> NavigationNode {
        let url = app.services.locations.systemRoot
        return folderNode(id: RootID.systemRoot, kind: .systemRoot, url: url, title: app.volumes.startupVolume?.name ?? "/", symbolName: "internaldrive")
    }

    private func tagsNode() -> NavigationNode {
        let title = loc("navigationPane.tags")
        var node = NavigationNode(id: RootID.tags, kind: .tags, title: title,
                                  item: VirtualItems.item(id: VirtualItems.id("node", RootID.tags), target: .location(.allTags), name: title, symbolName: "tag"),
                                  symbolName: "tag", location: .allTags, isExpandable: true, accessibilityLabel: title)
        node.capabilities.canPin = false
        return node
    }

    private func trashNode() -> NavigationNode {
        var node = virtualNode(RootID.trash, kind: .trash, location: .trash)
        // Items on drives that are not connected leave the icon empty (DEV-103).
        node.symbolName = app.trash.isEmpty ? "trash" : "trash.fill"
        node.dropDestination = .trash
        if let counts = app.trash.volumeCountsToolTip { node.toolTip = counts }
        return node
    }

    private func desktopRootNode() -> NavigationNode {
        let url = app.specialFolders.url(for: .desktop) ?? app.homeDirectory
        var node = folderNode(id: RootID.desktop, kind: .desktopRoot, url: url, title: app.displayName(ofFolder: url),
                              symbolName: SpecialFolders.symbolName(for: .desktop))
        node.isExpandable = true
        return node
    }

    /// What the subfolders of one tree folder share (PANE-018: thousands of subfolders cost no
    /// path standardization, volume lookups or store reads).
    private struct ChildContext {
        /// Whether the parent lies on a read-only volume.
        var parentIsReadOnly: Bool
        /// The mount points of the listed volumes (a subfolder that is one has its own volume).
        var mountPoints: Set<String>
        /// The last path components of the pinned folders.
        var pinnedNames: Set<String>
    }

    /// A node for a real folder; `child` carries the shared facts of a tree folder's subfolders,
    /// whose `modelPath` the tree already knows.
    private func folderNode(id: String, kind: NavigationNodeKind, url: URL, title: String, symbolName: String?, item: FileItem? = nil,
                            modelPath: String? = nil, isExpandable: Bool? = nil, child: ChildContext? = nil) -> NavigationNode {
        let path = modelPath ?? url.modelPath
        let folder = modelPath == nil ? URL(filePath: path, directoryHint: .isDirectory) : url
        let base = item ?? FileItem(url: folder, name: url.lastPathComponent, displayName: title, kind: .folder)
        let key = DirectoryTreeKey.folder(path)
        treeKeys[id] = key
        nodesForTreeKey[key, default: []].insert(id)
        let readOnly: Bool
        let pinned: Bool
        if let child, !child.mountPoints.contains(path) {
            readOnly = child.parentIsReadOnly
            pinned = child.pinnedNames.contains(base.name) && app.stores.quickAccess.isPinned(folder)
        } else {
            readOnly = app.volumes.volume(containing: folder)?.isReadOnly ?? false
            pinned = app.stores.quickAccess.isPinned(folder)
        }
        var node = NavigationNode(id: id, kind: kind, title: title, item: base, symbolName: symbolName, location: .folder(folder),
                                  isExpandable: isExpandable ?? tree.hasChildren(key) ?? true, accessibilityLabel: title)
        node.toolTip = path
        node.dropDestination = readOnly ? .refuse : .folder(modelPath == nil ? url : folder)
        node.capabilities = NavigationNodeCapabilities(canRename: !readOnly && kind == .folder, canMoveToTrash: !readOnly && kind == .folder, canCut: !readOnly && kind == .folder,
                                                       canCopy: true, canPaste: !readOnly, canDrag: true, canPin: !pinned)
        if kind == .pin {
            node.capabilities.canRename = !readOnly
            node.capabilities.canMoveToTrash = !readOnly
        }
        return node
    }

    /// The shared facts of a tree folder's subfolders.
    private func childContext(for key: DirectoryTreeKey) -> ChildContext? {
        guard case .folder(let path) = key else { return nil }
        let parent = URL(filePath: path, directoryHint: .isDirectory)
        let pins = app.stores.quickAccess.pins
        return ChildContext(parentIsReadOnly: app.volumes.volume(containing: parent)?.isReadOnly ?? false,
                            mountPoints: Set(app.volumes.volumes.map(\.mountPoint.modelPath)),
                            pinnedNames: Set(pins.compactMap { pin in pin.target.bookmark.map { ($0.path as NSString).lastPathComponent } }))
    }

    // MARK: Children

    private func setChildren(of parentID: String, to list: [NavigationNode]) {
        // A set keeps folders with thousands of subfolders linear (PANE-018: no main-thread
        // block over 50 ms while 5,000 children arrive).
        let kept = Set(list.map(\.id))
        for old in childIDs[parentID] ?? [] where !kept.contains(old) {
            forget(old)
        }
        for node in list {
            nodes[node.id] = node
            parents[node.id] = parentID
        }
        childIDs[parentID] = list.map(\.id)
    }

    private func forget(_ id: String) {
        for child in childIDs[id] ?? [] { forget(child) }
        childIDs[id] = nil
        if let key = treeKeys.removeValue(forKey: id) {
            nodesForTreeKey[key]?.remove(id)
            if nodesForTreeKey[key]?.isEmpty == true { nodesForTreeKey[key] = nil }
        }
        nodes[id] = nil
        parents[id] = nil
    }

    /// Computes the children of an expanded node from its source.
    private func computeChildren(of id: String) {
        guard let node = nodes[id] else { return }
        if node.kind == .desktopRoot {
            setChildren(of: id, to: desktopChildren(of: id))
            return
        }
        if let key = treeKeys[id] {
            let context = childContext(for: key)
            setChildren(of: id, to: tree.children(of: key).map { entryNode($0, parentID: id, context: context) })
            return
        }
        switch node.kind {
        case .thisMac:
            var list: [NavigationNode] = []
            if app.settings[AppSettings.Keys.navigationThisMacShowFolders] {
                for folder in SpecialFolders.thisMacFolders {
                    guard let url = app.specialFolders.url(for: folder) else { continue }
                    list.append(folderNode(id: id + "/" + folder.rawValue, kind: .folder, url: url, title: app.displayName(ofFolder: url),
                                           symbolName: SpecialFolders.symbolName(for: folder)))
                }
            }
            list += ThisMacContents.sortedLocalVolumes(app.volumes).map { volumeNode($0, parentID: id) }
            list += ThisMacContents.unmountedDiskItems(app: app).map { unmountedDiskNode($0, parentID: id) }
            list += ThisMacContents.sortedNetworkVolumes(app.volumes).map { volumeNode($0, parentID: id) }
            setChildren(of: id, to: list)
        case .network:
            let hosts = app.network.hosts.map { host -> NavigationNode in
                let item = app.network.item(for: host)
                let location = VirtualItems.navigationLocation(of: item)
                return NavigationNode(id: id + "/host:" + host.id, kind: .networkHost, title: host.name, item: item, symbolName: host.symbolName,
                                      location: location, isExpandable: host.hasFileSharing, accessibilityLabel: host.name)
            }
            setChildren(of: id, to: hosts)
        case .networkHost:
            guard case .networkHost(let host)? = node.location else { return }
            setChildren(of: id, to: (shares[id] ?? []).map { shareNode($0, host: host, parentID: id) })
        case .libraries:
            setChildren(of: id, to: app.stores.libraries.navigationPaneLibraries.map { library in
                let item = LibraryLocationProvider.item(for: library)
                return NavigationNode(id: id + "/library:" + library.id.rawValue, kind: .library, title: library.displayName, item: item,
                                      symbolName: library.symbolName, location: .library(library.id), isExpandable: !library.locations.isEmpty,
                                      accessibilityLabel: library.displayName)
            })
        case .library:
            guard case .library(let libraryID)? = node.location, let library = app.stores.libraries.library(libraryID) else { return }
            setChildren(of: id, to: library.locations.map { bookmark in
                let url = LibraryLocationProvider.url(of: bookmark, home: app.homeDirectory)
                return folderNode(id: id + "/" + url.lastPathComponent, kind: .folder, url: url, title: app.displayName(ofFolder: url), symbolName: nil)
            })
        case .tags:
            setChildren(of: id, to: tagRows(parentID: id))
        case .quickAccessGroup:
            var list = pinNodes(parentID: id)
            for folder in frequentFolders {
                list.append(folderNode(id: id + "/frequent:" + folder.url.modelPath, kind: .frequentFolder, url: folder.url,
                                       title: app.displayName(ofFolder: folder.url), symbolName: app.specialFolders.symbolName(forFolderAt: folder.url)))
            }
            setChildren(of: id, to: list)
        case .heading(let section):
            if section == .quickAccess { setChildren(of: id, to: pinNodes(parentID: id)) }
        default:
            break
        }
    }

    private func entryNode(_ entry: DirectoryTreeEntry, parentID: String, context: ChildContext?) -> NavigationNode {
        let id = parentID + "/" + entry.item.name
        switch entry.key {
        case .folder(let path):
            // The item's URL is the folder's URL when its path is the key's path (listings); a
            // symbolic link or a `/private` path gets one built from the key.
            let url = entry.item.url.hasDirectoryPath && entry.item.url.path(percentEncoded: false).dropLast() == path
                ? entry.item.url : URL(filePath: path, directoryHint: .isDirectory)
            return folderNode(id: id, kind: .folder, url: url, title: entry.item.displayName, symbolName: nil, item: entry.item,
                              modelPath: path, isExpandable: tree.hasChildren(entry.key) ?? entry.isExpandable, child: context)
        case .archive(let path, let inner):
            treeKeys[id] = entry.key
            nodesForTreeKey[entry.key, default: []].insert(id)
            let location = Location.archive(archiveURL: URL(filePath: path), innerPath: inner)
            var node = NavigationNode(id: id, kind: .archive, title: entry.item.displayName, item: entry.item, symbolName: nil, location: location,
                                      isExpandable: tree.hasChildren(entry.key) ?? true, accessibilityLabel: entry.item.displayName)
            node.capabilities = NavigationNodeCapabilities(canCopy: inner.isEmpty, canDrag: inner.isEmpty)
            return node
        }
    }

    private func shareNode(_ share: NetworkShare, host: NetworkHost, parentID: String) -> NavigationNode {
        let item = app.network.item(for: share, of: host)
        let location = VirtualItems.navigationLocation(of: item)
        let id = parentID + "/share:" + share.name
        var node: NavigationNode
        if case .folder(let mount)? = location {
            node = folderNode(id: id, kind: .networkShare, url: mount, title: share.name, symbolName: VirtualItems.symbolName(of: item), item: item)
        } else {
            node = NavigationNode(id: id, kind: .networkShare, title: share.name, item: item, symbolName: VirtualItems.symbolName(of: item),
                                  location: nil, isExpandable: false, accessibilityLabel: share.name)
        }
        node.status = VirtualItems.status(of: item)
        return node
    }

    private func tagRows(parentID: String) -> [NavigationNode] {
        let registry = app.stores.tags
        let sidebar = registry.sidebarTags
        var rows = sidebar.map { tagNode($0, id: parentID + "/tag:" + $0.id, parentID: parentID) }
        if app.settings[AppSettings.Keys.navigationPaneShowRecentTags] {
            let listed = Set(sidebar.map(\.id))
            let recent = registry.entries.filter { $0.lastUsed != nil && !listed.contains($0.id) }
                .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }.prefix(5)
            rows += recent.map { tagNode($0, id: parentID + "/recentTag:" + $0.id, parentID: parentID) }
        }
        let title = loc("navigationPane.allTags")
        var all = NavigationNode(id: parentID + "/" + RootID.allTags, kind: .allTags, title: title,
                                 item: VirtualItems.item(id: VirtualItems.id("node", RootID.allTags), target: .location(.allTags), name: title, symbolName: "tag"),
                                 symbolName: "tag", location: .allTags, isExpandable: false, accessibilityLabel: title)
        all.capabilities.canPin = false
        rows.append(all)
        return rows
    }

    private func tagNode(_ entry: TagRegistryEntry, id: String, parentID: String) -> NavigationNode {
        let ref = entry.tagRef
        let item = VirtualItems.item(id: VirtualItems.id("tag", ref.normalizedName), target: .location(.tag(ref)), name: entry.name,
                                     symbolName: entry.color == .none ? "circle" : "circle.fill", tags: [FinderTag(name: entry.name, color: entry.color)])
        var node = NavigationNode(id: id, kind: .tag, title: entry.name, item: item, symbolName: entry.color == .none ? "circle" : "circle.fill",
                                  tagColor: entry.color, location: .tag(ref), isExpandable: false, accessibilityLabel: loc("navigationPane.tag \(entry.name)"))
        node.dropDestination = .tag(ref)
        node.capabilities.canPin = !app.stores.quickAccess.isPinned(.tag(ref))
        return node
    }

    private func desktopChildren(of id: String) -> [NavigationNode] {
        var list: [NavigationNode] = []
        let home = app.homeDirectory
        list.append(folderNode(id: id + "/home", kind: .folder, url: home, title: app.displayName(ofFolder: home), symbolName: "house"))
        if let iCloud = app.cloudRoots.first(where: { $0.path.contains("com~apple~CloudDocs") }) {
            list.append(folderNode(id: id + "/iCloud", kind: .cloudRoot, url: URL(filePath: iCloud.path, directoryHint: .isDirectory), title: iCloud.name,
                                   symbolName: "icloud"))
        }
        var thisMac = thisMacNode()
        thisMac.id = id + "/" + RootID.thisMac
        list.append(thisMac)
        var libraries = virtualNode(id + "/" + RootID.libraries, kind: .libraries, location: .libraries, expandable: true)
        libraries.symbolName = "books.vertical"
        list.append(libraries)
        list.append(virtualNode(id + "/" + RootID.network, kind: .network, location: .network, expandable: true))
        let settingsTitle = loc("navigationPane.systemSettings")
        list.append(NavigationNode(id: id + "/" + RootID.systemSettings, kind: .systemSettings, title: settingsTitle,
                                   item: VirtualItems.item(id: VirtualItems.id("node", RootID.systemSettings), target: .openURL(SpecialFolders.systemSettingsURL),
                                                           name: settingsTitle, symbolName: "gearshape"),
                                   symbolName: "gearshape", location: nil, isExpandable: false, accessibilityLabel: settingsTitle))
        var trash = trashNode()
        trash.id = id + "/" + RootID.trash
        list.append(trash)
        if let key = treeKeys[id] {
            let context = childContext(for: key)
            list += tree.children(of: key).map { entryNode($0, parentID: id, context: context) }
        }
        return list
    }

    /// Recomputes the children of expanded nodes (of the given kinds, or all).
    private func recomputeExpanded(kinds: [NavigationNodeKind]?) {
        for id in expandedIDs.sorted(by: { $0.count < $1.count }) {
            guard let node = nodes[id] else { continue }
            if let kinds, !kinds.contains(node.kind) { continue }
            computeChildren(of: id)
            send(.children(parentID: id, renamed: []))
        }
        if let kinds, kinds.contains(.heading(.quickAccess)) || kinds.contains(.quickAccessGroup) { send(.roots) }
    }

    private func treeChanged(_ change: DirectoryTreeChange) {
        switch change {
        case .children(let key, let renamed):
            for id in nodesForTreeKey[key] ?? [] {
                guard expandedIDs.contains(id) || childIDs[id] != nil else { continue }
                let renames = renamed.map { rename -> NavigationRename in
                    NavigationRename(from: id + "/" + Self.name(of: rename.from), to: id + "/" + Self.name(of: rename.to))
                }
                for rename in renames { moveExpansion(from: rename.from, to: rename.to) }
                computeChildren(of: id)
                if var node = nodes[id] {
                    node.isExpandable = !tree.children(of: key).isEmpty || tree.state(of: key) == .accessDenied
                    nodes[id] = node
                }
                let isInCloud = tree.state(of: key) == .cloudOnly
                if isInCloud { nodes[id]?.isExpandable = true }
                send(.children(parentID: id, renamed: renames))
                // A restored expansion of a folder that is only in the cloud: the row collapses
                // again, and expanding it by hand loads the listing (DEV-067).
                if isInCloud, expandedIDs.remove(id) != nil {
                    tree.collapse(key)
                    send(.expansion)
                }
            }
        case .state(let key):
            send(.nodes(Array(nodesForTreeKey[key] ?? [])))
        case .probes(let keys):
            var changed: [String] = []
            for key in keys {
                for id in nodesForTreeKey[key] ?? [] {
                    guard var node = nodes[id], let has = tree.hasChildren(key), node.isExpandable != has else { continue }
                    node.isExpandable = has
                    nodes[id] = node
                    changed.append(id)
                }
            }
            if !changed.isEmpty { send(.nodes(changed)) }
        }
    }

    private static func name(of key: DirectoryTreeKey) -> String {
        switch key {
        case .folder(let path): (path as NSString).lastPathComponent
        case .archive(let path, let inner): inner.isEmpty ? (path as NSString).lastPathComponent : (inner as NSString).lastPathComponent
        }
    }

    private func moveExpansion(from old: String, to new: String) {
        let affected = expandedIDs.filter { $0 == old || $0.hasPrefix(old + "/") }
        for id in affected {
            expandedIDs.remove(id)
            expandedIDs.insert(new + id.dropFirst(old.count))
        }
    }

    // MARK: Expanding (PANE-018, NAV-G012)

    /// Expands a node: folder children load lazily; This Mac, Network (discovery starts), hosts
    /// (share lists), Libraries, Tags and the Quick access group compute theirs. `byUser` is
    /// `false` for restored and revealed expansions, which never load a folder that is only in
    /// the cloud (DEV-067) and unfold a section only for now (PANE-169).
    public func expand(_ id: String, byUser: Bool = true) {
        expand(id, loadsCloudOnly: byUser, savesFold: byUser)
    }

    private func expand(_ id: String, loadsCloudOnly: Bool, savesFold: Bool) {
        guard let node = nodes[id], node.isExpandable || node.kind == .network || treeKeys[id] != nil else { return }
        expandedIDs.insert(id)
        if case .group(let group)? = node.serverTarget { app.servers.setCollapsed(false, group: group) }
        if let key = treeKeys[id] {
            tree.expand(key, loadsCloudOnly: loadsCloudOnly)
        }
        switch node.kind {
        case .heading(let section):
            if savesFold { app.setNavigationSection(section, expanded: true) } else { unfoldedForNow.insert(section) }
        case .network:
            if networkToken == nil { networkToken = app.network.beginBrowsing() }
        case .networkHost:
            loadShares(of: id)
        default:
            break
        }
        computeChildren(of: id)
        saveExpansion()
        send(.children(parentID: id, renamed: []))
    }

    /// Collapses a node.
    public func collapse(_ id: String) {
        guard expandedIDs.remove(id) != nil else { return }
        if case .heading(let section)? = nodes[id]?.kind {
            unfoldedForNow.remove(section)
            app.setNavigationSection(section, expanded: false)
        }
        if case .group(let group)? = nodes[id]?.serverTarget { app.servers.setCollapsed(true, group: group) }
        if let key = treeKeys[id] { tree.collapse(key) }
        if nodes[id]?.kind == .network, !expandedIDs.contains(where: { nodes[$0]?.kind == .network }) {
            networkToken?.cancel()
            networkToken = nil
        }
        saveExpansion()
    }

    /// Expands a node and waits until its children are loaded (reveal, restore, tests).
    public func expandAndWait(_ id: String) async {
        expand(id, byUser: false)
        if let key = treeKeys[id] {
            await tree.waitUntilLoaded(key)
            // The tree's change already computed them unless the node went away meanwhile.
            if childIDs[id]?.count != tree.children(of: key).count { computeChildren(of: id) }
        } else if nodes[id]?.kind == .networkHost {
            while shareTasks[id] != nil { await shareTasks[id]?.value }
        }
    }


    private func loadShares(of id: String) {
        guard shareTasks[id] == nil, case .networkHost(let host)? = nodes[id]?.location else { return }
        let network = app.network
        shareTasks[id] = Task { [weak self] in
            let list = (try? await network.shares(of: host)) ?? []
            guard let self else { return }
            self.shareTasks[id] = nil
            self.shares[id] = list
            self.computeChildren(of: id)
            self.send(.children(parentID: id, renamed: []))
        }
    }

    /// Finds out whether visible rows have subfolders (their triangles may disappear).
    public func probe(_ ids: [String]) {
        tree.probe(ids.compactMap { treeKeys[$0] })
    }

    /// ⌘R: lists the expanded folders again and recomputes the virtual children (PANE-037).
    public func refresh() {
        tree.reloadAll()
        shares.removeAll()
        for id in expandedIDs where nodes[id]?.kind == .networkHost { loadShares(of: id) }
        rebuildRoots()
        recomputeExpanded(kinds: nil)
    }

    private func saveExpansion() {
        window?.activeTab?.navigationPaneExpansion = expandedIDs.filter { !isFoldedEverywhereAlike($0) }.sorted()
    }

    /// Sections and server groups are folded alike in every tab and window: the settings and the
    /// server list keep their state, not the tab.
    private func isFoldedEverywhereAlike(_ id: String) -> Bool {
        switch nodes[id]?.kind {
        case .heading, .serverGroup: true
        default: false
        }
    }

    /// Applies a tab's saved expansion (tab switch, B.3.3): nodes are expanded parents first as
    /// their children load.
    public func adoptExpansion(_ ids: [String]) async {
        let wanted = Set(ids)
        for id in expandedIDs.subtracting(wanted).sorted(by: { $0.count > $1.count }) where !isFoldedEverywhereAlike(id) {
            collapse(id)
        }
        for id in wanted.sorted(by: { $0.count < $1.count }) where !expandedIDs.contains(id) {
            guard nodes[id] != nil, !isFoldedEverywhereAlike(id) else { continue }
            await expandAndWait(id)
        }
        send(.expansion)
    }

    /// Recursive expansion below a node (⌥→, keypad `*`; PANE-023): breadth-first within the
    /// limits of ``DirectoryTree/expandRecursively(from:rowLimit:depthLimit:)``. A row without a
    /// folder behind it, such as a heading or This Mac, only expands itself.
    public func expandRecursively(_ id: String, rowLimit: Int = 10_000) async -> DirectoryTreeExpansion? {
        guard let key = treeKeys[id] else {
            expand(id)
            return nil
        }
        // A collapsed node's own children count towards the limit (they become visible now).
        let wasExpanded = expandedIDs.contains(id)
        expand(id)
        let result = await tree.expandRecursively(from: key, rowLimit: rowLimit, rootIsNew: !wasExpanded)
        // The expanded keys become expanded rows level by level (child rows get their identities
        // when their parent's children are computed).
        let expandedKeys = Set(result.expanded)
        var queue = [id]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            computeChildren(of: current)
            for child in children(of: current) {
                guard let childKey = treeKeys[child.id], expandedKeys.contains(childKey) else { continue }
                expandedIDs.insert(child.id)
                queue.append(child.id)
            }
        }
        saveExpansion()
        send(.expansion)
        return result
    }

    /// Collapses a node and everything below it (⌥←).
    public func collapseAll(below id: String) {
        for expanded in expandedIDs.sorted(by: { $0.count > $1.count }) where expanded == id || expanded.hasPrefix(id + "/") {
            collapse(expanded)
        }
        send(.expansion)
    }

    // MARK: Drag expansion (PANE-027, D-34)

    /// A drag hovered over a collapsed node long enough: it expands and collapses again after
    /// the drag ends.
    public func expandForDrag(_ id: String) {
        guard !expandedIDs.contains(id) else { return }
        expand(id, loadsCloudOnly: true, savesFold: false)
        dragExpanded.append(id)
    }

    /// The drag ended (dropped, left or cancelled): nodes expanded by it collapse again.
    public func endDrag() {
        for id in dragExpanded.reversed() {
            // A section that got a new row meanwhile stays unfolded.
            if case .heading(let section)? = nodes[id]?.kind, app.isNavigationSectionExpanded(section) { continue }
            collapse(id)
        }
        let changed = !dragExpanded.isEmpty
        dragExpanded.removeAll()
        if changed { send(.expansion) }
    }

    // MARK: Pins (PANE-028)

    /// The pin index an insertion at `childIndex` of `parentID` (`nil`: the root) lands on, or
    /// `nil` outside the Quick access area (drops there move or copy instead of pinning).
    public func pinInsertionIndex(parentID: String?, childIndex: Int) -> Int? {
        guard let area = pinsArea, area.parentID == parentID else { return nil }
        let pinCount = app.stores.quickAccess.pins.count
        let offset = childIndex - area.start
        guard offset >= 0, offset <= pinCount else { return nil }
        return offset
    }

    /// Pins dropped folders at a pin index (files are refused by the store).
    public func pinFolders(_ urls: [URL], at pinIndex: Int) async {
        _ = await app.stores.quickAccess.pin(urls, at: pinIndex)
    }

    /// Moves a pin (drag reordering, Move Up/Down).
    public func movePin(_ pinID: UUID, to pinIndex: Int) {
        app.stores.quickAccess.move(id: pinID, to: pinIndex)
    }

    // MARK: Reveal (PANE-020, PANE-021, NAV-131)

    /// The row that shows a location, if it is visible now (the highlight without expanding).
    public func visibleNodeID(for location: Location) -> String? {
        let key = location.identityKey
        func visible(_ list: [NavigationNode]) -> String? {
            for node in list {
                if let target = node.location, target.identityKey == key { return node.id }
                if expandedIDs.contains(node.id), let found = visible(children(of: node.id)) { return found }
            }
            return nil
        }
        return visible(rootNodes)
    }

    /// Expands the tree to a location and returns the row to select (Expand to Open Folder,
    /// Expand to Current Folder): a pin equal to the folder wins unless the pins are folded, then a cloud root, then This
    /// Mac ▸ volume ▸ path components; virtual locations select their root. A folded section of the
    /// row unfolds for now.
    public func reveal(_ location: Location) async -> String? {
        guard let id = await locate(location) else { return nil }
        unfoldSection(of: id)
        return id
    }

    /// The root rows, and the rows below the headings.
    private var topRows: [NavigationNode] {
        rootNodes.flatMap { node in
            if case .heading = node.kind { children(of: node.id) } else { [node] }
        }
    }

    private func locate(_ location: Location) async -> String? {
        switch location {
        case .folder(let url):
            return await revealFolder(url.modelPath)
        case .storage(let view):
            return await revealFolder(view.folderPath)
        case .archive(let archive, let inner):
            guard var id = await revealFolder(archive.modelPath) else { return nil }
            for component in inner.split(separator: "/").map(String.init) {
                await expandAndWait(id)
                guard let child = children(of: id).first(where: { $0.item.name == component }) else { return id }
                id = child.id
            }
            return id
        case .home:
            return nodes[RootID.home] != nil ? RootID.home : (nodes[RootID.quickAccess] != nil ? RootID.quickAccess : nil)
        case .comparison:
            return nil
        case .gallery, .thisMac, .network, .trash, .libraries:
            return visibleNodeID(for: location) ?? topRows.first { $0.location == location }?.id
        case .library:
            guard nodes[RootID.libraries] != nil else { return nil }
            await expandAndWait(RootID.libraries)
            return children(of: RootID.libraries).first { $0.location == location }?.id
        case .tag, .allTags:
            let parent = nodes[RootID.tags] != nil ? RootID.tags : Self.nodeID(of: .tags)
            guard nodes[parent] != nil else { return nil }
            if !expandedIDs.contains(parent) { await expandAndWait(parent) }
            return children(of: parent).first { $0.location?.identityKey == location.identityKey }?.id
        case .networkHost:
            guard nodes[RootID.network] != nil else { return nil }
            await expandAndWait(RootID.network)
            return children(of: RootID.network).first { $0.location?.identityKey == location.identityKey }?.id
        case .servers(let group):
            guard let group, let id = nodeID(of: .group(group)), nodes[id] != nil else { return nil }
            return id
        case .device(let id, _):
            return nodes["device:" + id.rawValue] != nil ? "device:" + id.rawValue : nil
        case .search, .special:
            return nil
        }
    }

    private func revealFolder(_ path: String) async -> String? {
        let target = Location.normalizedPath(path)
        await waitUntilReady()
        // 1. A pin equal to the folder.
        let pinParent = pinsArea?.parentID
        let pinRows = pinParent.map { children(of: $0) } ?? rootNodes
        let pin = pinRows.first { $0.kind == .pin && $0.isAvailable && $0.folderURL?.modelPath == target }
        // Folded pins stay folded while the folder has another row.
        if let pin, pinParent.map(expandedIDs.contains) ?? true { return pin.id }
        // 2. A cloud root, 3. This Mac ▸ volume.
        let topRows = self.topRows
        var start: (id: String, root: String)?
        if let cloud = topRows.first(where: { $0.kind == .cloudRoot && (target == $0.item.url.modelPath || target.hasPrefix($0.item.url.modelPath + "/")) }) {
            start = (cloud.id, cloud.item.url.modelPath)
        } else if nodes[RootID.thisMac] != nil, let volume = app.volumes.volume(containing: URL(filePath: target)) {
            await expandAndWait(RootID.thisMac)
            let mount = volume.mountPoint.modelPath
            if let node = children(of: RootID.thisMac).first(where: { $0.kind == .volume && $0.item.url.modelPath == mount }) {
                start = (node.id, mount)
            }
        } else if let volume = app.volumes.volume(containing: URL(filePath: target)),
                  let node = topRows.first(where: { $0.kind == .volume && $0.item.url.modelPath == volume.mountPoint.modelPath }) {
            start = (node.id, volume.mountPoint.modelPath)
        }
        guard let start else { return pin?.id }
        guard target != start.root else { return start.id }
        let relative = start.root == "/" ? String(target.dropFirst()) : String(target.dropFirst(start.root.count + 1))
        var id = start.id
        for component in relative.split(separator: "/").map(String.init) {
            await expandAndWait(id)
            guard let child = children(of: id).first(where: { $0.item.name == component }) else { return id }
            id = child.id
        }
        send(.expansion)
        return id
    }

    /// Follows the active tab (PANE-020): with `navigation.pane.expandToOpenFolder` the tree
    /// expands to the tab's location; otherwise only a visible row is returned for highlighting.
    public func follow(_ location: Location) async -> String? {
        if app.settings[AppSettings.Keys.navigationPaneExpandToOpenFolder] { return await reveal(location) }
        return visibleNodeID(for: location)
    }
}

extension Location {
    /// The tag of a tag location.
    nonisolated var tagRef: TagRef? {
        if case .tag(let tag) = self { return tag }
        return nil
    }
}
