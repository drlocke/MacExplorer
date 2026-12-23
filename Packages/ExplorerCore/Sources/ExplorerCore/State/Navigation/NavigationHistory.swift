import Foundation

/// The Back/Forward history of one tab (NAV-080, NAV-G011, NAV-074, NAV-083, NAV-084).
///
/// A back stack, the current entry and a forward stack. A *push* moves the current entry onto
/// the back stack and clears the forward stack; Back, Forward and jumps move the cursor without
/// clearing anything; navigating to the location already shown adds nothing (the caller
/// refreshes instead); each direction is capped (default 100 entries, the oldest drop out).
/// Spring-loaded hops are provisional: a rollback leaves both stacks untouched and a commit adds
/// exactly one entry (or none).
public struct NavigationHistory: Hashable, Codable, Sendable {
    // MARK: Entries

    /// The scroll position: the identity of the first visible item and its offset (VIEW-193).
    public struct ScrollAnchor: Hashable, Codable, Sendable {
        /// The first visible item.
        public var itemID: ItemID
        /// Its offset from the top of the visible area, in points.
        public var offset: Double

        /// An anchor; non-finite offsets become 0.
        public init(itemID: ItemID, offset: Double = 0) {
            self.itemID = itemID
            self.offset = offset.isFinite ? offset : 0
        }
    }

    /// What leaving a location stores and Back/Forward restore (NAV-081): selection, focused item,
    /// scroll anchor, expanded folders and column filters. Layout, sort and grouping come from the
    /// per-folder view settings, never from history.
    public struct ViewState: Hashable, Codable, Sendable {
        /// The selected items.
        public var selection: [ItemID]
        /// The focused item.
        public var focusedItem: ItemID?
        /// The scroll position.
        public var scrollAnchor: ScrollAnchor?
        /// Folders expanded in the Details view (VIEWS-G237).
        public var expandedFolders: [ItemID]
        /// Column filters belong to the navigation entry, not to the folder (VIEW-065).
        public var columnFilters: [ColumnFilterSelection]

        /// A view state; everything is empty by default.
        public init(
            selection: [ItemID] = [],
            focusedItem: ItemID? = nil,
            scrollAnchor: ScrollAnchor? = nil,
            expandedFolders: [ItemID] = [],
            columnFilters: [ColumnFilterSelection] = []
        ) {
            self.selection = selection
            self.focusedItem = focusedItem
            self.scrollAnchor = scrollAnchor
            self.expandedFolders = expandedFolders
            self.columnFilters = columnFilters.filter(\.isActive)
        }

        /// No selection, no filters, top of the list.
        public static let empty = ViewState()

        /// The state after Up: the child the user came from is selected and focused (NAV-072).
        public static func selecting(_ item: ItemID) -> ViewState {
            ViewState(selection: [item], focusedItem: item, scrollAnchor: nil)
        }
    }

    /// One history entry.
    public struct Entry: Hashable, Codable, Sendable, Identifiable {
        /// The entry identity (menus jump by it).
        public var id: UUID
        /// The location of the entry.
        public var location: Location
        /// Bookmark data of a file-system location, so the entry survives renames and moves
        /// (NAV-001, NAV-084); resolved by the Model with `.withoutUI` and `.withoutMounting`.
        public var bookmark: Data?
        /// The view state stored when the entry was left.
        public var viewState: ViewState
        /// The title cached for menus and restore without I/O.
        public var cachedTitle: String?

        /// An entry.
        public init(id: UUID = UUID(), location: Location, bookmark: Data? = nil, viewState: ViewState = .empty, cachedTitle: String? = nil) {
            self.id = id
            self.location = location
            self.bookmark = bookmark
            self.viewState = viewState
            self.cachedTitle = cachedTitle
        }

        /// The search spec of a search entry (NAV-082).
        public var search: SearchRequest? {
            if case .search(let request) = location { return request }
            return nil
        }
    }

    // MARK: Limits

    /// Entries per direction (NAV-080).
    public static let defaultLimit = 100
    /// Entries per direction in the Back/Forward menus and Go ▸ History (NAV-074).
    public static let menuLimit = 15
    /// Entries per direction restored with the session (NAV-083).
    public static let sessionRestoreLimit = 20

    // MARK: State

    /// Older entries, oldest first (the last element is the most recent one).
    public private(set) var back: [Entry]
    /// The entry the tab shows.
    public private(set) var current: Entry
    /// Newer entries, nearest first.
    public private(set) var forward: [Entry]
    /// The cap per direction.
    public private(set) var limit: Int
    /// The spring session in progress, if any (NAV-G011).
    public private(set) var provisional: Provisional?

