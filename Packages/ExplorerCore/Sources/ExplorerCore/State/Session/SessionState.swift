import Foundation

/// The persisted state of one tab (Appendix B §B.3.3). View settings are never stored per tab:
/// they come from the per-folder store (TAB-023).
public struct TabState: Hashable, Codable, Sendable, Identifiable {
    /// The tab identity (stable across moves between windows).
    public var id: UUID
    /// The Back/Forward history; its current entry is the tab's location with its selection,
    /// focused item, scroll anchor, expanded folders and column filters. Every entry keeps its
    /// bookmark (NAV-083).
    public var history: NavigationHistory
    /// The query, scope and options of the tab's search (SRCH-007), also while it is not
    /// committed yet.
    public var search: SearchRequest?
    /// Expanded navigation-pane nodes (node identifiers); new tabs inherit the current tab's
    /// expansion (PANE-001).
    public var navigationPaneExpansion: [String]
    /// The navigation pane's scroll offset.
    public var navigationPaneScroll: Double?
    /// The Collection filter selected in Gallery (PANE-058).
    public var galleryCollectionFilter: String?
    /// The title and icon cached for instant restore without I/O (TABS-G14). The icon is an SF
    /// Symbol name or a `path:` reference that `IconService` resolves.
    public var cachedTitle: String?
    /// The icon cached for instant restore.
    public var cachedIcon: String?
    /// The second folder of a tab that shows two folders side by side (TAB-083); `nil` = one folder.
    public var split: Split?

    /// A tab state; only the history is required.
    public init(
        id: UUID = UUID(),
        history: NavigationHistory,
        search: SearchRequest? = nil,
        navigationPaneExpansion: [String] = [],
        navigationPaneScroll: Double? = nil,
        galleryCollectionFilter: String? = nil,
        cachedTitle: String? = nil,
        cachedIcon: String? = nil,
        split: Split? = nil
    ) {
        self.id = id
        self.history = history
        self.search = search
        self.navigationPaneExpansion = navigationPaneExpansion
        self.navigationPaneScroll = navigationPaneScroll
        self.galleryCollectionFilter = galleryCollectionFilter
        self.cachedTitle = cachedTitle
        self.cachedIcon = cachedIcon
        self.split = split
    }

    private enum CodingKeys: String, CodingKey {
        case id, history, search, navigationPaneExpansion, navigationPaneScroll, galleryCollectionFilter, cachedTitle, cachedIcon, split
    }

    /// Decodes a tab; a second folder that cannot be read leaves the tab with one folder.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            history: try c.decode(NavigationHistory.self, forKey: .history),
            search: try c.decodeIfPresent(SearchRequest.self, forKey: .search),
            navigationPaneExpansion: try c.decode([String].self, forKey: .navigationPaneExpansion),
            navigationPaneScroll: try c.decodeIfPresent(Double.self, forKey: .navigationPaneScroll),
            galleryCollectionFilter: try c.decodeIfPresent(String.self, forKey: .galleryCollectionFilter),
            cachedTitle: try c.decodeIfPresent(String.self, forKey: .cachedTitle),
            cachedIcon: try c.decodeIfPresent(String.self, forKey: .cachedIcon),
            split: (try? c.decodeIfPresent(Split.self, forKey: .split)) ?? nil
        )
    }

    /// A tab showing `location` with a fresh history.
    public init(location: Location, bookmark: Data? = nil) {
        self.init(history: NavigationHistory(location: location, bookmark: bookmark))
    }

    /// The location the tab shows.
    public var location: Location { history.current.location }
    /// The bookmark of the location (file-system locations).
    public var bookmark: Data? { history.current.bookmark }
    /// The current selection.
    public var selection: [ItemID] { history.current.viewState.selection }
    /// The focused item.
    public var focusedItem: ItemID? { history.current.viewState.focusedItem }
    /// The scroll position.
    public var scrollAnchor: NavigationHistory.ScrollAnchor? { history.current.viewState.scrollAnchor }
    /// The active column filters (per navigation entry, VIEW-065).
    public var columnFilters: [ColumnFilterSelection] { history.current.viewState.columnFilters }

    /// A copy for Duplicate Tab (TAB-009): a new identity with the same history, view states,
    /// search state, filters and navigation-pane expansion; the second folder is copied too.
    public func duplicated(id: UUID = UUID()) -> TabState {
        var copy = self
        copy.id = id
        if let companion = split?.companion { copy.split?.companion = companion.duplicated() }
        return copy
    }

    /// A copy prepared for session restore: at most 20 history entries per direction, or only
    /// the current entry when `restoreHistory` is off (NAV-083, TAB-070).
    public func preparedForRestore(restoreHistory: Bool) -> TabState {
        var copy = self
        copy.history = restoreHistory ? history.trimmed(maxPerDirection: NavigationHistory.sessionRestoreLimit) : history.currentOnly()
        if let companion = split?.companion { copy.split?.companion = companion.preparedForRestore(restoreHistory: restoreHistory) }
        return copy
    }
}

