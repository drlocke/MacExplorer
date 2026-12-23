import ExplorerCore
import Foundation
import Observation

/// Where new tabs go (TAB-003): `general.tabs.newTabPosition` plus the fixed exceptions.
public nonisolated enum TabInsertionPolicy: Hashable, Sendable {
    /// After the last tab (Windows, default).
    case end
    /// Right of the active tab; several tabs opened in a row from the same tab keep their order.
    case afterCurrent
    /// Right after a given tab (Duplicate Tab, TAB-009).
    case after(UUID)
    /// At an index (Reopen Closed Tab uses the original index, merges the drop index).
    case index(Int)

    /// The policy of the setting.
    public init(setting: AppSettings.NewTabPosition) {
        self = setting == .afterCurrent ? .afterCurrent : .end
    }
}

/// Why a window or tab closed: placement recording (TABS-G3), the reopen stack (TAB-080) and the
/// session tell a user's close from tabs dragged away and from the app quitting.
public nonisolated enum CloseReason: String, Hashable, Sendable, CaseIterable {
    /// The user closed it (⌘W, the close button, Close Window, Close Other Tabs): it goes onto
    /// the reopen stack and leaves the session.
    case user
    /// Its last tab was dragged into another window or a new window (TAB-018, TAB-043): nothing
    /// goes onto the reopen stack, the tabs live on.
    case tabsMovedOut
    /// The app quits (after ``AppModel/applicationWillTerminate()``): the session keeps the
    /// window and nothing goes onto the reopen stack.
    case appQuit
    /// The app replaced it (an untouched start window replaced by Reopen Windows, TAB-072):
    /// nothing goes onto the reopen stack.
    case system
}

/// One browser window (TAB-001 … TAB-080): its tabs in strip order, the active tab, pane widths
/// (visibility is global, B.3.1), placements, and the titles of its tabs and itself.
@Observable
public final class WindowModel: Identifiable {
    /// The window identity (stable across launches).
    public let id: UUID
    /// The app (held strongly: tasks of the window may outlive it).
    @ObservationIgnored public let app: AppModel
    /// The tabs in strip order.
    public private(set) var tabs: [TabModel] = []
    /// The active tab's identity.
    public private(set) var activeTabID: UUID?
    /// The navigation pane width of this window (B.3.2).
    public var navigationPaneWidth: Double?
    /// The details or preview pane width.
    public var rightPaneWidth: Double?
    /// The search field width.
    public var searchFieldWidth: Double?
    /// Placements per display arrangement (TABS-G3).
    public var placements: WindowState.PlacementMemory
    /// The display the window was moved away from (TABS-G5).
    public var displacedFrom: String?
    /// The workspace shown in this window (TAB-085); it stays set while the user changes tabs.
    public internal(set) var workspaceID: UUID?
    /// Restore order (0 = frontmost).
    public var zOrder: Int
    /// The displayed tab titles with their suffixes (TABS-G17).
    public private(set) var displayedTitles: [UUID: DisplayedTabTitle] = [:]
    /// The window title (TAB-048, TABS-G18).
    public private(set) var title = ""
    /// `NSWindow.representedURL`: the active tab's folder, `nil` for virtual locations.
    public private(set) var representedURL: URL?
    /// Whether the window is visible (occlusion visible, not minimized; TABS-G10).
    public private(set) var isVisible = true
    /// Whether the window is minimized.
    public private(set) var isMiniaturized = false
    /// A prepared window the user has not seen yet (the spare window of ⌘N, VIEWS-G221): not in
    /// ``AppModel/windows``, the session, the window titles or the announcements until
    /// ``AppModel/adoptSpare(_:at:selecting:origin:)``.
    public internal(set) var isSpare = false
    /// Why the window closed, `nil` while it is open (``AppModel/onWindowClosed`` reads it).
    public internal(set) var closeReason: CloseReason?
    /// The spring-loading session of the window (NAV-G010 … NAV-G014).
    public let spring: SpringSessionCoordinator