    /// A history whose only entry is `current`; a new tab starts like this (NAV-080).
    public init(current: Entry, limit: Int = NavigationHistory.defaultLimit) {
        self.back = []
        self.current = current
        self.forward = []
        self.limit = max(limit, 1)
        self.provisional = nil
    }

    /// A history whose only entry shows `location`.
    public init(location: Location, bookmark: Data? = nil, limit: Int = NavigationHistory.defaultLimit) {
        self.init(current: Entry(location: location, bookmark: bookmark), limit: limit)
    }

    /// A history with explicit stacks (session restore, tests). The stacks are capped.
    public init(back: [Entry], current: Entry, forward: [Entry], limit: Int = NavigationHistory.defaultLimit) {
        self.limit = max(limit, 1)
        self.back = Array(back.suffix(self.limit))
        self.current = current
        self.forward = Array(forward.prefix(self.limit))
        self.provisional = nil
    }

    /// Whether Back is enabled.
    public var canGoBack: Bool { !back.isEmpty }
    /// Whether Forward is enabled.
    public var canGoForward: Bool { !forward.isEmpty }
    /// The location shown.
    public var location: Location { current.location }
    /// Whether a spring session is in progress.
    public var isProvisional: Bool { provisional != nil }

    /// Changes the cap and drops the oldest entries beyond it.
    public mutating func setLimit(_ newLimit: Int) {
        limit = max(newLimit, 1)
        enforceLimit()
    }

    private mutating func enforceLimit() {
        if back.count > limit { back.removeFirst(back.count - limit) }
        if forward.count > limit { forward.removeLast(forward.count - limit) }
    }

    // MARK: Push and replace

    /// The outcome of `push`.
    public enum PushResult: Hashable, Sendable {
        /// A new entry was added.
        case pushed
        /// The location is the one already shown: nothing was added; the caller refreshes.
        case alreadyShown
    }

    /// Navigates to `location` with a push: the current entry (with `leavingState`, when given)
    /// moves onto the back stack and the forward stack is cleared. Navigating to the location
    /// already shown (same identity) adds no entry.
    @discardableResult
    public mutating func push(
        _ location: Location,
        bookmark: Data? = nil,
        viewState: ViewState = .empty,
        cachedTitle: String? = nil,
        leavingState: ViewState? = nil
    ) -> PushResult {
        if location.isSameLocation(as: current.location) {
            if let leavingState { current.viewState = leavingState }
            return .alreadyShown
        }
        if let leavingState { current.viewState = leavingState }
        back.append(current)
        current = Entry(location: location, bookmark: bookmark, viewState: viewState, cachedTitle: cachedTitle)
        forward.removeAll()
        enforceLimit()
        return .pushed
    }

    /// Updates the current entry in place (renamed or moved folder, refined search, deleted-folder
    /// fallback, NAV-080, NAV-082, NAV-152). Neither stack changes.
    public mutating func replaceCurrent(
        _ location: Location,
        bookmark: Data? = nil,
        viewState: ViewState? = nil,
        cachedTitle: String? = nil
    ) {
        current.location = location
        current.bookmark = bookmark
        if let viewState { current.viewState = viewState }
        current.cachedTitle = cachedTitle
    }

    /// Stores the view state of the current entry (before leaving it or before saving the session).
    public mutating func updateCurrentViewState(_ viewState: ViewState) {
        current.viewState = viewState
    }

    /// Updates the cached title of the current entry.
    public mutating func updateCurrentTitle(_ title: String?) {
        current.cachedTitle = title
    }

    /// Updates the location of every entry for which `transform` returns a new value (a folder
    /// in the history was renamed or moved and its bookmark resolved to a new path, NAV-084).
    public mutating func updateEntries(_ transform: (Entry) -> Entry?) {
        back = back.map { transform($0) ?? $0 }
        current = transform(current) ?? current
        forward = forward.map { transform($0) ?? $0 }
    }

    // MARK: Back, Forward, jumps

    /// Moves back `steps` entries (fewer when the stack is shorter). Returns the new current
    /// entry, or `nil` when the back stack is empty.
    @discardableResult
    public mutating func goBack(_ steps: Int = 1, leavingState: ViewState? = nil) -> Entry? {
        guard steps > 0, !back.isEmpty else { return nil }
        if let leavingState { current.viewState = leavingState }
        for _ in 0..<min(steps, back.count) {
            forward.insert(current, at: 0)
            current = back.removeLast()
        }
        enforceLimit()
        return current
    }