extension TabState {
    /// The second folder of a tab that shows two folders side by side (TAB-083).
    public struct Split: Hashable, Codable, Sendable {
        /// The narrowest and widest share of the leading side.
        public static let fractionRange: ClosedRange<Double> = 0.15...0.85

        // One element: a value type cannot contain itself directly.
        private var companions: [TabState]
        /// Whether the second folder is on the leading side (after Swap Sides).
        public var companionIsLeading: Bool
        /// Whether the second folder is the active side.
        public var companionIsFocused: Bool
        /// The width share of the leading side.
        public var fraction: Double {
            didSet { fraction = Self.clamped(fraction) }
        }

        /// The state of the second folder. It never has a second folder of its own.
        public var companion: TabState {
            get { companions[0] }
            set { companions = [Self.single(newValue)] }
        }

        /// A split with a second folder.
        public init(companion: TabState, companionIsLeading: Bool = false, companionIsFocused: Bool = false, fraction: Double = 0.5) {
            companions = [Self.single(companion)]
            self.companionIsLeading = companionIsLeading
            self.companionIsFocused = companionIsFocused
            self.fraction = Self.clamped(fraction)
        }

        /// A share within ``fractionRange``; an unusable number is one half.
        public static func clamped(_ fraction: Double) -> Double {
            fraction.isFinite ? min(max(fraction, fractionRange.lowerBound), fractionRange.upperBound) : 0.5
        }

        private static func single(_ state: TabState) -> TabState {
            var copy = state
            copy.split = nil
            return copy
        }

        private enum CodingKeys: String, CodingKey { case companion, companionIsLeading, companionIsFocused, fraction }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(companion: try c.decode(TabState.self, forKey: .companion),
                      companionIsLeading: try c.decodeIfPresent(Bool.self, forKey: .companionIsLeading) ?? false,
                      companionIsFocused: try c.decodeIfPresent(Bool.self, forKey: .companionIsFocused) ?? false,
                      fraction: try c.decodeIfPresent(Double.self, forKey: .fraction) ?? 0.5)
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(companion, forKey: .companion)
            try c.encode(companionIsLeading, forKey: .companionIsLeading)
            try c.encode(companionIsFocused, forKey: .companionIsFocused)
            try c.encode(fraction, forKey: .fraction)
        }
    }
}

extension WindowState {
    /// Window frames remembered per display arrangement (TABS-G3): one record per configuration
    /// signature, least recently used entries evicted beyond `limit` (16 per window).
    public struct PlacementMemory: Hashable, Codable, Sendable {
        /// The cap of remembered arrangements per window.
        public static let windowLimit = 16

        /// One remembered arrangement.
        public struct Entry: Hashable, Codable, Sendable {
            /// The arrangement signature.
            public var signature: String
            /// The arrangement's display UUIDs.
            public var displaySet: [String]
            /// The window frame in that arrangement.
            public var record: PlacementRecord
            /// LRU order.
            public var lastUsed: Date
        }

        /// Remembered arrangements, least recently used first.
        public private(set) var entries: [Entry]
        /// The LRU cap.
        public var limit: Int

        /// An empty memory.
        public init(limit: Int = PlacementMemory.windowLimit) {
            entries = []
            self.limit = limit
        }

        /// Stores the record for the arrangement (replacing an older one), evicting the least recently
        /// used entry beyond the limit.
        public mutating func store(_ record: PlacementRecord, for signature: ConfigSignature, date: Date) {
            entries.removeAll { $0.signature == signature.rawValue }
            entries.append(Entry(signature: signature.rawValue, displaySet: signature.displaySet, record: record, lastUsed: date))
            entries.sort { $0.lastUsed < $1.lastUsed }
            if entries.count > limit { entries.removeFirst(entries.count - limit) }
        }

