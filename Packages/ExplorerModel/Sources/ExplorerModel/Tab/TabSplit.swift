import ExplorerCore
import Foundation
import Observation

/// The second folder of a tab that shows two folders side by side (TAB-083).
///
/// The tab in the strip (the host) owns the split; the ``companion`` is a full ``TabModel`` with
/// its own history, selection, search and view, but it is not a tab of its own: it moves,
/// closes, duplicates and restores with its host.
@Observable
public final class TabSplit {
    /// The second folder.
    public let companion: TabModel
    /// Whether the companion is on the leading side (after Swap Sides).
    public internal(set) var companionIsLeading: Bool
    /// Whether the companion is the active side.
    public internal(set) var companionIsFocused: Bool
    /// The width share of the leading side.
    public internal(set) var fraction: Double

    init(state: TabState.Split, host: TabModel) {
        companion = TabModel(state: state.companion, app: host.app)
        companionIsLeading = state.companionIsLeading
        companionIsFocused = state.companionIsFocused
        fraction = state.fraction
        companion.host = host
        companion.window = host.window
        companion.isActiveInWindow = host.isActiveInWindow
    }

    /// The state for `session.json`.
    var state: TabState.Split {
        TabState.Split(companion: companion.makeState(), companionIsLeading: companionIsLeading, companionIsFocused: companionIsFocused, fraction: fraction)
    }
}

public extension TabModel {
    /// The tab in the strip this folder belongs to: itself, or the host of a second folder.
    var stripTab: TabModel { host ?? self }

    /// The folders the tab shows, leading side first (one without a split).
    var sides: [TabModel] {
        let host = stripTab
        guard let split = host.split else { return [host] }
        return split.companionIsLeading ? [split.companion, host] : [host, split.companion]
    }

    /// The side of the tab that commands, the address bar and the panes act on.
    var focusedSide: TabModel {
        let host = stripTab
        guard let split = host.split, split.companionIsFocused else { return host }
        return split.companion
    }

    /// The folder beside this one, `nil` without a split.
    var otherSide: TabModel? {
        guard let split = stripTab.split else { return nil }
        return self === split.companion ? stripTab : split.companion
    }

    /// Whether this folder is on the leading side of a split.
    var isLeadingSide: Bool { sides.first === self }
}

public extension WindowModel {
    /// Every folder open in the window: the tabs in strip order, each followed by its second
    /// folder. Work that concerns folders (volumes, settings, titles, activity) uses this list;
    /// the strip uses ``tabs``.
    var allTabs: [TabModel] {
        var result: [TabModel] = []
        result.reserveCapacity(tabs.count)
        for tab in tabs {
            result.append(tab)
            if let split = tab.split { result.append(split.companion) }
        }
        return result
    }

    /// Whether the active tab shows two folders.
    var isSplit: Bool { activeStripTab?.split != nil }

    /// The folder beside the active one (the target of Copy and Move to the Other Side).
    var inactiveSide: TabModel? { activeTab?.otherSide }

    /// Two Folders (TAB-083): shows a second folder beside the active one, or keeps only the
    /// active side.
    func toggleSplit() {
        if isSplit { closeSplit() } else { openSplit() }
    }

    /// Shows a second folder on the trailing side: `location`, else the one the tab showed there
    /// last, else the active folder again. The active side stays active.
    @discardableResult
    func openSplit(at location: Location? = nil) -> TabModel? {
        guard let host = activeStripTab, host.split == nil else { return nil }
        var state: TabState.Split
        if let location {
            state = TabState.Split(companion: TabState(location: location))
        } else if let last = host.lastSplit {
            state = last
        } else {
            state = TabState.Split(companion: TabState(history: host.history.currentOnly()))
        }
        state.companionIsFocused = false
        state.companion.navigationPaneExpansion = host.navigationPaneExpansion
        let split = TabSplit(state: state, host: host)
        host.lastSplit = nil
        host.split = split
        split.companion.start(origin: .programmatic)
        app.activity.tabActivated(host)
        splitChanged()
        app.navigationAnnouncements.splitChanged(isOn: true, in: self)
        return split.companion
    }

    /// Goes back to one folder and keeps the active side.
    func closeSplit() {
        guard let host = activeStripTab, let split = host.split else { return }
        endSplit(of: host, keeping: split.companionIsFocused ? split.companion : host)
        app.navigationAnnouncements.splitChanged(isOn: false, in: self)
    }

    /// Ends a split: the kept side becomes the tab, the other one closes. The tab remembers the
    /// closed side, so that switching the second folder on again brings it back.
    internal func endSplit(of host: TabModel, keeping kept: TabModel, reason: CloseReason = .user) {
        guard let split = host.split else { return }
        let dropped = kept === host ? split.companion : host
        var memory = split.state
        if dropped === host {
            // The dropped side always takes the other side from the kept one.
            memory.companion = host.makeState()
            memory.companionIsLeading.toggle()
        }
        // Identities stay unique when the closed side comes back.
        memory.companion = memory.companion.duplicated()
        host.split = nil
        split.companion.host = nil
        kept.lastSplit = reason == .user ? memory : nil
        if kept !== host { replaceStripTab(host, with: kept) }
        dropped.isActiveInWindow = false
        dropped.closeReason = reason
        dropped.close()
        app.announcements.activeTabs[id] = activeTab?.id
        app.activity.recompute()
        splitChanged()
    }

    /// Swap Sides: the two folders change places; the active folder stays active.
    func swapSides() {
        guard let split = activeStripTab?.split else { return }
        split.companionIsLeading.toggle()
        split.fraction = TabState.Split.clamped(1 - split.fraction)
        splitChanged()
    }

    /// Makes a folder of the active tab the active side.
    func focusSide(_ side: TabModel) {
        guard let host = activeStripTab, let split = host.split, side.stripTab === host else { return }
        let companion = side === split.companion
        guard split.companionIsFocused != companion else { return }
        // The navigation pane belongs to the tab: both sides share its expansion.
        side.navigationPaneExpansion = side.otherSide?.navigationPaneExpansion ?? side.navigationPaneExpansion
        side.navigationPaneScroll = side.otherSide?.navigationPaneScroll
        split.companionIsFocused = companion
        app.announcements.activeTabs[id] = side.id
        splitChanged()
    }

    /// The divider moved.
    func setSplitFraction(_ fraction: Double) {
        guard let split = activeStripTab?.split else { return }
        let clamped = TabState.Split.clamped(fraction)
        guard split.fraction != clamped else { return }
        split.fraction = clamped
        app.sessionDidChange()
    }

    /// Activates the tab of a folder and makes the folder its active side (a drop, an external
    /// link to a folder that is already open).
    func activate(_ tab: TabModel) {
        select(tab)
        focusSide(tab)
    }

    private func splitChanged() {
        refreshTitles()
        app.sessionDidChange()
    }
}
