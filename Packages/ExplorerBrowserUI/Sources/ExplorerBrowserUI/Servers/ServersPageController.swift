import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The overview of a group or of all servers (SRV-004): one row per server with its status and a
/// button per way in. Showing the page checks its servers once; nothing is checked in the
/// background (SRV-008).
///
/// The selection is the tab's selection, so the commands of the menus act on the selected server.
@MainActor
final class ServersPageController: NSViewController, BrowserLayout, ItemSurface {
    /// A row of the table.
    enum Row: Equatable {
        case group(ServerGroup?)
        case server(ServerEntry)

        /// The entry the row stands for, whatever its details are.
        var identity: UUID? {
            switch self {
            case .group(let group): group?.id
            case .server(let server): server.id
            }
        }
    }

    private weak var context: BrowserContext?
    private let container = ComparisonContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    private let browserScrollView = BrowserScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    let table = ComparisonTableView.make(identifier: "servers.list", label: loc("servers.page.label"))
    /// What the page says without servers.
    let message = EmptyStateView(content: .init(title: ""))
    private(set) var rows: [Row] = []
    private var buttonsWidth: CGFloat = 0
    private var tracker: ObservationTracker?
    private var isUpdatingSelection = false
    /// The servers checked since the page came to the front, with what was checked.
    private var checked: [UUID: ServerEntry] = [:]
    private var checkedLocation: Location?

    // MARK: BrowserLayout

    var family: BrowserLayoutFamily { .servers }
    var viewController: NSViewController { self }
    var surface: any ItemSurface { self }
    var itemView: NSView { table }
    var scrollView: NSScrollView { browserScrollView }
    var contentInsetsForOverlays: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
    var initialFirstResponder: NSView { table }
    var keyViews: [NSView] { [table] }

    override func loadView() {
        browserScrollView.hasVerticalScroller = true
        browserScrollView.hasHorizontalScroller = false
        browserScrollView.autohidesScrollers = true
        browserScrollView.borderType = .noBorder
        browserScrollView.drawsBackground = true
        browserScrollView.backgroundColor = Theme.contentBackground
        browserScrollView.automaticallyAdjustsContentInsets = false
        table.style = .inset
        // The commands act on one server at a time.
        table.allowsMultipleSelection = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.onKey = { [weak self] chord, event in self?.handleKey(chord, event: event) ?? false }
        table.onMenu = { [weak self] row, event in self?.showMenu(row: row, event: event) }
        browserScrollView.documentView = table
        container.setAccessibilityElement(false)
        container.onLayout = { [weak self] in self?.arrange() }
        container.addSubview(browserScrollView)
        container.addSubview(message)
        message.isHidden = true
        view = container
    }