        /// The best record for the current arrangement (TABS-G3 lookup order): the exact
        /// arrangement; the same set of displays at another resolution; any record for the target
        /// display. `matchesArrangement` tells the placer whether a saved frame may be kept as is.
        public func lookup(_ signature: ConfigSignature, targetDisplayUUID: String? = nil) -> (record: PlacementRecord, matchesArrangement: Bool)? {
            if let exact = entries.last(where: { $0.signature == signature.rawValue }) { return (exact.record, true) }
            if let sameDisplays = entries.last(where: { $0.displaySet == signature.displaySet }) { return (sameDisplays.record, false) }
            if let display = targetDisplayUUID, let any = entries.last(where: { $0.record.displayUUID == display }) { return (any.record, false) }
            if let any = entries.last(where: { signature.displaySet.contains($0.record.displayUUID) }) { return (any.record, false) }
            return nil
        }

        /// The single record kept when per-arrangement memory is off
        /// (`general.windows.rememberPositionsPerDisplayArrangement`).
        public var mostRecent: PlacementRecord? { entries.last?.record }

        /// Keeps only the most recent entry (the setting was switched off).
        public mutating func collapseToMostRecent() {
            if let last = entries.last { entries = [last] }
        }

        private enum CodingKeys: String, CodingKey { case entries, limit }

        /// Decodes tolerantly: invalid records (TABS-G1) are dropped.
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? Self.windowLimit
            entries = try c.decodeIfPresent(SessionState.LossyList<Entry>.self, forKey: .entries)?.elements ?? []
        }
    }
}

extension SessionState {
    /// The size and position for new windows per display per arrangement (TABS-G3,
    /// `newWindowPlacement[signature][displayUUID]` of `session.json`), 32 arrangements at most.
    public struct NewWindowPlacementMemory: Hashable, Codable, Sendable {
        /// The cap of remembered arrangements.
        public static let limit = 32

        /// The placements remembered for one display arrangement.
        public struct Entry: Hashable, Codable, Sendable {
            /// The ``ConfigSignature`` digest of the arrangement.
            public var signature: String
            /// The sorted display UUIDs of the arrangement.
            public var displaySet: [String]
            /// Records keyed by display UUID.
            public var records: [String: PlacementRecord]
            /// The last use, for evicting the oldest arrangement.
            public var lastUsed: Date
        }

        /// The remembered arrangements, at most ``limit``.
        public private(set) var entries: [Entry]

        /// An empty memory.
        public init() { entries = [] }

        /// Stores the frame used last for new windows on a display in an arrangement.
        public mutating func store(_ record: PlacementRecord, for signature: ConfigSignature, date: Date) {
            var entry = entries.first { $0.signature == signature.rawValue }
                ?? Entry(signature: signature.rawValue, displaySet: signature.displaySet, records: [:], lastUsed: date)
            entry.records[record.displayUUID] = record
            entry.lastUsed = date
            entries.removeAll { $0.signature == signature.rawValue }
            entries.append(entry)
            entries.sort { $0.lastUsed < $1.lastUsed }
            if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        }

        /// The record for new windows on `displayUUID` (exact arrangement, then the same displays,
        /// then any arrangement that knows the display).
        public func lookup(_ signature: ConfigSignature, displayUUID: String) -> (record: PlacementRecord, matchesArrangement: Bool)? {
            if let record = entries.last(where: { $0.signature == signature.rawValue })?.records[displayUUID] { return (record, true) }
            if let record = entries.last(where: { $0.displaySet == signature.displaySet && $0.records[displayUUID] != nil })?.records[displayUUID] {
                return (record, false)
            }
            if let record = entries.last(where: { $0.records[displayUUID] != nil })?.records[displayUUID] { return (record, false) }
            return nil
        }

        private enum CodingKeys: String, CodingKey { case entries }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let raw = try c.decodeIfPresent(SessionState.LossyList<RawEntry>.self, forKey: .entries)?.elements ?? []
            entries = raw.map { Entry(signature: $0.signature, displaySet: $0.displaySet, records: $0.records.values, lastUsed: $0.lastUsed) }
        }

        private struct RawEntry: Decodable {
            var signature: String
            var displaySet: [String]
            var records: SessionState.LossyDictionary<PlacementRecord>
            var lastUsed: Date
        }
    }
}