    /// The window chrome (address bar, tab strip, search field), set by ChromeUI.
    @ObservationIgnored public weak var chrome: (any ChromeControlling)?
    /// Quick Look and the preview pane of the window.
    @ObservationIgnored public weak var preview: (any PreviewControlling)?

    @ObservationIgnored private var insertionAnchor: (tabID: UUID, lastIndex: Int)?
    @ObservationIgnored private var storageNavigationTree: NavigationTreeModel?

    /// The navigation pane's tree of the window (PANE-002 … PANE-037), created on first use by
    /// the navigation pane; it follows the active tab's expansion (B.3.3).
    public var navigationTree: NavigationTreeModel {
        if let storageNavigationTree { return storageNavigationTree }
        let tree = NavigationTreeModel(app: app, window: self)
        storageNavigationTree = tree
        return tree
    }

    /// Releases the cached children of collapsed nodes of the navigation tree and of the tabs'
    /// inline expansions (critical memory pressure, VIEWS-G284); nothing is created for it.
    func releaseCollapsedTreeNodes() {
        storageNavigationTree?.tree.releaseCollapsedNodes()
        for tab in allTabs { tab.releaseCollapsedExpansionNodes() }
    }

    /// The window's effective visibility changed (the activity controller): the navigation
    /// tree polls network folders only while the window is visible (TABS-G12).
    func effectiveVisibilityChanged(_ visible: Bool) {
        storageNavigationTree?.windowVisibilityChanged(isVisible: visible)
    }

    init(state: WindowState, app: AppModel) {
        id = state.id
        self.app = app
        navigationPaneWidth = state.navigationPaneWidth
        rightPaneWidth = state.rightPaneWidth
        searchFieldWidth = state.searchFieldWidth
        placements = state.placements
        displacedFrom = state.displacedFrom
        workspaceID = state.workspaceID
        zOrder = state.zOrder
        spring = SpringSessionCoordinator(app: app)
        spring.window = self
        for tabState in state.tabs {
            let tab = TabModel(state: tabState, app: app)
            tab.window = self
            tabs.append(tab)
        }
        activeTabID = state.selectedTab?.id
        activeTab?.isActiveInWindow = true
        refreshTitles()
    }

    // MARK: Reading

    /// The active tab of the strip.
    public var activeStripTab: TabModel? { tabs.first { $0.id == activeTabID } ?? tabs.first }
    /// The active folder: the active tab, or the active side of a tab with two folders (TAB-083).
    /// The address bar, the commands and the panes act on it.
    public var activeTab: TabModel? { activeStripTab?.focusedSide }
    /// The index of the active tab.
    public var activeIndex: Int? { tabs.firstIndex { $0.id == activeTabID } }
    /// A tab, or the second folder of one, by identity.
    public func tab(withID id: UUID) -> TabModel? {
        if let tab = tabs.first(where: { $0.id == id }) { return tab }
        for tab in tabs { if let companion = tab.split?.companion, companion.id == id { return companion } }
        return nil
    }
    /// The displayed title of a tab.
    public func displayedTitle(of tab: TabModel) -> DisplayedTabTitle {
        displayedTitles[tab.id] ?? app.titles.title(of: tab)
    }
    /// Whether the tab bar is shown (`general.tabs.alwaysShowTabBar`, or more than one tab).
    public var showsTabBar: Bool { app.settings[AppSettings.Keys.generalTabsAlwaysShowTabBar] || tabs.count > 1 }

    /// The state for `session.json`.
    public func makeState() -> WindowState {
        WindowState(id: id, placements: placements, tabs: tabs.map { $0.makeState() }, selectedTabID: activeTabID,
                    navigationPaneWidth: navigationPaneWidth, rightPaneWidth: rightPaneWidth, searchFieldWidth: searchFieldWidth,
                    zOrder: zOrder, displacedFrom: displacedFrom, workspaceID: workspaceID)
    }

    // MARK: Opening tabs

