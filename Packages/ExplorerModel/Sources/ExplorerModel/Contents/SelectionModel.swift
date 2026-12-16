import ExplorerCore
import Foundation
import Observation

/// Why the selection changed (A11Y-G024 decides from it whether to announce the count).
public nonisolated enum SelectionChangeCause: String, Hashable, Sendable {
    /// A plain click.
    case click
    /// ⌘-click.
    case toggle
    /// ⇧-click or a range extension.
    case range
    /// A rubber band.
    case rubberBand
    /// An arrow key moved the selection.
    case keyboardMove
    /// ⇧-arrow, ⇧PgUp/PgDn extended it.
    case keyboardRange
    /// ⌥Space (check-box style toggle).
    case keyboardToggle
    /// A click on an item check box (`view.itemCheckBoxes`).
    case checkBox
    /// Select All.
    case selectAll
    /// Select None.
    case selectNone
    /// Invert Selection.
    case invert
    /// Select All in Group.
    case selectAllInGroup
    /// Type-ahead.
    case typeAhead
    /// Restored from history or the session.
    case restored
    /// The result of a paste, drop, create or undo (OPS-011).
    case operationResult
    /// Search results selected.
    case searchResult
    /// Items left because they disappeared or were filtered out.
    case pruned
    /// Anything else.
    case programmatic

    /// Whether the count is announced after this change (bulk changes only; VoiceOver speaks
    /// single moves and ⌥Space toggles itself, A11Y-G024).
    public var announcesCount: Bool {
        switch self {
        case .range, .rubberBand, .keyboardRange, .selectAll, .selectNone, .invert, .selectAllInGroup, .restored, .operationResult, .searchResult:
            true
        case .click, .toggle, .keyboardMove, .keyboardToggle, .checkBox, .typeAhead, .pruned, .programmatic:
            false
        }
    }
}

/// The selection summary of the status bar and details pane (VIEW-194).
public nonisolated struct SelectionSummary: Hashable, Sendable {
    /// The number of selected items.
    public var count: Int
    /// The total logical size of the selected files (folders only when their size is known).
    public var fileBytes: Int64
    /// Whether folders without a calculated size are selected.
    public var containsFoldersWithoutSize: Bool
    /// Whether the size is still being computed (large selections).
    public var isPending: Bool

    /// A summary.
    public init(count: Int = 0, fileBytes: Int64 = 0, containsFoldersWithoutSize: Bool = false, isPending: Bool = false) {
        self.count = count
        self.fileBytes = fileBytes
        self.containsFoldersWithoutSize = containsFoldersWithoutSize
        self.isPending = isPending
    }

    /// "1 item selected" / "%lld items selected"; empty with nothing selected.
    public var countText: String {
        count == 0 ? "" : loc("selection.count \(count)")
    }

    /// The size text per `view.sizeUnits` ("3.00 MB"), `nil` when no file size is known.
    public func sizeText(units: SizeFormatter.Units, locale: Locale = .autoupdatingCurrent) -> String? {
        guard count > 0, fileBytes > 0 || !containsFoldersWithoutSize else { return nil }
        guard fileBytes > 0 else { return nil }
        return SizeFormatter(units: units, locale: locale).string(fromByteCount: fileBytes)
    }
}

/// The selection of one tab (VIEW-186 … VIEW-194, VIEWS-G235): a set of stable item identities
/// with anchor and focus, surviving refresh, re-sort, regrouping, layout and filter changes
/// (items that leave the visible set leave the selection, VIEW-193).
@Observable
public final class SelectionModel {
    /// The debounce of the selection announcement (A11Y-G024).
    public static let announcementDelay: TimeInterval = 0.75