/// The persisted state of one browser window (Appendix B §B.3.2).
public struct WindowState: Hashable, Codable, Sendable, Identifiable {
    /// The window identity (stable across launches).
    public var id: UUID
    /// One placement per display arrangement (TABS-G1, TABS-G3).
    public var placements: PlacementMemory
    /// The tabs in strip order.
    public var tabs: [TabState]
    /// The active tab.
    public var selectedTabID: UUID?
    /// The window's own pane widths (visibility is global, B.3.1).
    public var navigationPaneWidth: Double?
    /// The details or preview pane width.
    public var rightPaneWidth: Double?
    /// The search field width.
    public var searchFieldWidth: Double?
    /// Restore order: 0 = frontmost.
    public var zOrder: Int
    /// The display the window was moved away from ("Move windows back", TABS-G5).
    public var displacedFrom: String?
    /// The workspace the window shows (TAB-085).
    public var workspaceID: UUID?

    /// A window state; only the tabs are required.
    public init(
        id: UUID = UUID(),
        placements: PlacementMemory = PlacementMemory(),
        tabs: [TabState],
        selectedTabID: UUID? = nil,
        navigationPaneWidth: Double? = nil,
        rightPaneWidth: Double? = nil,
        searchFieldWidth: Double? = nil,
        zOrder: Int = 0,
        displacedFrom: String? = nil,
        workspaceID: UUID? = nil
    ) {
        self.id = id
        self.placements = placements
        self.tabs = tabs
        self.selectedTabID = selectedTabID ?? tabs.first?.id
        self.navigationPaneWidth = navigationPaneWidth
        self.rightPaneWidth = rightPaneWidth
        self.searchFieldWidth = searchFieldWidth
        self.zOrder = zOrder
        self.displacedFrom = displacedFrom
        self.workspaceID = workspaceID
    }

    /// The index of the active tab (the first tab when the stored ID is unknown).
    public var selectedIndex: Int? {
        guard !tabs.isEmpty else { return nil }
        return tabs.firstIndex { $0.id == selectedTabID } ?? 0
    }

    /// The active tab.
    public var selectedTab: TabState? { selectedIndex.map { tabs[$0] } }

    private enum CodingKeys: String, CodingKey {
        case id, placements, tabs, selectedTabID, navigationPaneWidth, rightPaneWidth, searchFieldWidth, zOrder, displacedFrom, workspaceID
    }

    /// Decodes tolerantly: a tab that fails to decode is dropped; a window left without tabs is
    /// dropped by `SessionState` (TAB-070).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            placements: (try? c.decodeIfPresent(PlacementMemory.self, forKey: .placements)) ?? PlacementMemory(),
            tabs: try c.decodeIfPresent(SessionState.LossyList<TabState>.self, forKey: .tabs)?.elements ?? [],
            selectedTabID: try c.decodeIfPresent(UUID.self, forKey: .selectedTabID),
            navigationPaneWidth: Self.finite(try c.decodeIfPresent(Double.self, forKey: .navigationPaneWidth)),
            rightPaneWidth: Self.finite(try c.decodeIfPresent(Double.self, forKey: .rightPaneWidth)),
            searchFieldWidth: Self.finite(try c.decodeIfPresent(Double.self, forKey: .searchFieldWidth)),
            zOrder: try c.decodeIfPresent(Int.self, forKey: .zOrder) ?? 0,
            displacedFrom: try c.decodeIfPresent(String.self, forKey: .displacedFrom),
            workspaceID: try? c.decodeIfPresent(UUID.self, forKey: .workspaceID)
        )
    }

    private static func finite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0, value < PlacementRecord.maximumDimension else { return nil }
        return value
    }
}

extension SessionState {
    /// An entry of the Reopen Closed Tab stack (TAB-080).
    public enum ClosedItem: Hashable, Codable, Sendable {
        /// One tab with its window and index.
        case tab(TabState, windowID: UUID, index: Int)
        /// The tabs of one Close Other Tabs / Close Tabs to the Right, in their order.
        case tabs([TabState], windowID: UUID, indices: [Int])
        /// A whole window with its tabs, active tab and placement.
        case window(WindowState)

        /// Whether the entry is a window ("Reopen Closed Window", D-67).
        public var isWindow: Bool {
            if case .window = self { return true }
            return false
        }
    }
}

/// The session file `session.json` (Appendix B §B.3.2, TAB-070, TAB-072): windows with their
/// tabs, the new-window placement memory and the reopen stack. `session.json` is the single
/// source of truth (D-67); an unknown version means "no restore".
public struct SessionState: Hashable, Codable, Sendable {
    /// The file version this build writes.
    public static let currentVersion = 1
    /// The reopen stack holds at most 25 entries (TAB-080).
    public static let closedItemsLimit = 25

