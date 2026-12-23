import ExplorerCore
import Foundation

/// Navigation, tab, view and pane announcements (A11Y-G028): medium priority, category
/// `navigation`, key = tab (or window for tab-strip events).
public final class NavigationAnnouncements {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Texts

    /// "Downloads, 42 items" / "Downloads, empty folder" / "Downloads, 42 items, 5 shown".
    public nonisolated static func navigationText(name: String, total: Int, shown: Int, isFiltered: Bool) -> String {
        if total == 0 { return loc("accessibility.navigation.empty \(name)") }
        let items = loc("accessibility.count.items \(total)")
        if isFiltered, shown != total {
            let shownText = loc("accessibility.count.shown \(shown)")
            return loc("accessibility.navigation.filtered \(name) \(items) \(shownText)")
        }
        return loc("accessibility.navigation.items \(name) \(items)")
    }

    /// "New tab, Home" / „Neuer Tab, Start“.
    ///
    /// A11Y-G028 defines the tab announcements and replaces the older announcement note of
    /// TAB-076 ("New tab added", "Tab closed"), which points to it: a new tab names its
    /// location, a closed tab names the tab that is selected now.
    public nonisolated static func newTabText(name: String) -> String { loc("accessibility.tab.new \(name)") }
    /// "Documents tab selected".
    public nonisolated static func tabSelectedText(name: String) -> String { loc("accessibility.tab.selected \(name)") }
    /// "Tab closed. Documents tab selected".
    public nonisolated static func tabClosedText(selectedName: String) -> String { loc("accessibility.tab.closed \(selectedName)") }
    /// "Tab moved to position 2 of 5".
    public nonisolated static func tabMovedText(position: Int, count: Int) -> String { loc("accessibility.tab.moved \(position) \(count)") }
    /// "Tab moved to new window".
    public nonisolated static var tabMovedToNewWindowText: String { loc("accessibility.tab.movedToNewWindow") }
    /// "Two folders side by side" / "One folder" (TAB-083).
    public nonisolated static func splitText(isOn: Bool) -> String { isOn ? loc("accessibility.split.on") : loc("accessibility.split.off") }
    /// "Reopened Downloads".
    public nonisolated static func reopenedText(name: String) -> String { loc("accessibility.tab.reopened \(name)") }
    /// "Large Icons view" / „Darstellung: Große Symbole“ (the command title of the layout).
    public nonisolated static func layoutText(_ layout: ViewLayout) -> String {
        loc("accessibility.view.layout \(CommandCatalog.title(of: layoutCommand(layout)))")
    }
    /// "Sorted by Size, descending".
    public nonisolated static func sortText(_ descriptor: ExplorerCore.SortDescriptor) -> String {
        let column = PropertyCatalog.descriptor(for: descriptor.key)?.title ?? descriptor.key.rawValue
        return descriptor.ascending ? loc("accessibility.view.sortedAscending \(column)") : loc("accessibility.view.sortedDescending \(column)")
    }
    /// "Grouped by Type" / "Not grouped".
    public nonisolated static func groupText(_ key: PropertyKey?) -> String {
        guard let key else { return loc("accessibility.view.notGrouped") }
        return loc("accessibility.view.grouped \(PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue)")
    }
    /// "All groups collapsed" / "All groups expanded".
    public nonisolated static func allGroupsText(collapsed: Bool) -> String {
        collapsed ? loc("accessibility.view.allGroupsCollapsed") : loc("accessibility.view.allGroupsExpanded")
    }
    /// "Hidden items shown" / "Hidden items hidden".
    public nonisolated static func hiddenItemsText(shown: Bool) -> String {
        shown ? loc("accessibility.view.hiddenShown") : loc("accessibility.view.hiddenHidden")
    }

    /// A pane of the window.
    public nonisolated enum Pane: String, Hashable, Sendable {
        case navigation, details, preview
    }

    /// "Preview pane shown" / „Vorschaubereich eingeblendet“.
    public nonisolated static func paneText(_ pane: Pane, shown: Bool) -> String {
        switch (pane, shown) {
        case (.navigation, true): loc("accessibility.pane.navigation.shown")
        case (.navigation, false): loc("accessibility.pane.navigation.hidden")
        case (.details, true): loc("accessibility.pane.details.shown")
        case (.details, false): loc("accessibility.pane.details.hidden")
        case (.preview, true): loc("accessibility.pane.preview.shown")
        case (.preview, false): loc("accessibility.pane.preview.hidden")
        }
    }