    /// The selected identities.
    public private(set) var selectedIDs: Set<ItemID> = []
    /// The focused item (the focus ring); it can be unselected.
    public private(set) var focusedID: ItemID?
    /// The anchor of range extensions.
    public private(set) var anchorID: ItemID?
    /// The summary for the status bar and details pane.
    public private(set) var summary = SelectionSummary()
    /// The cause of the last change.
    public private(set) var lastChangeCause: SelectionChangeCause = .programmatic
    /// Increments with every change.
    public private(set) var revision = 0
    /// Items waiting to be selected when they appear (OPS-011).
    public private(set) var pendingSelection: [ItemID] = []
    /// Whether the pending selection also scrolls the first item into view.
    @ObservationIgnored public private(set) var pendingSelectionReveals = true

    /// `view.sizeUnits` for the summary text.
    public var sizeUnits: SizeFormatter.Units = .binary
    /// `view.showFileNameExtensions` (type-ahead matches the displayed names).
    public var showsFileNameExtensions = true
    /// The type-ahead delay (`accessibility.typeAheadDelay`; at least 3 s with Slow Keys).
    public var typeAheadDelay: TimeInterval = TypeSelectMatcher.defaultDelay {
        didSet { typeSelect.delay = typeAheadDelay }
    }
    /// Called after the pending selection was applied: the tab reveals the items (OPS-011).
    @ObservationIgnored public var onPendingSelectionApplied: (([ItemID], Bool) -> Void)?
    /// Called with the announcement text of a bulk change (A11Y-G024).
    @ObservationIgnored public var announce: ((String) -> Void)?
    /// Called when the focused item disappeared and focus moved (A11Y-G022).
    @ObservationIgnored public var onFocusMoved: ((FileItem?) -> Void)?

    @ObservationIgnored private let contents: FolderContents
    @ObservationIgnored private let scheduler: any ModelScheduling
    @ObservationIgnored private var contentsToken: ObserverToken?
    /// The contents the selection last reconciled with (``contentsDidChange(_:)``). An item
    /// that was in it but has left ``FolderContents/snapshot`` belongs to a contents change
    /// whose notification has not reached the selection yet; ``rowsDidChange(previousOrder:)``
    /// leaves it to that change, which applies the next-item rule (OPS-075).
    @ObservationIgnored private var reconciledSnapshot: ContentsSnapshot = .empty
    /// The rows of other levels (Details inline expansion, VIEWS-G235): with a source, ranges,
    /// Select All, type-ahead and the selected items follow its display order across levels.
    @ObservationIgnored public weak var rowSource: (any SelectionRowSource)? {
        didSet { rowsDidChange() }
    }
    /// The ``rowSource`` while it shows rows below the root level. Without them its rows are the
    /// contents' own rows, which the contents answer by row and identity; building the source's
    /// rows would materialize every item of the folder (Details always has a source, GATE-R1).
    private var levels: (any SelectionRowSource)? {
        guard let rowSource, rowSource.hasExpandedRows else { return nil }
        return rowSource
    }
    @ObservationIgnored private var typeSelect = TypeSelectMatcher()
    @ObservationIgnored private var announcement: Debouncer
    @ObservationIgnored private var summaryTask: Task<Void, Never>?

    /// The selection of `contents`.
    public init(contents: FolderContents, scheduler: any ModelScheduling) {
        self.contents = contents
        self.scheduler = scheduler
        announcement = Debouncer(scheduler: scheduler, delay: Self.announcementDelay)
        reconciledSnapshot = contents.snapshot
        contentsToken = contents.addObserver { [weak self] change in self?.contentsDidChange(change) }
    }

    // MARK: Reading

    /// Whether an item is selected.
    public func isSelected(_ id: ItemID) -> Bool { selectedIDs.contains(id) }

    /// The number of selected items.
    public var count: Int { selectedIDs.count }

    /// Whether nothing is selected.
    public var isEmpty: Bool { selectedIDs.isEmpty }