    /// The index for a new tab under a policy (TAB-003).
    public func insertionIndex(for policy: TabInsertionPolicy) -> Int {
        switch policy {
        case .end:
            return tabs.count
        case .index(let index):
            return min(max(index, 0), tabs.count)
        case .after(let tabID):
            return (tabs.firstIndex { $0.id == tabID }).map { $0 + 1 } ?? tabs.count
        case .afterCurrent:
            guard let active = activeTabID, let activeIndex else { return tabs.count }
            if let anchor = insertionAnchor, anchor.tabID == active, anchor.lastIndex < tabs.count {
                return anchor.lastIndex + 1
            }
            return activeIndex + 1
        }
    }

    /// Opens a tab at a location (⌘T, Open in New Tab, middle-click, TAB-002/TAB-003).
    ///
    /// - Parameters:
    ///   - location: the location.
    ///   - policy: where the tab goes; `nil` = `general.tabs.newTabPosition`.
    ///   - activate: whether the tab becomes active (D-32: yes, unless opened in the background).
    ///   - selecting: items to select after loading.
    ///   - history: a history to start with (Duplicate Tab, Reopen); `nil` = a fresh history.
    @discardableResult
    public func openTab(at location: Location, policy: TabInsertionPolicy? = nil, activate: Bool = true, selecting: [ItemID] = [],
                        origin: NavigationOrigin = .user) -> TabModel {
        var state = TabState(location: location)
        if !selecting.isEmpty {
            state.history.updateCurrentViewState(NavigationHistory.ViewState(selection: selecting, focusedItem: selecting.first))
        }
        if let current = activeTab { state.navigationPaneExpansion = current.navigationPaneExpansion }
        let token = ModelSignposts.begin(.tabOpen, "new")
        defer { ModelSignposts.end(token) }
        let tab = TabModel(state: state, app: app)
        tab.start(origin: origin)
        insert(tab, policy: policy ?? TabInsertionPolicy(setting: app.settings[AppSettings.Keys.generalTabsNewTabPosition]), activate: activate)
        app.navigationAnnouncements.tabOpened(tab, in: self)
        return tab
    }

    /// ⌘T, the `+` button (TAB-002): a new active tab at `general.newTabOpens` — the start
    /// location or the active tab's location — with the navigation-pane expansion of the tab it
    /// was opened from.
    @discardableResult
    public func newTab() async -> TabModel {
        let location: Location
        if app.settings[AppSettings.Keys.generalNewTabOpens] == .currentFolder, let current = activeTab?.location {
            location = current
        } else {
            location = await app.startLocations.resolve().location
        }
        return openTab(at: location, activate: true)
    }

    /// Inserts a tab from a state (duplicate, reopen, move between windows).
    @discardableResult
    func insert(state: TabState, policy: TabInsertionPolicy, activate: Bool) -> TabModel {
        let tab = TabModel(state: state, app: app)
        insert(tab, policy: policy, activate: activate)
        return tab
    }

    /// Inserts an existing tab (moved from another window, NAV-083: it keeps its history).
    func insert(_ tab: TabModel, policy: TabInsertionPolicy, activate: Bool) {
        let index = insertionIndex(for: policy)
        let sourceTab = activeTabID
        tabs.insert(tab, at: index)
        tab.window = self
        if case .afterCurrent = policy, let sourceTab { insertionAnchor = (sourceTab, index) }
        if activate { select(tab) } else { app.activity.recompute() }
        refreshTitles()
        app.sessionDidChange()
    }

    /// Duplicate Tab (TAB-009): right after the source, active, with the full history and view
    /// states; the copy shares the source's directory model.
    @discardableResult
    public func duplicateTab(_ tab: TabModel) -> TabModel {
        let tab = tab.stripTab
        let copy = insert(state: tab.duplicatedState(), policy: .after(tab.id), activate: true)
        copy.start()
        return copy
    }

    // MARK: Selecting