    /// Moves forward `steps` entries. Returns the new current entry, or `nil` when the forward
    /// stack is empty.
    @discardableResult
    public mutating func goForward(_ steps: Int = 1, leavingState: ViewState? = nil) -> Entry? {
        guard steps > 0, !forward.isEmpty else { return nil }
        if let leavingState { current.viewState = leavingState }
        for _ in 0..<min(steps, forward.count) {
            back.append(current)
            current = forward.removeFirst()
        }
        enforceLimit()
        return current
    }

    /// Jumps directly to an entry of either stack; the cursor moves, nothing is truncated
    /// (NAV-074). Returns `nil` for an unknown entry or the current one.
    @discardableResult
    public mutating func jump(to entryID: UUID, leavingState: ViewState? = nil) -> Entry? {
        if let index = back.lastIndex(where: { $0.id == entryID }) {
            return goBack(back.count - index, leavingState: leavingState)
        }
        if let index = forward.firstIndex(where: { $0.id == entryID }) {
            return goForward(index + 1, leavingState: leavingState)
        }
        return nil
    }

    /// Jumps by a signed offset: negative = back, positive = forward (menu offsets).
    @discardableResult
    public mutating func jump(byOffset offset: Int, leavingState: ViewState? = nil) -> Entry? {
        if offset < 0 { return goBack(-offset, leavingState: leavingState) }
        if offset > 0 { return goForward(offset, leavingState: leavingState) }
        return nil
    }

    /// The outcome of a Back or Forward step that validates its target (NAV-084).
    public struct ValidatedStep: Hashable, Sendable {
        /// The entry that is now current, or `nil` when every entry in that direction was missing
        /// (the tab stays where it is).
        public var entry: Entry?
        /// The entries that were removed because their location no longer exists (the banner
        /// names the first one).
        public var removed: [Entry]
    }

    /// Back with validation: entries for which `isMissing` returns `true` are removed, and the
    /// cursor moves on past every consecutive missing entry. If no entry remains in that
    /// direction the tab stays where it is.
    public mutating func goBack(leavingState: ViewState? = nil, skippingMissing isMissing: (Entry) -> Bool) -> ValidatedStep {
        var removed: [Entry] = []
        while let candidate = back.last, isMissing(candidate) {
            removed.append(back.removeLast())
        }
        guard !back.isEmpty else { return ValidatedStep(entry: nil, removed: removed) }
        return ValidatedStep(entry: goBack(1, leavingState: leavingState), removed: removed)
    }

    /// Forward with validation (see `goBack(leavingState:skippingMissing:)`).
    public mutating func goForward(leavingState: ViewState? = nil, skippingMissing isMissing: (Entry) -> Bool) -> ValidatedStep {
        var removed: [Entry] = []
        while let candidate = forward.first, isMissing(candidate) {
            removed.append(forward.removeFirst())
        }
        guard !forward.isEmpty else { return ValidatedStep(entry: nil, removed: removed) }
        return ValidatedStep(entry: goForward(1, leavingState: leavingState), removed: removed)
    }

    /// Removes an entry of either stack (a location that has disappeared). The current entry is
    /// never removed.
    public mutating func removeEntry(id: UUID) {
        back.removeAll { $0.id == id }
        forward.removeAll { $0.id == id }
    }

    // MARK: Provisional navigation (NAV-G011)

    /// The origin of a spring session and the kinds of hops made since.
    public struct Provisional: Hashable, Codable, Sendable {
        /// The stacks when the session began.
        public var originBack: [Entry]
        /// The entry shown when the session began.
        public var originCurrent: Entry
        /// The forward stack when the session began.
        public var originForward: [Entry]
        /// Whether any hop was not a Back or Forward step.
        public var hasNavigationHop: Bool
        /// The number of hops.
        public var hopCount: Int
    }

    /// The outcome of a commit.
    public struct CommitResult: Hashable, Sendable {
        /// Whether one entry was added (Recent Folders, frequent folders and the Dock recents then
        /// record `location` once).
        public var addedEntry: Bool
        /// The committed location.
        public var location: Location
        /// Whether the commit moved the tab away from the origin.
        public var changedLocation: Bool
    }

    /// Starts a spring session at the current entry (with its view state).
    public mutating func beginProvisional(leavingState: ViewState? = nil) {
        guard provisional == nil else { return }
        if let leavingState { current.viewState = leavingState }
        provisional = Provisional(originBack: back, originCurrent: current, originForward: forward, hasNavigationHop: false, hopCount: 0)
    }