    /// The selected items in display order (across levels with a ``rowSource``).
    public var selectedItems: [FileItem] {
        guard !selectedIDs.isEmpty else { return [] }
        let snapshot = contents.snapshot
        var seen = Set<ItemID>()
        var items: [FileItem] = []
        if let levels {
            for id in levels.displayedItemIDs where selectedIDs.contains(id) {
                if let item = levels.item(withID: id), seen.insert(id).inserted { items.append(item) }
            }
            guard items.count < selectedIDs.count else { return items }
        }
        // The selected rows in display order: a small selection is looked up by identity, so
        // its cost follows the selection, not the folder (100 000 items, GATE-R1).
        if Self.isSmall(selectedIDs.count, comparedTo: snapshot.count) {
            var rows: [Int] = []
            rows.reserveCapacity(selectedIDs.count)
            for id in selectedIDs where !seen.contains(id) {
                if let row = snapshot.row(of: id) { rows.append(row) }
            }
            for row in rows.sorted() {
                let item = snapshot[row]
                if seen.insert(item.id).inserted { items.append(item) }
            }
        } else {
            for row in 0..<snapshot.count {
                let id = snapshot.id(atRow: row)
                if selectedIDs.contains(id), seen.insert(id).inserted { items.append(snapshot[row]) }
            }
        }
        return items
    }

    /// Whether `count` identities are looked up one by one rather than found by walking the
    /// `total` rows (an identity lookup costs about as much as reading eight rows).
    private nonisolated static func isSmall(_ count: Int, comparedTo total: Int) -> Bool {
        count * 8 < total
    }

    /// The selected items with every item whose ancestor is also selected removed (VIEWS-G235):
    /// what copy, cut, trash, drag, compress, rename and Properties act on.
    public var normalizedItems: [FileItem] { Self.normalize(selectedItems) }

    /// The focused item.
    public var focusedItem: FileItem? { focusedID.flatMap { contents.item(withID: $0) ?? rowSource?.item(withID: $0) } }