    func attach(to context: BrowserContext) {
        loadViewIfNeeded()
        self.context = context
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    func detach() {
        tracker?.invalidate()
        tracker = nil
        context = nil
    }

    isolated deinit { tracker?.invalidate() }

    private func arrange() {
        browserScrollView.frame = container.bounds
        message.frame = container.bounds
        let width = browserScrollView.contentView.bounds.width
        table.tableColumns.first?.width = max(0, width - 32)
        table.setFrameSize(NSSize(width: width, height: table.frame.height))
    }

    // MARK: Showing the servers

    /// The rows of an overview: the servers of a group, or every group with its servers and then
    /// the servers without one.
    static func rows(of list: ServerList, group: UUID?) -> [Row] {
        if let group { return list.servers(in: group).map(Row.server) }
        let ungrouped = list.servers(in: nil).map(Row.server)
        guard !list.groups.isEmpty else { return ungrouped }
        return list.groups.flatMap { [Row.group($0)] + list.servers(in: $0.id).map(Row.server) } + (ungrouped.isEmpty ? [] : [.group(nil)] + ungrouped)
    }

    private var group: UUID? {
        if case .servers(let group)? = context?.tab.location { group } else { nil }
    }

    private func update() {
        guard let context, case .servers(let group) = context.tab.location else { return }
        let center = context.app.servers
        let list = center.list
        let new = Self.rows(of: list, group: group)
        let typography = context.environment.typography
        let servers = new.compactMap { if case .server(let server) = $0 { server } else { nil } }
        buttonsWidth = servers.map { ServerRowView.buttonsWidth(of: $0, typography: typography) }.max() ?? 0
        let isSameRows = new.map(\.identity) == rows.map(\.identity) && new.count == table.numberOfRows
        rows = new
        if isSameRows {
            table.enumerateAvailableRowViews { view, row in self.fill(view.view(atColumn: 0) as? NSView, row: row) }
        } else {
            isUpdatingSelection = true
            table.reloadData()
            isUpdatingSelection = false
        }
        updateSelection()
        showMessage(isEmpty: servers.isEmpty, group: group.flatMap(list.group), hasGroups: !list.groups.isEmpty)
        checkShownServers(servers, at: context.tab.location)
    }

    private func showMessage(isEmpty: Bool, group: ServerGroup?, hasGroups: Bool) {
        // Groups without servers stay visible in the overview of all servers.
        let shows = isEmpty && (group != nil || !hasGroups)
        message.isHidden = !shows
        browserScrollView.isHidden = shows
        guard shows, let context else { return }
        message.typography = context.environment.typography
        var actions = [EmptyStateView.Action(title: CommandCatalog.title(of: .serverNew)) { [weak context] in context?.sendPaneCommand(.serverNew) }]
        if group == nil {
            actions.append(.init(title: CommandCatalog.title(of: .serverImportSSH)) { [weak context] in context?.sendPaneCommand(.serverImportSSH) })
        }
        message.content = .init(title: group == nil ? loc("servers.page.empty") : loc("servers.page.emptyGroup"),
                                message: group == nil ? loc("servers.page.empty.message") : nil, symbolName: "server.rack", actions: actions)
    }

    /// Checks the servers when the page comes to the front, and those that are new or have
    /// another address since.
    private func checkShownServers(_ servers: [ServerEntry], at location: Location) {
        guard let context, context.tab.activityTier == .foreground else {
            checked = [:]
            return
        }
        if checkedLocation != location { checked = [:] }
        checkedLocation = location
        let unchecked = servers.filter { checked[$0.id]?.address != $0.address || checked[$0.id]?.ways != $0.ways }
        guard !unchecked.isEmpty else { return }
        for server in unchecked { checked[server.id] = server }
        context.app.servers.check(unchecked)
    }

    private func fill(_ view: NSView?, row: Int) {
        guard let context, rows.indices.contains(row) else { return }
        let typography = context.environment.typography
        let accessibility = context.environment.accessibility
        let palette = Theme.Palette(increasesTextContrast: accessibility.increasesTextContrast, increasesContrast: accessibility.increasesContrast)
        switch rows[row] {
        case .group(let group):
            (view as? ServerGroupRowView)?.show(title: group?.name ?? loc("servers.page.withoutGroup"), typography: typography, palette: palette)
        case .server(let server):
            guard let view = view as? ServerRowView else { return }
            view.show(.init(server: server, status: context.app.servers.status(of: server), buttonsWidth: buttonsWidth, typography: typography, palette: palette))
            view.onConnect = { [weak self] way in self?.connect(to: server, over: way) }
            view.onMore = { [weak self] _, button in self?.showWays(of: server, below: button) }
        }
    }

    // MARK: Selection

    private func item(atRow row: Int) -> FileItem? {
        guard rows.indices.contains(row), case .server(let server) = rows[row] else { return nil }
        return ServerItems.item(for: server)
    }

    private func row(of id: ItemID) -> Int? { rows.indices.first { item(atRow: $0)?.id == id } }

    private func updateSelection() {
        guard let context else { return }
        let selected = context.tab.selection.selectedIDs
        let indexes = IndexSet(rows.indices.filter { row in item(atRow: row).map { selected.contains($0.id) } ?? false }.prefix(1))
        guard indexes != table.selectedRowIndexes else { return }
        isUpdatingSelection = true
        table.selectRowIndexes(indexes, byExtendingSelection: false)
        isUpdatingSelection = false
    }

    // MARK: Opening

    private func connect(to server: ServerEntry, over way: ServerWay) {
        context?.sendPaneCommand(.serverOpen, clickedItem: ServerItems.item(for: way, of: server))
    }

    @objc private func doubleClicked() {
        let row = table.clickedRow
        guard rows.indices.contains(row) else { return }
        if let event = NSApp.currentEvent, let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ServerRowView,
           view.isButton(at: view.convert(event.locationInWindow, from: nil)) { return }
        open(row: row)
    }

    /// Opens a row: a server connects over its default way, a group shows its overview.
    func open(row: Int) {
        guard let context, rows.indices.contains(row) else { return }
        switch rows[row] {
        case .group(let group?): context.sendPaneCommand(.serverOpen, clickedItem: ServerItems.item(for: group))
        case .group(nil): break
        case .server(let server): context.sendPaneCommand(.serverOpen, clickedItem: ServerItems.item(for: server))
        }
    }

    // MARK: Keyboard

    /// ↩ connects, F2 renames, ⌫ with ⌘ and ⌦ remove; the other list keys run their commands.
    private func handleKey(_ chord: KeyChord, event: NSEvent) -> Bool {
        guard let context else { return false }
        let row = table.selectedRow
        func run(_ command: CommandID) -> Bool {
            guard let item = item(atRow: row) else { return true }
            context.sendPaneCommand(command, clickedItem: item)
            return true
        }
        switch chord.key {
        case .return where chord.modifiers.isEmpty, .enter where chord.modifiers.isEmpty, .downArrow where chord.modifiers == [.command]:
            return run(.serverOpen)
        case .delete where chord.modifiers == [.command], .forwardDelete where chord.modifiers.isEmpty:
            return run(.serverRemove)
        case .menu,
             .function(10) where chord.modifiers == [.shift]:
            showMenu(row: row, event: nil)
            return true
        case .upArrow where chord.modifiers.isEmpty, .downArrow where chord.modifiers.isEmpty, .pageUp, .pageDown, .home, .end, .space:
            return false
        default:
            switch context.keys.responderCommand(for: chord) {
            case .fileRename?: return run(.serverRename)
            case .fileMoveToTrash?, .fileDeletePermanently?: return run(.serverRemove)
            case let command?:
                context.send(command, modifiers: CommandModifiers(event.modifierFlags))
                return true
            case nil: return false
            }
        }
    }

    // MARK: Menus

    private func showMenu(row: Int, event: NSEvent?) {
        guard let context else { return }
        if rows.indices.contains(row), case .group(let group) = rows[row] {
            guard let event else { return }
            context.menus.presentKind(group == nil ? .serversHeader : .serverGroup, clickedItem: group.map(ServerItems.item(for:)), invocation: .mouse(event), in: table)
        } else if let event {
            context.menus.presentMenu(for: event, hit: item(atRow: row).map { .item($0.id, .name) } ?? .background)
        } else {
            context.menus.presentForFocusedItem(modifiers: [])
        }
    }

    /// The menu of all ways, below the button that stands for those without room.
    private func showWays(of server: ServerEntry, below button: NSView) {
        guard let context else { return }
        let menu = makeWaysMenu(of: server)
        let point = NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 2 : -2)
        if let popper = context.environment.menuPopper { popper.popUp(menu, at: point, in: button, highlightsFirstItem: false) } else { menu.popUp(positioning: nil, at: point, in: button) }
    }