    /// The file version.
    public var version: Int
    /// `false` while the app runs; set to `true` in `applicationWillTerminate` (TAB-072).
    public var cleanExit: Bool
    /// Consecutive launches that followed an unclean exit (crash-loop guard).
    public var consecutiveUncleanExits: Int
    /// The open browser windows (never the spare window).
    public var windows: [WindowState]
    /// Sizes and positions for new windows (TABS-G3).
    public var newWindowPlacement: NewWindowPlacementMemory
    /// Closed tabs and windows, oldest first (the last element is reopened first).
    public private(set) var closedItems: [ClosedItem]

    /// A session; the defaults describe an empty session after a clean exit.
    public init(
        windows: [WindowState] = [],
        newWindowPlacement: NewWindowPlacementMemory = NewWindowPlacementMemory(),
        closedItems: [ClosedItem] = [],
        cleanExit: Bool = true,
        consecutiveUncleanExits: Int = 0
    ) {
        version = Self.currentVersion
        self.cleanExit = cleanExit
        self.consecutiveUncleanExits = consecutiveUncleanExits
        self.windows = windows
        self.newWindowPlacement = newWindowPlacement
        self.closedItems = Array(closedItems.suffix(Self.closedItemsLimit))
    }

    // MARK: Reopen stack

    /// Pushes a closed tab, batch or window (at most 25 are kept).
    public mutating func pushClosedItem(_ item: ClosedItem) {
        closedItems.append(item)
        if closedItems.count > Self.closedItemsLimit { closedItems.removeFirst(closedItems.count - Self.closedItemsLimit) }
    }

    /// Pops the most recently closed item (⇧⌘T).
    public mutating func popClosedItem() -> ClosedItem? { closedItems.popLast() }

    /// The item ⇧⌘T would reopen.
    public var nextClosedItem: ClosedItem? { closedItems.last }

    /// Clear MacExplorer History empties the reopen stack (B.1.4).
    public mutating func clearClosedItems() { closedItems.removeAll() }

    // MARK: Launch bookkeeping (TAB-072)

    /// Called at launch after the restore decision: counts an unclean previous exit and marks the
    /// session as running.
    public mutating func markLaunched() {
        consecutiveUncleanExits = cleanExit ? 0 : consecutiveUncleanExits + 1
        cleanExit = false
    }

    /// Called in `applicationWillTerminate`.
    public mutating func markCleanExit() {
        cleanExit = true
        consecutiveUncleanExits = 0
    }

    // MARK: Restore

    /// The windows to restore: tabs trimmed per `general.restoreTabHistory`, windows without tabs
    /// dropped, ordered back to front (so the frontmost window is shown last and ends on top).
    public func windowsForRestore(restoreHistory: Bool) -> [WindowState] {
        windows
            .map { window -> WindowState in
                var copy = window
                copy.tabs = window.tabs.map { $0.preparedForRestore(restoreHistory: restoreHistory) }
                if copy.tabs.first(where: { $0.id == copy.selectedTabID }) == nil { copy.selectedTabID = copy.tabs.first?.id }
                return copy
            }
            .filter { !$0.tabs.isEmpty }
            .sorted { $0.zOrder > $1.zOrder }
    }

    /// How MacExplorer was launched.
    public enum LaunchKind: Hashable, Sendable {
        /// A launch by the user (Dock, Finder, `open`).
        case normal
        /// A login item launch or the system's "Reopen windows when logging back in".
        case login
    }

    /// What happens at launch (TAB-070, TAB-071, TAB-072).
    public struct RestorePlan: Hashable, Sendable {
        /// The launch action.
        public enum Action: Hashable, Sendable {
            /// Restore these windows (back to front).
            case restore([WindowState])
            /// Open one window at the start location.
            case openStartLocationWindow
            /// Open no window; the app waits in the Dock (login launch without restore).
            case openNoWindow
        }

        /// What to open.
        public var action: Action
        /// Show "MacExplorer quit unexpectedly. Do you want to reopen the windows from last
        /// time?" in the first window (TAB-072).
        public var offersReopenAfterCrash: Bool
    }