    /// The layout command of a layout (⌃⇧1 … ⌃⇧8).
    public nonisolated static func layoutCommand(_ layout: ViewLayout) -> CommandID {
        switch layout {
        case .extraLargeIcons: .viewLayoutExtraLargeIcons
        case .largeIcons: .viewLayoutLargeIcons
        case .mediumIcons: .viewLayoutMediumIcons
        case .smallIcons: .viewLayoutSmallIcons
        case .list: .viewLayoutList
        case .details: .viewLayoutDetails
        case .tiles: .viewLayoutTiles
        case .content: .viewLayoutContent
        }
    }

    // MARK: Posting

    private func post(_ text: String, tab: TabModel) {
        guard let window = tab.window else { return }
        app.announcements.announce(Announcement(category: .navigation, key: tab.id.uuidString, text: text, priority: .medium,
                                                scope: .tab(windowID: window.id, tabID: tab.id)))
    }

    private func post(_ text: String, window: WindowModel) {
        app.announcements.announce(Announcement(category: .navigation, key: window.id.uuidString, text: text, priority: .medium, scope: .window(window.id)))
    }

    /// A navigation finished (the first batch arrived). Searches announce their progress and
    /// results themselves (``SearchAnnouncements``, A11Y-G023).
    func navigationFinished(_ tab: TabModel) {
        if case .search = tab.location { return }
        let counts = tab.contents.counts
        post(Self.navigationText(name: tab.titleInfo.baseTitle, total: counts.unfiltered, shown: counts.visible, isFiltered: counts.isFiltered), tab: tab)
    }

    /// A tab opened.
    func tabOpened(_ tab: TabModel, in window: WindowModel) {
        post(Self.newTabText(name: tab.titleInfo.baseTitle), window: window)
    }

    /// The active tab changed.
    func tabSelected(_ tab: TabModel, in window: WindowModel) {
        post(Self.tabSelectedText(name: window.displayedTitle(of: tab).title), window: window)
    }

    /// A tab closed and another one is selected.
    func tabClosed(selecting tab: TabModel?, in window: WindowModel) {
        guard let tab else { return }
        post(Self.tabClosedText(selectedName: window.displayedTitle(of: tab).title), window: window)
    }

    /// A tab moved within the strip.
    func tabMoved(to index: Int, count: Int, in window: WindowModel) {
        post(Self.tabMovedText(position: index + 1, count: count), window: window)
    }

    /// A tab moved to a new window.
    func tabMovedToNewWindow(_ window: WindowModel) {
        post(Self.tabMovedToNewWindowText, window: window)
    }

    /// The second folder was switched on or off.
    func splitChanged(isOn: Bool, in window: WindowModel) {
        post(Self.splitText(isOn: isOn), window: window)
    }

    /// A workspace replaced the tabs (TAB-085).
    func workspaceOpened(_ name: String, in window: WindowModel) {
        post(loc("accessibility.workspace.opened \(name)"), window: window)
    }

    /// A closed tab or window was reopened.
    func reopened(name: String, window: WindowModel) {
        post(Self.reopenedText(name: name), window: window)
    }

    /// The view of a tab changed (layout, sort, grouping).
    func viewChanged(from old: ViewSettings, to new: ViewSettings, tab: TabModel) {
        if old.checkedLayout != new.checkedLayout {
            post(Self.layoutText(new.checkedLayout), tab: tab)
        } else if old.sort.first != new.sort.first, let first = new.sort.first {
            post(Self.sortText(first), tab: tab)
        } else if old.groupBy != new.groupBy {
            post(Self.groupText(new.groupBy), tab: tab)
        }
    }

    /// Hidden items were shown or hidden (every window).
    func hiddenItemsChanged(shown: Bool) {
        guard let window = app.keyWindow else { return }
        post(Self.hiddenItemsText(shown: shown), window: window)
    }
}

/// External folder change announcements (A11Y-G022): only external changes in the active tab's
/// folder, low priority, a 2 s coalescing window; "report.pdf added", "3 items added, 1
/// removed", finished browser downloads, "Focus moved to …"; after five consecutive busy windows
/// announcements pause for 30 s.
public final class FolderChangeAnnouncer {
    /// The coalescing window.
    public static let window: TimeInterval = 2
    /// The pause after five busy windows.
    public static let pause: TimeInterval = 30
    /// Busy windows before the pause.
    public static let busyWindowLimit = 5