    /// A provisional hop to `location` (spring-loaded folder, segment, tab or Up button).
    public mutating func provisionalNavigate(to location: Location, bookmark: Data? = nil, cachedTitle: String? = nil) {
        if provisional == nil { beginProvisional() }
        guard push(location, bookmark: bookmark, cachedTitle: cachedTitle) == .pushed else { return }
        provisional?.hasNavigationHop = true
        provisional?.hopCount += 1
    }

    /// A provisional hop through the spring-loaded Back button (NAV-G013).
    @discardableResult
    public mutating func provisionalGoBack(_ steps: Int = 1) -> Entry? {
        if provisional == nil { beginProvisional() }
        let entry = goBack(steps)
        if entry != nil { provisional?.hopCount += 1 }
        return entry
    }

    /// A provisional hop through the spring-loaded Forward button (NAV-G013).
    @discardableResult
    public mutating func provisionalGoForward(_ steps: Int = 1) -> Entry? {
        if provisional == nil { beginProvisional() }
        let entry = goForward(steps)
        if entry != nil { provisional?.hopCount += 1 }
        return entry
    }

    /// Ends the spring session with a drop in the current location.
    ///
    /// - Only Back/Forward hops: the result stays as it is (the equivalent `goBack(n)` or
    ///   `goForward(n)`, which keeps the forward stack).
    /// - Otherwise: exactly one entry — the origin (with its view state) goes onto the back stack,
    ///   the forward stack is cleared, the final location becomes current; intermediate hops are
    ///   dropped.
    /// - A final location equal to the origin adds no entry.
    @discardableResult
    public mutating func commitProvisional() -> CommitResult? {
        guard let session = provisional else { return nil }
        provisional = nil
        let final = current
        let changed = !final.location.isSameLocation(as: session.originCurrent.location)
        guard session.hasNavigationHop else {
            return CommitResult(addedEntry: false, location: final.location, changedLocation: changed)
        }
        guard changed else {
            back = session.originBack
            current = session.originCurrent
            forward = session.originForward
            return CommitResult(addedEntry: false, location: final.location, changedLocation: false)
        }
        back = session.originBack + [session.originCurrent]
        current = final
        forward = []
        enforceLimit()
        return CommitResult(addedEntry: true, location: final.location, changedLocation: true)
    }

    /// Ends the spring session without a drop: both stacks and the current entry return to their
    /// state before the session. Returns the origin entry (with its view state) to show again.
    @discardableResult
    public mutating func rollbackProvisional() -> Entry? {
        guard let session = provisional else { return nil }
        provisional = nil
        back = session.originBack
        current = session.originCurrent
        forward = session.originForward
        return current
    }

    // MARK: Menus (NAV-074)

    /// One item of a Back/Forward menu or Go ▸ History.
    public struct MenuEntry: Hashable, Sendable, Identifiable {
        /// A stable identity for menus.
        public var id: UUID
        /// Negative = back steps, positive = forward steps, 0 = current.
        public var offset: Int
        /// The location of the entry.
        public var location: Location
        /// The item title.
        public var title: String
        /// The POSIX path, or for searches the query and scope.
        public var toolTip: String
        /// Whether the item is the current entry (check mark).
        public var isCurrent: Bool { offset == 0 }
    }

    /// The back entries, most recent first (at most `limit`).
    public func backMenuEntries(limit: Int = NavigationHistory.menuLimit, describe: (Entry) -> (title: String, toolTip: String)) -> [MenuEntry] {
        back.reversed().prefix(max(limit, 0)).enumerated().map { index, entry in
            let text = describe(entry)
            return MenuEntry(id: entry.id, offset: -(index + 1), location: entry.location, title: text.title, toolTip: text.toolTip)
        }
    }

    /// The forward entries, nearest first (at most `limit`).
    public func forwardMenuEntries(limit: Int = NavigationHistory.menuLimit, describe: (Entry) -> (title: String, toolTip: String)) -> [MenuEntry] {
        forward.prefix(max(limit, 0)).enumerated().map { index, entry in
            let text = describe(entry)
            return MenuEntry(id: entry.id, offset: index + 1, location: entry.location, title: text.title, toolTip: text.toolTip)
        }
    }

    /// Go ▸ History: the forward entries above (farthest first), the current entry, the back
    /// entries below (most recent first); at most `limit` per direction.
    public func historyMenuEntries(limit: Int = NavigationHistory.menuLimit, describe: (Entry) -> (title: String, toolTip: String)) -> [MenuEntry] {
        let currentText = describe(current)
        return forwardMenuEntries(limit: limit, describe: describe).reversed()
            + [MenuEntry(id: current.id, offset: 0, location: current.location, title: currentText.title, toolTip: currentText.toolTip)]
            + backMenuEntries(limit: limit, describe: describe)
    }