    /// The launch decision for a stored session (`nil` = no or unreadable `session.json`).
    ///
    /// - `general.reopenWindows` = always restores on every launch; whenLoggingIn only on login
    ///   launches; never not at all. Holding ⇧ skips the restore once.
    /// - After two consecutive unclean exits the automatic restore is skipped and the reopen
    ///   banner is offered instead (crash-loop guard).
    /// - After an unclean exit that was not restored automatically, the banner is offered while
    ///   `general.offerReopenAfterCrash` is on.
    /// - If nothing is restored, one window opens at the start location, except on a login launch.
    public static func restorePlan(
        for stored: SessionState?,
        mode: AppSettings.ReopenWindows,
        launch: LaunchKind,
        shiftHeld: Bool,
        restoreHistory: Bool,
        offerReopenAfterCrash: Bool
    ) -> RestorePlan {
        let restorable = stored?.windowsForRestore(restoreHistory: restoreHistory) ?? []
        let unclean = stored.map { !$0.cleanExit } ?? false
        let uncleanStreak = unclean ? (stored?.consecutiveUncleanExits ?? 0) + 1 : 0
        let crashLoop = uncleanStreak >= 2
        let wanted: Bool = switch mode {
        case .always: true
        case .whenLoggingIn: launch == .login
        case .never: false
        }
        let automatic = wanted && !shiftHeld && !crashLoop
        let fallback: RestorePlan.Action = launch == .login ? .openNoWindow : .openStartLocationWindow
        if automatic, !restorable.isEmpty {
            return RestorePlan(action: .restore(restorable), offersReopenAfterCrash: false)
        }
        let offers = unclean && !restorable.isEmpty && (crashLoop || offerReopenAfterCrash)
        return RestorePlan(action: fallback, offersReopenAfterCrash: offers)
    }

    // MARK: Coding

    /// The result of reading `session.json`.
    public enum DecodeOutcome: Hashable, Sendable {
        /// A readable session.
        case session(SessionState)
        /// A version this build does not know: no restore (TAB-070).
        case unknownVersion(Int)
        /// Not a session document: the store moves it to `Backups/`.
        case unreadable
    }

    /// Reads a session document tolerantly (invalid windows, tabs and placements are dropped).
    public static func decode(_ data: Data) -> DecodeOutcome {
        struct Probe: Decodable { var version: Int? }
        guard let probe = try? JSONDecoder().decode(Probe.self, from: data) else { return .unreadable }
        guard let version = probe.version else { return .unreadable }
        guard version == currentVersion else { return .unknownVersion(version) }
        guard let session = try? JSONDecoder().decode(SessionState.self, from: data) else { return .unreadable }
        return .session(session)
    }

    /// The JSON document with sorted keys.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    private enum CodingKeys: String, CodingKey {
        case version, cleanExit, consecutiveUncleanExits, windows, newWindowPlacement, closedItems
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        cleanExit = try c.decodeIfPresent(Bool.self, forKey: .cleanExit) ?? true
        consecutiveUncleanExits = max(try c.decodeIfPresent(Int.self, forKey: .consecutiveUncleanExits) ?? 0, 0)
        windows = (try c.decodeIfPresent(LossyList<WindowState>.self, forKey: .windows)?.elements ?? []).filter { !$0.tabs.isEmpty }
        newWindowPlacement = (try? c.decodeIfPresent(NewWindowPlacementMemory.self, forKey: .newWindowPlacement)) ?? NewWindowPlacementMemory()
        closedItems = Array((try c.decodeIfPresent(LossyList<ClosedItem>.self, forKey: .closedItems)?.elements ?? []).suffix(Self.closedItemsLimit))
    }
}

// MARK: - Tolerant containers

extension SessionState {
    /// Decodes an array element by element and drops elements that fail (each drop is logged in
    /// the `app` category, which covers the session).
    struct LossyList<Element: Decodable>: Decodable {
        var elements: [Element]
        /// The number of elements that could not be decoded.
        var droppedCount: Int

        init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            var result: [Element] = []
            var dropped = 0
            while !container.isAtEnd {
                do {
                    result.append(try container.decode(Element.self))
                } catch {
                    dropped += 1
                    Log.app.error("Session: dropped an undecodable \(String(describing: Element.self), privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .private)")
                    _ = try? container.decode(SettingValue.self)
                }
            }
            elements = result
            droppedCount = dropped
        }
    }

    /// Decodes a string-keyed dictionary and drops values that fail.
    struct LossyDictionary<Value: Decodable>: Decodable {
        var values: [String: Value]

        private struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            var result: [String: Value] = [:]
            for key in container.allKeys {
                if let value = try? container.decode(Value.self, forKey: key) { result[key.stringValue] = value }
            }
            values = result
        }
    }
}