    private struct Pending {
        var added: [FileItem] = []
        var removed: [FileItem] = []
        var focusMovedTo: FileItem?
    }

    private unowned let app: AppModel
    private var pending: [UUID: Pending] = [:]
    private var flushWork: [UUID: ScheduledWork] = [:]
    private var busyWindows: [UUID: Int] = [:]
    private var lastFlush: [UUID: TimeInterval] = [:]
    private var pausedUntil: [UUID: TimeInterval] = [:]

    init(app: AppModel) {
        self.app = app
    }

    /// The text of a coalesced change set.
    public nonisolated static func text(added: [FileItem], removed: [FileItem], focusMovedTo: FileItem?) -> String? {
        var parts: [String] = []
        let finishedDownloads = added.filter { item in
            removed.contains { $0.name == item.name + ".download" }
        }
        let remainingAdded = added.filter { item in !finishedDownloads.contains { $0.id == item.id } }
        let remainingRemoved = removed.filter { item in !finishedDownloads.contains { $0.name + ".download" == item.name } }
        if finishedDownloads.count == 1, let item = finishedDownloads.first {
            parts.append(loc("accessibility.folder.downloaded \(item.displayName)"))
        }
        switch (remainingAdded.count, remainingRemoved.count) {
        case (0, 0):
            break
        case (1, 0):
            parts.append(loc("accessibility.folder.added \(remainingAdded[0].displayName)"))
        case (0, 1):
            parts.append(loc("accessibility.folder.removed \(remainingRemoved[0].displayName)"))
        case (let added, 0):
            parts.append(loc("accessibility.folder.addedCount \(added)"))
        case (0, let removed):
            parts.append(loc("accessibility.folder.removedCount \(removed)"))
        case (let added, let removed):
            let addedText = loc("accessibility.folder.addedCount \(added)")
            parts.append(loc("accessibility.folder.addedAndRemoved \(addedText) \(removed)"))
        }
        if let focus = focusMovedTo {
            parts.append(loc("accessibility.folder.focusMoved \(focus.displayName)"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// "Folder is changing frequently. Announcements paused."
    public nonisolated static var pausedText: String { loc("accessibility.folder.paused") }

    /// Records an external change of a tab's folder.
    func record(_ change: ContentsChange, tab: TabModel) {
        guard tab.isActiveInWindow else { return }
        // Live search results are announced by ``SearchAnnouncements`` (A11Y-G023).
        if case .search = tab.location { return }
        var entry = pending[tab.id] ?? Pending()
        entry.added += change.addedIDs.compactMap { change.current.item(withID: $0) }
        entry.removed += change.removedIDs.compactMap { change.previous.table.item(withID: $0) }
        pending[tab.id] = entry
        schedule(tab)
    }

    /// The focused item disappeared and focus moved (the text ends with "Focus moved to …").
    func noteFocusMoved(to item: FileItem?, tab: TabModel?) {
        guard let tab, let item else { return }
        var entry = pending[tab.id] ?? Pending()
        entry.focusMovedTo = item
        pending[tab.id] = entry
        schedule(tab)
    }

    private func schedule(_ tab: TabModel) {
        guard flushWork[tab.id] == nil else { return }
        flushWork[tab.id] = app.scheduler.schedule(after: Self.window, tolerance: 0.1) { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.flush(tab)
        }
    }

    private func flush(_ tab: TabModel) {
        flushWork[tab.id] = nil
        guard let entry = pending.removeValue(forKey: tab.id), let window = tab.window else { return }
        let now = app.scheduler.now
        if let until = pausedUntil[tab.id], now < until { return }
        if let last = lastFlush[tab.id], now - last <= Self.window + 0.5 {
            busyWindows[tab.id, default: 0] += 1
        } else {
            busyWindows[tab.id] = 1
        }
        lastFlush[tab.id] = now
        let scope = AnnouncementScope.tab(windowID: window.id, tabID: tab.id)
        if busyWindows[tab.id, default: 0] >= Self.busyWindowLimit {
            busyWindows[tab.id] = 0
            pausedUntil[tab.id] = now + Self.pause
            app.announcements.announce(Announcement(category: .folderChanges, key: tab.id.uuidString, text: Self.pausedText, priority: .low, scope: scope))
            return
        }
        guard let text = Self.text(added: entry.added, removed: entry.removed, focusMovedTo: entry.focusMovedTo) else { return }
        app.announcements.announce(Announcement(category: .folderChanges, key: tab.id.uuidString, text: text, priority: .low, scope: scope))
    }
}