    /// Activates a tab. The second folder of a tab activates its tab and becomes the active
    /// side; a tab of the strip keeps the side that was active in it.
    public func select(_ tab: TabModel) {
        if let host = tab.host {
            select(host)
            focusSide(tab)
            return
        }
        guard tabs.contains(where: { $0 === tab }) else { return }
        let changed = activeTabID != tab.id
        if changed, let anchor = insertionAnchor, anchor.tabID != tab.id { insertionAnchor = nil }
        activeStripTab?.isActiveInWindow = false
        activeTabID = tab.id
        tab.isActiveInWindow = true
        if changed {
            app.activity.tabActivated(tab)
            app.announcements.activeTabs[id] = tab.focusedSide.id
            refreshTitles()
            chrome?.revealTab(tab.id)
            if let tree = storageNavigationTree {
                let expansion = tab.focusedSide.navigationPaneExpansion
                Task { await tree.adoptExpansion(expansion) }
            }
        }
    }

    /// Activates a tab and announces it (⌃⇥, ⌘1…⌘9).
    public func selectAndAnnounce(_ tab: TabModel) {
        select(tab)
        app.navigationAnnouncements.tabSelected(tab, in: self)
    }

    /// ⌃⇥ / ⌃⇧⇥: the next or previous tab (wraps around).
    public func selectAdjacentTab(forward: Bool) {
        guard tabs.count > 1, let index = activeIndex else { return }
        guard let next = TabSelectionRules.adjacentIndex(from: index, count: tabs.count, forward: forward) else { return }
        selectAndAnnounce(tabs[next])
    }

    /// ⌘1…⌘9 (⌘9 = last tab with `keyboard.commandNineSelectsLastTab`).
    public func selectTab(number: Int) {
        guard let index = TabSelectionRules.index(forShortcutNumber: number, count: tabs.count,
                                                  ninthSelectsLast: app.settings[AppSettings.Keys.keyboardCommandNineSelectsLastTab]) else { return }
        selectAndAnnounce(tabs[index])
    }

    // MARK: Closing

    /// Closes a tab; the last tab closes the window (TAB-005). The tab goes onto the reopen stack.
    public func closeTab(_ tab: TabModel) {
        closeTab(tab, reason: .user)
    }

    /// Closes a tab for a reason: only a user's close goes onto the reopen stack; the last tab
    /// closes the window with the same reason.
    public func closeTab(_ tab: TabModel, reason: CloseReason) {
        let tab = tab.stripTab
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        if tabs.count == 1 {
            app.closeWindow(self, reason: reason)
            return
        }
        if reason == .user { app.closedItems.push(.tab(tab.makeState(), windowID: id, index: index)) }
        remove(at: [index], reason: reason)
        app.navigationAnnouncements.tabClosed(selecting: activeTab, in: self)
    }

    /// Close Other Tabs (TAB-045): one reopen entry for the batch.
    public func closeOtherTabs(except keep: TabModel) {
        let keep = keep.stripTab
        let indices = tabs.indices.filter { tabs[$0] !== keep }
        guard !indices.isEmpty else { return }
        app.closedItems.push(.tabs(indices.map { tabs[$0].makeState() }, windowID: id, indices: indices))
        remove(at: indices, reason: .user)
        select(keep)
    }

    /// Close Tabs to the Right (TAB-046).
    public func closeTabsToRight(of tab: TabModel) {
        let tab = tab.stripTab
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let indices = Array((index + 1)..<tabs.count)
        guard !indices.isEmpty else { return }
        app.closedItems.push(.tabs(indices.map { tabs[$0].makeState() }, windowID: id, indices: indices))
        remove(at: indices, reason: .user)
    }

    private func remove(at indices: [Int], reason: CloseReason) {
        let activeIndex = self.activeIndex ?? 0
        let removedActive = indices.contains(activeIndex)
        let next = TabSelectionRules.nextSelection(afterRemoving: Set(indices), count: tabs.count, selected: activeIndex)
        let survivors = tabs.indices.filter { !indices.contains($0) }
        let nextTab = next.flatMap { survivors.indices.contains($0) ? tabs[survivors[$0]] : nil }
        for index in indices.sorted(by: >) {
            let tab = tabs.remove(at: index)
            tab.isActiveInWindow = false
            tab.closeReason = reason
            tab.close()
        }
        if removedActive || activeTabID.flatMap(tab(withID:)) == nil {
            if let nextTab { select(nextTab) } else if let first = tabs.first { select(first) }
        }
        app.activity.recompute()
        refreshTitles()
        app.sessionDidChange()
    }