    /// The default menu text of an entry: its cached title (else the breadcrumb title) and as
    /// tooltip the POSIX path, or for searches "<query>" in the scope's path (NAV-074).
    public static func defaultMenuText(for entry: Entry, context: BreadcrumbModel.Context) -> (title: String, toolTip: String) {
        let model = BreadcrumbModel(location: entry.location, context: context)
        let title = entry.cachedTitle ?? model.title
        switch entry.location {
        case .search(let request):
            let scope = BreadcrumbModel.editText(for: request.scope, context: context)
            return (title, loc("history.menu.searchToolTip \(request.query) \(scope)"))
        case .folder, .archive, .special:
            return (title, model.currentSegment?.posixPath ?? BreadcrumbModel.editText(for: entry.location, context: context))
        default:
            return (title, title)
        }
    }

    // MARK: Session and duplication (NAV-083)

    /// A copy with at most `maxPerDirection` entries per direction (session restore).
    public func trimmed(maxPerDirection: Int = NavigationHistory.sessionRestoreLimit) -> NavigationHistory {
        NavigationHistory(back: Array(back.suffix(max(maxPerDirection, 0))), current: current, forward: Array(forward.prefix(max(maxPerDirection, 0))), limit: limit)
    }

    /// A copy with only the current entry (`general.restoreTabHistory` off).
    public func currentOnly() -> NavigationHistory {
        NavigationHistory(current: current, limit: limit)
    }

    private enum CodingKeys: String, CodingKey { case back, current, forward, limit }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? Self.defaultLimit
        self.init(
            back: try c.decodeIfPresent([Entry].self, forKey: .back) ?? [],
            current: try c.decode(Entry.self, forKey: .current),
            forward: try c.decodeIfPresent([Entry].self, forKey: .forward) ?? [],
            limit: limit
        )
    }

    /// Encodes the committed state; an open spring session is not persisted (its origin is).
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let session = provisional {
            try c.encode(session.originBack, forKey: .back)
            try c.encode(session.originCurrent, forKey: .current)
            try c.encode(session.originForward, forKey: .forward)
        } else {
            try c.encode(back, forKey: .back)
            try c.encode(current, forKey: .current)
            try c.encode(forward, forKey: .forward)
        }
        try c.encode(limit, forKey: .limit)
    }
}

// MARK: - Up (NAV-072)

extension NavigationHistory {
    /// Where Up leads and which child to select there.
    public struct UpTarget: Hashable, Sendable {
        /// The parent location (NAV-002).
        public var location: Location
        /// The item the user came from, selected, focused and centred after Up.
        public var selecting: ItemID?
    }

    /// The Up target of `location`, or `nil` at a root (Up disabled).
    public static func upTarget(from location: Location, in snapshot: Location.VolumeSnapshot, serversUnderNetwork: Bool = true) -> UpTarget? {
        guard let parent = location.parent(in: snapshot, serversUnderNetwork: serversUnderNetwork) else { return nil }
        let child: ItemID?
        switch location {
        case .folder(let url):
            child = ItemID(url: url)
        case .archive(let archiveURL, let innerPath):
            let inner = Location.normalizedInnerPath(innerPath)
            let archivePath = archiveURL.standardizedFileURL.path
            child = inner.isEmpty ? ItemID(url: archiveURL) : ItemID(rawValue: "archive:" + archivePath + "#" + inner)
        case .device(let id, let innerPath):
            let inner = Location.normalizedInnerPath(innerPath)
            child = ItemID(rawValue: "device:" + id.rawValue + (inner.isEmpty ? "" : "#" + inner))
        case .networkHost(let host):
            child = ItemID(rawValue: "networkHost:" + (host.hostName ?? host.name))
        case .library(let id):
            child = ItemID(rawValue: "library:" + id.rawValue)
        case .tag(let tag):
            child = ItemID(rawValue: "tag:" + tag.normalizedName)
        case .special(.utilities):
            child = ItemID(url: URL(filePath: "/Applications/Utilities", directoryHint: .isDirectory))
        case .storage(let view):
            child = view.isAtRoot ? nil : ItemID(url: view.folder)
        case .comparison(let request):
            child = ItemID(rawValue: "comparison:" + request.innerPath)
        case .servers(let group?):
            child = ServerListIDs.group(group)
        case .special(.applications), .search, .home, .thisMac, .network, .trash, .libraries, .gallery, .allTags, .servers(group: nil):
            child = nil
        }
        return UpTarget(location: parent, selecting: child)
    }
}