    /// Removes every item whose ancestor folder is in the list too (VIEWS-G235).
    public nonisolated static func normalize(_ items: [FileItem]) -> [FileItem] {
        let folderPaths = Set(items.filter(\.isFolderLike).map { $0.url.modelPath })
        guard !folderPaths.isEmpty else { return items }
        return items.filter { item in
            var parent = item.url.deletingLastPathComponent().modelPath
            while parent != "/" && !parent.isEmpty {
                if folderPaths.contains(parent) { return false }
                parent = (parent as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    // MARK: Changing

    /// Selects exactly one item (a click, a single-item result).
    public func select(_ id: ItemID, cause: SelectionChangeCause = .click) {
        guard isSelectable(id) else { return }
        apply(selected: [id], focus: id, anchor: id, cause: cause)
    }

    /// ⌘-click: toggles an item; focus and anchor move to it.
    public func toggle(_ id: ItemID, cause: SelectionChangeCause = .toggle) {
        guard isSelectable(id) else { return }
        var selected = selectedIDs
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        apply(selected: selected, focus: id, anchor: id, cause: cause)
    }

    /// A click on an item's check box (`view.itemCheckBoxes`): toggles that item and keeps the
    /// rest of the selection, like ⌘-click (VIEW-186).
    public func toggleCheckBox(_ id: ItemID) {
        toggle(id, cause: .checkBox)
    }

    /// ⌥Space: toggles the focused item's selection (keyboard check-box behaviour).
    public func toggleFocused() {
        guard let focusedID else { return }
        toggle(focusedID, cause: .keyboardToggle)
    }

    /// ⇧-click / ⇧-arrow: selects the range from the anchor to `id` in display order (across
    /// groups and levels, VIEWS-G235). With `adding` (⌘⇧-click) the range is added to the
    /// selection.
    public func extend(to id: ItemID, adding: Bool = false, cause: SelectionChangeCause = .range) {
        let anchor = anchorID ?? focusedID ?? id
        // Without other levels and collapsed groups the rows are the display order: the range is
        // read between the two rows only (GATE-R1).
        let snapshot = contents.snapshot
        if levels == nil, contents.collapsedGroups.isEmpty || snapshot.groups.isEmpty, let target = snapshot.row(of: id) {
            let start = snapshot.row(of: anchor) ?? target
            var selected = adding ? selectedIDs : []
            let range = min(start, target)...max(start, target)
            selected.reserveCapacity(selected.count + range.count)
            for row in range { selected.insert(snapshot.id(atRow: row)) }
            apply(selected: selected, focus: id, anchor: anchorID ?? anchor, cause: cause)
            return
        }
        let order = displayOrder
        guard let target = order.firstIndex(of: id) else { return }
        let start = order.firstIndex(of: anchor) ?? target
        let range = min(start, target)...max(start, target)
        var selected = adding ? selectedIDs : []
        for position in range { selected.insert(order[position]) }
        apply(selected: selected, focus: id, anchor: anchorID ?? anchor, cause: cause)
    }

    /// Replaces the selection (rubber band, restore, operation results).
    public func setSelection(_ ids: some Sequence<ItemID>, focus: ItemID? = nil, anchor: ItemID? = nil, cause: SelectionChangeCause = .programmatic) {
        let selected = Set(ids.filter { isSelectable($0) })
        let newFocus = focus.flatMap { isSelectable($0) ? $0 : nil } ?? selected.first.flatMap { _ in firstSelected(in: selected) }
        apply(selected: selected, focus: newFocus ?? focusedID, anchor: anchor ?? newFocus ?? anchorID, cause: cause)
    }

    /// Moves the focus (arrow keys); `selects` selects the focused item alone.
    public func moveFocus(to id: ItemID, selects: Bool = true) {
        guard isSelectable(id) else { return }
        if selects {
            apply(selected: [id], focus: id, anchor: id, cause: .keyboardMove)
        } else {
            focusedID = id
            revision += 1
        }
    }

    /// Select All (⌘A, VIEW-188): every visible item after hidden-item and column filtering,
    /// including the items of collapsed groups.
    public func selectAll() {
        let all = allSelectableIDs
        apply(selected: all, focus: focusedID ?? firstSelected(in: all), anchor: anchorID, cause: .selectAll)
    }

    /// Select None (⌥⌘A, VIEW-189); the focus stays.
    public func selectNone() {
        apply(selected: [], focus: focusedID, anchor: anchorID, cause: .selectNone)
    }

    /// Invert Selection (⌥⇧⌘A, VIEW-190); the focus stays.
    public func invert() {
        let all = allSelectableIDs
        apply(selected: all.subtracting(selectedIDs), focus: focusedID, anchor: anchorID, cause: .invert)
    }

    /// Select All in Group (group header menu).
    public func selectAll(inGroup groupID: String) {
        let snapshot = contents.snapshot
        guard let group = snapshot.groups.first(where: { $0.id == groupID }) else { return }
        let ids = Set(group.rows.map { snapshot.id(atRow: $0) })
        apply(selected: ids, focus: ids.isEmpty ? focusedID : snapshot.id(atRow: group.rows.lowerBound), anchor: anchorID, cause: .selectAllInGroup)
    }

    /// Type-ahead (VIEW-187): selects the first item whose displayed name starts with the typed
    /// prefix; returns it, `nil` when nothing matches (the caller beeps via ``UserFeedback``).
    @discardableResult
    public func typeAhead(_ characters: String) -> ItemID? {
        let formatter = DisplayNameFormatter(showsExtensions: showsFileNameExtensions)
        let order = displayOrder
        let levels = self.levels
        let names = order.map { id in (contents.item(withID: id) ?? levels?.item(withID: id)).map { formatter.displayName(for: $0) } ?? "" }
        let focusedIndex = focusedID.flatMap { order.firstIndex(of: $0) }
        guard let index = typeSelect.handle(characters, at: scheduler.now, names: names, focusedIndex: focusedIndex) else { return nil }
        let id = order[index]
        apply(selected: [id], focus: id, anchor: id, cause: .typeAhead)
        return id
    }

    /// Whether a type-ahead prefix is being typed (Space then extends the prefix).
    public var isTypingAhead: Bool { typeSelect.isTyping(at: scheduler.now) }

    /// Selects `ids` once they appear in the contents (OPS-011: pasted, dropped, created or
    /// restored items); a user selection change before that drops the pending selection.
    public func expectSelection(of ids: [ItemID], reveals: Bool = true) {
        pendingSelection = ids
        pendingSelectionReveals = reveals
        applyPendingSelectionIfPossible()
    }

    // MARK: Internals

    private func firstSelected(in ids: Set<ItemID>) -> ItemID? {
        if let levels, let first = levels.displayedItemIDs.first(where: { ids.contains($0) }) { return first }
        let snapshot = contents.snapshot
        if Self.isSmall(ids.count, comparedTo: snapshot.count) {
            return ids.compactMap { id in snapshot.row(of: id).map { (row: $0, id: id) } }.min { $0.row < $1.row }?.id
        }
        for row in 0..<snapshot.count {
            let id = snapshot.id(atRow: row)
            if ids.contains(id) { return id }
        }
        return nil
    }

    /// The visible items in display order (across levels with a ``rowSource``).
    private var displayOrder: [ItemID] {
        if let levels { return levels.displayedItemIDs }
        let snapshot = contents.snapshot
        return contents.displayedRows.map { snapshot.id(atRow: $0) }
    }

    /// Every selectable item: the contents' visible items and the rows of other levels.
    private var allSelectableIDs: Set<ItemID> {
        var ids = contents.snapshot.visibleIDs
        if let levels { ids.formUnion(levels.selectableItemIDs) }
        return ids
    }

    /// Whether an item can be selected (it is shown at any level).
    private func isSelectable(_ id: ItemID) -> Bool {
        contents.snapshot.contains(id) || (levels?.isSelectable(id) ?? false)
    }

    /// The rows of the ``rowSource`` changed (a folder collapsed, children changed): items that
    /// are no longer shown leave the selection.
    ///
    /// - Parameter previousOrder: the rows the source displayed before the change, when items of
    ///   other levels were removed (children of an expanded folder moved to the Trash): when the
    ///   whole selection went away, the next remaining row in that order takes selection and
    ///   focus, like at the root level (VIEW-193, OPS-075). `nil` for collapses and arrangement
    ///   changes, which only prune.
    public func rowsDidChange(previousOrder: (() -> [ItemID])? = nil) {
        // Items of the folder itself that left the contents are reconciled by the contents
        // change that removed them (its observer may run after the row source's): it knows their
        // previous rows and applies the next-item rule.
        let reconciled = reconciledSnapshot
        let current = contents.snapshot
        func keeps(_ id: ItemID) -> Bool { isSelectable(id) || (reconciled.contains(id) && !current.contains(id)) }
        var selected = selectedIDs.filter(keeps)
        var focus = focusedID.flatMap { keeps($0) ? $0 : nil } ?? (focusedID == nil ? nil : firstSelected(in: selected))
        if selected.isEmpty, !selectedIDs.isEmpty, let previousOrder,
           let next = Self.neighbour(ofRemoved: selectedIDs, in: previousOrder(), isSelectable: { self.isSelectable($0) }) {
            selected = [next]
            focus = next
        }
        let anchor = anchorID.flatMap { keeps($0) ? $0 : nil }
        guard selected != selectedIDs || focus != focusedID || anchor != anchorID else { return }
        selectedIDs = selected
        focusedID = focus
        anchorID = anchor
        lastChangeCause = .pruned
        revision += 1
        updateSummary()
    }

    /// The first selectable row after the last of `removed` in `order`, else the last one before
    /// the first of them.
    private nonisolated static func neighbour(ofRemoved removed: Set<ItemID>, in order: [ItemID], isSelectable: (ItemID) -> Bool) -> ItemID? {
        var first: Int?
        var last: Int?
        for (index, id) in order.enumerated() where removed.contains(id) {
            if first == nil { first = index }
            last = index
        }
        guard let first, let last else { return nil }
        for index in (last + 1)..<max(last + 1, order.count) where isSelectable(order[index]) { return order[index] }
        for index in stride(from: first - 1, through: 0, by: -1) where isSelectable(order[index]) { return order[index] }
        return nil
    }

    private func apply(selected: Set<ItemID>, focus: ItemID?, anchor: ItemID?, cause: SelectionChangeCause) {
        if cause != .operationResult && cause != .pruned && cause != .restored { pendingSelection = [] }
        let changed = selected != selectedIDs
        selectedIDs = selected
        focusedID = focus
        anchorID = anchor
        lastChangeCause = cause
        revision += 1
        if changed || cause == .selectNone || cause == .selectAll {
            updateSummary()
            if cause.announcesCount { scheduleAnnouncement(cause: cause) }
        }
    }

    private func updateSummary() {
        summaryTask?.cancel()
        let ids = selectedIDs
        let table = contents.snapshot.table
        // Items of other levels (VIEWS-G235) are summed with the contents' own.
        var others: [ItemID: FileItem] = [:]
        if let levels {
            for id in ids where !table.contains(id) { if let item = levels.item(withID: id) { others[id] = item } }
        }
        if ids.count <= 5_000 {
            summary = Self.makeSummary(ids: ids, table: table, others: others)
            return
        }
        summary = SelectionSummary(count: ids.count, isPending: true)
        summaryTask = Task { [weak self, others] in
            let computed = await Task.detached(priority: .userInitiated) { Self.makeSummary(ids: ids, table: table, others: others) }.value
            guard let self, !Task.isCancelled, self.selectedIDs == ids else { return }
            self.summary = computed
        }
    }

    private nonisolated static func makeSummary(ids: Set<ItemID>, table: ItemTable, others: [ItemID: FileItem] = [:]) -> SelectionSummary {
        var bytes: Int64 = 0
        var foldersWithoutSize = false
        for id in ids {
            guard let item = table.item(withID: id) ?? others[id] else { continue }
            if item.isFolderLike {
                if let size = item.size { bytes += size } else { foldersWithoutSize = true }
            } else {
                bytes += item.size ?? 0
            }
        }
        return SelectionSummary(count: ids.count, fileBytes: bytes, containsFoldersWithoutSize: foldersWithoutSize)
    }

    private func scheduleAnnouncement(cause: SelectionChangeCause) {
        announcement.call { [weak self] in
            guard let self, let announce = self.announce else { return }
            announce(self.announcementText(cause: cause))
        }
    }

    /// The text of the selection announcement, in the VIEW-194 wording (A11Y-G024).
    public func announcementText(cause: SelectionChangeCause) -> String {
        let count = selectedIDs.count
        if count == 0 { return loc("accessibility.selection.cleared") }
        if cause == .selectAll, count == contents.snapshot.visibleIDs.count, count > 1 {
            return loc("accessibility.selection.all \(count)")
        }
        if summary.sizeText(units: sizeUnits) != nil {
            let size = SizeFormatter(units: sizeUnits, locale: LocalizationOverride.formattingLocale).spokenString(fromByteCount: summary.fileBytes)
            return loc("accessibility.selection.countWithSize \(count) \(size)")
        }
        return loc("accessibility.selection.count \(count)")
    }

    private func contentsDidChange(_ change: ContentsChange) {
        // Only the remembered identities are looked up: building the set of every visible
        // identity would cost main-thread time proportional to the folder on every batch of a
        // streaming location (SEARCH-G014: at most 8 ms per batch).
        let snapshot = change.current
        let previous = change.previous
        reconciledSnapshot = snapshot
        let levels = change.cause == .location ? nil : self.levels
        // An item of the folder itself that left the contents is gone at every level: the row
        // source may still list it until its own observer refreshes its rows (OPS-075).
        func isVisible(_ id: ItemID) -> Bool {
            snapshot.contains(id) || (!previous.contains(id) && (levels?.isSelectable(id) ?? false))
        }
        var selected: Set<ItemID> = change.cause == .location ? [] : selectedIDs.filter(isVisible)
        var focus = focusedID
        var movedFocus = false
        if let current = focusedID, !isVisible(current) {
            focus = Self.neighbour(of: current, previous: change.previous, current: change.current)
            movedFocus = change.cause != .location && focus != nil
            if selected.isEmpty, let focus, change.cause == .itemsChanged, selectedIDs.contains(current) { selected = [focus] }
        }
        if selected.isEmpty, change.cause == .itemsChanged, !selectedIDs.isEmpty, !selectedIDs.contains(where: isVisible),
           let next = Self.neighbour(ofRemoved: selectedIDs, previous: change.previous, current: change.current) {
            // VIEW-193, OPS-075: every selected item went away (moved to the Trash) while the
            // focus was elsewhere or on no item: the item after them takes selection and focus.
            selected = [next]
            movedFocus = movedFocus || focus != next
            focus = next
        }
        let anchor = anchorID.flatMap { isVisible($0) ? $0 : nil }
        if selected != selectedIDs || focus != focusedID || anchor != anchorID {
            selectedIDs = selected
            focusedID = focus
            anchorID = anchor
            lastChangeCause = .pruned
            revision += 1
            updateSummary()
        } else if change.cause == .itemsChanged {
            updateSummary()
        }
        if movedFocus, change.isExternal, !change.isCatchUp { onFocusMoved?(focus.flatMap { change.current.item(withID: $0) }) }
        applyPendingSelectionIfPossible()
    }

    /// The item after `id` in the previous order that is still visible, else the one before
    /// (VIEW-193: after moving items to the Trash the next item is focused and selected).
    private nonisolated static func neighbour(of id: ItemID, previous: ContentsSnapshot, current: ContentsSnapshot) -> ItemID? {
        guard let row = previous.row(of: id) else { return nil }
        for next in (row + 1)..<max(row + 1, previous.count) where current.contains(previous.id(atRow: next)) { return previous.id(atRow: next) }
        for before in stride(from: row - 1, through: 0, by: -1) where current.contains(previous.id(atRow: before)) { return previous.id(atRow: before) }
        return nil
    }

    /// The first still-visible item after the last of `removed` in the previous order, else the
    /// last one before the first of them.
    private nonisolated static func neighbour(ofRemoved removed: Set<ItemID>, previous: ContentsSnapshot, current: ContentsSnapshot) -> ItemID? {
        let rows = removed.compactMap { previous.row(of: $0) }
        guard let first = rows.min(), let last = rows.max() else { return nil }
        for next in (last + 1)..<max(last + 1, previous.count) where current.contains(previous.id(atRow: next)) { return previous.id(atRow: next) }
        for before in stride(from: first - 1, through: 0, by: -1) where current.contains(previous.id(atRow: before)) { return previous.id(atRow: before) }
        return nil
    }

    private func applyPendingSelectionIfPossible() {
        guard !pendingSelection.isEmpty else { return }
        let present = pendingSelection.filter { isSelectable($0) }
        guard present.count == pendingSelection.count else { return }
        let ids = pendingSelection
        let reveals = pendingSelectionReveals
        pendingSelection = []
        apply(selected: Set(ids), focus: ids.first, anchor: ids.first, cause: .operationResult)
        onPendingSelectionApplied?(ids, reveals)
    }
}