    /// The kept side of a split takes the place of its tab in the strip.
    func replaceStripTab(_ old: TabModel, with new: TabModel) {
        guard let index = tabs.firstIndex(where: { $0 === old }) else { return }
        tabs[index] = new
        if activeTabID == old.id { activeTabID = new.id }
    }

    /// Replaces every tab (a workspace opens); the old ones close.
    func replaceTabs(with replacements: [TabModel], selecting index: Int) {
        guard !replacements.isEmpty else { return }
        let old = tabs
        activeStripTab?.isActiveInWindow = false
        insertionAnchor = nil
        activeTabID = nil
        tabs = replacements
        for tab in replacements { tab.window = self }
        select(replacements[min(max(index, 0), replacements.count - 1)])
        for tab in old {
            tab.isActiveInWindow = false
            tab.closeReason = .user
            tab.close()
        }
        app.activity.recompute()
        refreshTitles()
        app.sessionDidChange()
    }

    /// Detaches a tab without closing it (drag to another window, Move Tab to New Window).
    func detach(_ tab: TabModel) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let activeIndex = self.activeIndex ?? 0
        let next = TabSelectionRules.nextSelection(afterRemoving: [index], count: tabs.count, selected: activeIndex)
        tabs.remove(at: index)
        tab.isActiveInWindow = false
        if activeTabID == tab.id {
            activeTabID = nil
            if let next, tabs.indices.contains(next) { select(tabs[next]) } else if let first = tabs.first { select(first) }
        }
        refreshTitles()
    }

    // MARK: Moving

    /// Moves a tab within the strip (drag, Move Tab Left/Right).
    public func moveTab(_ tab: TabModel, to newIndex: Int) {
        let tab = tab.stripTab
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let target = min(max(newIndex, 0), tabs.count - 1)
        guard target != index else { return }
        tabs.remove(at: index)
        tabs.insert(tab, at: target)
        app.navigationAnnouncements.tabMoved(to: target, count: tabs.count, in: self)
        app.sessionDidChange()
    }

    /// Move Tab to New Window (TAB-043): the same tab object keeps its history (NAV-083).
    @discardableResult
    public func moveTabToNewWindow(_ tab: TabModel) -> WindowModel? {
        let tab = tab.stripTab
        guard tabs.count > 1 else { return nil }
        detach(tab)
        let window = app.makeWindow(with: [tab])
        app.navigationAnnouncements.tabMovedToNewWindow(window)
        return window
    }

    // MARK: Visibility (TABS-G10)

    /// The window's occlusion or minimized state changed.
    public func setVisibility(visible: Bool, miniaturized: Bool) {
        guard visible != isVisible || miniaturized != isMiniaturized else { return }
        isVisible = visible
        isMiniaturized = miniaturized
        app.activity.windowVisibilityChanged(self)
    }

    // MARK: Titles

    /// Recomputes the tab titles, the window title and the session (a tab navigated).
    func tabTitlesChanged() {
        refreshTitles()
        app.sessionDidChange()
    }

    func refreshTitles() {
        displayedTitles = app.titles.displayedTitles(of: tabs)
        app.windowTitles.update()
    }

    func setWindowTitle(_ title: String, representedURL: URL?) {
        if self.title != title { self.title = title }
        if self.representedURL != representedURL { self.representedURL = representedURL }
    }

    /// Closes every tab's resources (the window closed).
    func closeAllTabs(reason: CloseReason = .system) {
        for tab in tabs {
            tab.closeReason = reason
            tab.close()
        }
        spring.windowWillClose()
        storageNavigationTree?.tearDown()
        storageNavigationTree = nil
    }
}