    func makeWaysMenu(of server: ServerEntry) -> NSMenu {
        let menu = NSMenu()
        for way in server.usableWays {
            let item = ComparisonMenuAction.item(title: server.title(of: way)) { [weak self] in self?.connect(to: server, over: way) }
            item.image = SymbolCatalog.image(way.kind.symbolName)
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Changes of the tab

    func contentsDidChange(_ change: ContentsChange) { updateSelection() }

    func viewSettingsDidChange() {
        table.reloadData()
        update()
    }

    func invalidateAppearance(of ids: Set<ItemID>) {}

    // MARK: ItemSurface

    var visibleItemIDs: [ItemID] {
        let range = table.rows(in: table.visibleRect)
        return (range.location ..< range.location + range.length).compactMap { item(atRow: $0)?.id }
    }

    var scrollAnchor: NavigationHistory.ScrollAnchor? { nil }
    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor) {}
    func reveal(_ ids: [ItemID], position: ScrollPosition) { if let row = ids.lazy.compactMap(row(of:)).first { table.scrollRowToVisible(row) } }
    func renameHost(for id: ItemID) -> (any RenameEditorHost)? { nil }
    func sizeColumnsToFit() {}
    func iconImage(of id: ItemID) -> NSImage? { nil }
    func isNameTruncated(_ id: ItemID) -> Bool { false }
    func setEmptyStateAccessibility(label: String?, value: String?) {}
    var displayOrder: [ItemID]? { rows.indices.compactMap { item(atRow: $0)?.id } }

    func hit(at point: NSPoint) -> ItemHit {
        item(atRow: table.row(at: point)).map { .item($0.id, .name) } ?? .background
    }

    func frame(of stop: ItemStop) -> NSRect? { stop.itemID.flatMap(row(of:)).map(table.rect(ofRow:)) }
    func iconFrame(of id: ItemID) -> NSRect? { nil }
    func items(intersecting rect: NSRect) -> [ItemID] { [] }
    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop? { nil }
    func scroll(toVisible stop: ItemStop, position: ScrollPosition) { if let id = stop.itemID { reveal([id], position: position) } }
    var focusedGroupID: String?
    var showsKeyboardFocus = false
    func selectionDidChange() { updateSelection() }
}

extension ServersPageController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard let context, rows.indices.contains(row) else { return 48 }
        let typography = context.environment.typography
        if case .group = rows[row] { return (typography.lineHeight(.secondary) + 12).rounded() }
        return max(44 * CGFloat(typography.scale), typography.lineHeight(.headline) + typography.lineHeight(.secondary) + 14).rounded()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let view: NSView
        if case .group = rows[row] {
            view = tableView.makeView(withIdentifier: .init("serverGroup"), owner: nil) ?? ServerGroupRowView()
            view.identifier = .init("serverGroup")
        } else {
            view = tableView.makeView(withIdentifier: .init("server"), owner: nil) ?? ServerRowView()
            view.identifier = .init("server")
        }
        fill(view, row: row)
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { item(atRow: row) != nil }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? { item(atRow: row)?.name }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingSelection, let context else { return }
        if let item = item(atRow: table.selectedRow) { context.tab.selection.select(item.id) } else { context.tab.selection.selectNone() }
    }
}
