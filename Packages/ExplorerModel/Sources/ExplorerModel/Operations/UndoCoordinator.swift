import ExplorerCore
import ExplorerOperations
import ExplorerStores
import Foundation
import Observation

/// One entry of the undo history: a file operation, or a non-file step (view records, Quick
/// access pins; ``ModelUndoStep``).
public nonisolated struct UndoEntry: Hashable, Sendable, Identifiable {
    /// The identity.
    public var id = UUID()
    /// What to undo (or redo); an empty record for non-file steps.
    public var record: UndoRecord
    /// The tab that performed the operation (selection after undo, OPS-011).
    public var tabID: UUID?
    /// The window of the operation.
    public var windowID: UUID?
    /// The action name of a non-file step ("Apply to Folders"); `nil` for file operations.
    public var stepActionName: String?

    /// The action name ("Rename", „Umbenennen“).
    public var actionName: String { stepActionName ?? record.actionName }
    /// Whether the entry undoes a file operation (validated and run as a job).
    public var isFileOperation: Bool { stepActionName == nil }

    /// The item a rename of one item names in its Edit menu title (NAV-G002): its display name
    /// as it is now (the record's target, `AC:DC 2.txt` shown as `AC/DC 2.txt`); `nil` for
    /// every other entry, whose titles name only the action.
    public var namedItem: String? {
        guard isFileOperation, record.action == .rename, record.items.count == 1, case .path(let state) = record.items[0].after else { return nil }
        let name = FileNameCodec.display(fromPOSIX: state.name)
        return name.isEmpty ? nil : name
    }

    /// "Undo Rename “AC/DC 2.txt”" / „„Umbenennen“ von „AC/DC 2.txt“ widerrufen“ for a rename of
    /// one item, else "Undo Move to Trash" / „„In den Papierkorb legen“ widerrufen“ (OPS-108).
    public var undoMenuTitle: String {
        guard let namedItem else { return UndoRecord.undoMenuTitle(actionName: actionName) }
        return loc("undo.menu.named \(actionName) \(namedItem)")
    }

    /// "Redo Rename “draft.txt”" / „„Umbenennen“ von „draft.txt“ wiederholen“, else the plain
    /// "Redo <action>" title.
    public var redoMenuTitle: String {
        guard let namedItem else { return UndoRecord.redoMenuTitle(actionName: actionName) }
        return loc("redo.menu.named \(actionName) \(namedItem)")
    }
}

/// A non-file step of the undo history (VIEW-074, VIEW-075, VIEWS-G249, PANE-043): the view
/// records of Apply to Folders, Reset Folders, Apply to Subfolders and Always Open in This View,
/// Quick access pins, and any other model change with one Edit ▸ Undo per action. ``undo`` runs
/// on the main actor and returns the step that redoes the change (registered on the redo
/// stack), or `nil` when it cannot be redone.
public struct ModelUndoStep {
    /// The localized action name ("Apply to Folders" / „Auf Ordner anwenden“).
    public var actionName: String
    /// Reverts the change; returns its inverse.
    public var undo: @MainActor () async -> ModelUndoStep?

    /// A step.
    public init(actionName: String, undo: @escaping @MainActor () async -> ModelUndoStep?) {
        self.actionName = actionName
        self.undo = undo
    }

    /// A step that restores view records from the store's undo snapshot (Apply to Folders,
    /// Reset Folders, Apply to Subfolders, Always Open in This View, Optimize This Folder). The
    /// inverse restores the values the records had before the undo, so Redo re-applies the
    /// change. `nil` for an empty snapshot (nothing changed).
    public static func viewRecords(_ snapshot: ViewSettingsResolver.Records.Snapshot, actionName: String, store: ViewSettingsStore) -> ModelUndoStep? {
        guard !snapshot.isEmpty else { return nil }
        return ModelUndoStep(actionName: actionName) {
            let inverse = inverseSnapshot(of: snapshot, in: store.records)
            store.restore(snapshot)
            return viewRecords(inverse, actionName: actionName, store: store)
        }
    }

    /// The snapshot that restores the current values of every key `snapshot` touches.
    nonisolated static func inverseSnapshot(of snapshot: ViewSettingsResolver.Records.Snapshot,
                                            in records: ViewSettingsResolver.Records) -> ViewSettingsResolver.Records.Snapshot {
        var inverse = ViewSettingsResolver.Records.Snapshot()
        for id in snapshot.entries.keys { inverse.entries[id] = .some(records.entries[id]) }
        for id in snapshot.libraries.keys { inverse.libraries[id] = .some(records.libraries[id]) }
        for id in snapshot.virtualLocations.keys { inverse.virtualLocations[id] = .some(records.virtualLocations[id]) }
        for id in snapshot.templateDefaults.keys { inverse.templateDefaults[id] = .some(records.templateDefaults[id]) }
        if snapshot.subtreeRules != nil { inverse.subtreeRules = records.subtreeRules }
        return inverse
    }
}

/// What an undo or redo did.
public nonisolated enum UndoOutcome: Hashable, Sendable {
    /// The inverse ran as a job; for a non-file step (``ModelUndoStep``), which runs no job,
    /// `jobID` is the undone entry's identity.
    case performed(jobID: UUID)
    /// Nothing to undo.
    case nothingToUndo
    /// The user kept the entry (OK on a disconnected volume, Cancel).
    case kept
    /// The entry was discarded without undoing (Skip This Step, impossible).
    case discarded
}

/// The app-wide file undo history (OPS-106 … OPS-111, DEVICES-G9): shared by all browser
/// windows, lives for the session, at most `files.undoLevels` entries.
///
/// Every job registers its record after completion (``FileOperationCenter``). Undo validates the
/// record through `UndoExecutor` first: moved or deleted items offer Undo Remaining, items on a
/// disconnected volume show the DEVICES-G9 sheet ([OK] keeps the entry, [Skip This Step]
/// discards it), then the inverse runs as a normal job whose own undo record becomes the redo
/// entry. A new operation clears the redo history. ``undoManager`` is the `UndoManager` every
/// browser window returns from `windowWillReturnUndoManager(_:)`.
@Observable
public final class UndoCoordinator {
    /// The undo entries, oldest first (the last is undone first).
    public private(set) var undoStack: [UndoEntry] = []
    /// The redo entries, oldest first.
    public private(set) var redoStack: [UndoEntry] = []
    /// Whether an undo or redo runs.
    public private(set) var isBusy = false
    /// Names of disconnected volumes by UUID (the entries stay enabled, DEVICES-G9).
    public private(set) var disconnectedVolumes: [String: String] = [:]
    /// `files.undoLevels` (10–1000); older entries beyond the depth are dropped.
    public var levels: Int {
        get { storedLevels }
        set {
            storedLevels = min(max(newValue, 10), 1_000)
            trim()
        }
    }
    private var storedLevels: Int

    /// The `UndoManager` façade for AppKit's Edit menu and responder chain.
    @ObservationIgnored public private(set) lazy var undoManager = FileUndoManager(coordinator: self)

    @ObservationIgnored private unowned let app: AppModel
    /// The closures of non-file entries by entry identity.
    @ObservationIgnored private var steps: [UUID: ModelUndoStep] = [:]

    init(app: AppModel, levels: Int) {
        self.app = app
        storedLevels = min(max(levels, 10), 1_000)
    }

    // MARK: Reading

    /// Whether Undo is possible.
    public var canUndo: Bool { !undoStack.isEmpty && !isBusy }
    /// Whether Redo is possible.
    public var canRedo: Bool { !redoStack.isEmpty && !isBusy }
    /// The action name of the next undo.
    public var undoActionName: String? { undoStack.last?.actionName }
    /// The action name of the next redo.
    public var redoActionName: String? { redoStack.last?.actionName }
    /// "Undo Rename “AC/DC.txt”" for a rename of one item (NAV-G002), "Undo Move to Trash" /
    /// „„In den Papierkorb legen“ widerrufen“ otherwise, plain "Undo" / „Widerrufen“ when empty
    /// (OPS-108).
    public var undoMenuTitle: String { undoStack.last?.undoMenuTitle ?? loc("undo.menu.plain") }
    /// "Redo Rename “draft.txt”", "Redo Move to Trash" / „„In den Papierkorb legen“
    /// wiederholen“, plain "Redo" / „Wiederholen“ when empty.
    public var redoMenuTitle: String { redoStack.last?.redoMenuTitle ?? loc("redo.menu.plain") }

    // MARK: Registering

    /// Registers the record of a completed operation; a new operation clears the redo history.
    public func register(_ record: UndoRecord, origin: OperationOrigin) {
        undoStack.append(UndoEntry(record: record, tabID: origin.tabID, windowID: origin.windowID))
        clearRedo()
        trim()
    }

    /// Registers a non-file step (one Edit ▸ Undo per action, VIEWS-G249); a new step clears the
    /// redo history like a file operation.
    public func register(_ step: ModelUndoStep, windowID: UUID? = nil, tabID: UUID? = nil) {
        let entry = Self.entry(for: step, windowID: windowID, tabID: tabID)
        steps[entry.id] = step
        undoStack.append(entry)
        clearRedo()
        trim()
    }

    /// Registers the undo snapshot of a view-record change (Apply to Folders, Reset Folders …);
    /// an empty snapshot registers nothing. Returns whether a step was registered.
    @discardableResult
    public func registerViewRecordsChange(_ snapshot: ViewSettingsResolver.Records.Snapshot, actionName: String, windowID: UUID? = nil,
                                          tabID: UUID? = nil) -> Bool {
        guard let step = ModelUndoStep.viewRecords(snapshot, actionName: actionName, store: app.stores.viewSettings) else { return false }
        register(step, windowID: windowID, tabID: tabID)
        return true
    }

    private static func entry(for step: ModelUndoStep, windowID: UUID?, tabID: UUID?) -> UndoEntry {
        let record = UndoRecord(kind: .setAttributes, items: [], date: Date())
        return UndoEntry(record: record, tabID: tabID, windowID: windowID, stepActionName: step.actionName)
    }

    private func clearRedo() {
        for entry in redoStack { steps[entry.id] = nil }
        redoStack.removeAll()
    }

    private func trim() {
        if undoStack.count > levels {
            for entry in undoStack.prefix(undoStack.count - levels) { steps[entry.id] = nil }
            undoStack.removeFirst(undoStack.count - levels)
        }
        if redoStack.count > levels {
            for entry in redoStack.prefix(redoStack.count - levels) { steps[entry.id] = nil }
            redoStack.removeFirst(redoStack.count - levels)
        }
    }

    /// Clears the history.
    public func removeAll() {
        undoStack.removeAll()
        redoStack.removeAll()
        steps.removeAll()
    }

    /// A provider renamed an item after a copy (OPS-G028): the undo record follows it.
    func itemWasRenamedByProvider(from old: URL, to new: URL) {
        guard var entry = undoStack.last else { return }
        let oldPath = old.modelPath
        let newPath = new.modelPath
        var changed = false
        entry.record.items = entry.record.items.map { item in
            guard case .path(let state) = item.after, state.path == oldPath else { return item }
            var copy = item
            var updated = state
            updated.path = newPath
            copy.after = .path(updated)
            changed = true
            return copy
        }
        if changed { undoStack[undoStack.count - 1] = entry }
    }

    // MARK: Volumes (DEVICES-G9)

    /// A volume was unmounted: its entries stay enabled and keep their titles.
    public func volumeDidUnmount(uuid: String, name: String) {
        disconnectedVolumes[uuid] = name
    }

    /// A volume was mounted again.
    public func volumeDidMount(uuid: String) {
        disconnectedVolumes[uuid] = nil
    }

    // MARK: Undo and redo

    /// Undoes the newest entry (⌘Z).
    @discardableResult
    public func undo(anchor: DialogAnchor = .application, invokingTabID: UUID? = nil) async -> UndoOutcome {
        await run(isRedo: false, anchor: anchor, invokingTabID: invokingTabID)
    }

    /// Redoes the newest undone entry (⇧⌘Z, ⌘Y in the Windows preset).
    @discardableResult
    public func redo(anchor: DialogAnchor = .application, invokingTabID: UUID? = nil) async -> UndoOutcome {
        await run(isRedo: true, anchor: anchor, invokingTabID: invokingTabID)
    }

    private func run(isRedo: Bool, anchor: DialogAnchor, invokingTabID: UUID?) async -> UndoOutcome {
        guard !isBusy, let entry = isRedo ? redoStack.last : undoStack.last else { return .nothingToUndo }
        isBusy = true
        defer { isBusy = false }
        if let step = steps[entry.id] {
            return await runStep(step, entry: entry, isRedo: isRedo)
        }
        let executor = app.services.undo
        let validation = await executor.validate(entry.record)
        var onlyItems: [Int]?
        switch validation {
        case .ready:
            break
        case .partial(let remaining), .volumePartlyDisconnected(_, let remaining):
            let choice = await ask(.partial, entry: entry, validation: validation, isRedo: isRedo, anchor: anchor)
            guard choice == .proceed else { return .kept }
            onlyItems = remaining
        case .needsConfirmation:
            let choice = await ask(.needsConfirmation, entry: entry, validation: validation, isRedo: isRedo, anchor: anchor)
            guard choice == .proceed else { return .kept }
        case .volumeDisconnected:
            let choice = await ask(.volumeDisconnected, entry: entry, validation: validation, isRedo: isRedo, anchor: anchor)
            guard choice == .skipStep else { return .kept }
            pop(isRedo: isRedo)
            return .discarded
        case .impossible, .noLongerInTrash:
            _ = await ask(.impossible, entry: entry, validation: validation, isRedo: isRedo, anchor: anchor)
            pop(isRedo: isRedo)
            return .discarded
        }
        pop(isRedo: isRedo)
        let title = isRedo ? entry.redoMenuTitle : entry.undoMenuTitle
        // Rows a tag edit took out of tag views come back with the tag (SEARCH-G009).
        if !isRedo { app.operations.tagEdits.undoWillRun(entry.record) }
        let job = executor.job(for: entry.record, onlyItems: onlyItems)
        let tabID = invokingTabID ?? entry.tabID
        let origin = OperationOrigin(windowID: anchor.windowID ?? entry.windowID, tabID: tabID, selectsResults: true, registersUndo: false)
        let id = await app.operations.submit(job: job, origin: origin)
        app.announcements.announce(Announcement(category: .operation, key: "undo", text: title, priority: .medium))
        if let state = await app.operations.completion(of: id), let outcome = state.outcome, var inverse = outcome.undo, !outcome.wasCancelled {
            inverse.action = entry.record.action
            let next = UndoEntry(record: inverse, tabID: entry.tabID, windowID: entry.windowID)
            if isRedo { undoStack.append(next) } else { redoStack.append(next) }
            trim()
        }
        return .performed(jobID: id)
    }

    /// Undoes or redoes a non-file step; its inverse goes onto the other stack.
    private func runStep(_ step: ModelUndoStep, entry: UndoEntry, isRedo: Bool) async -> UndoOutcome {
        pop(isRedo: isRedo)
        steps[entry.id] = nil
        let title = isRedo ? entry.redoMenuTitle : entry.undoMenuTitle
        let inverse = await step.undo()
        app.announcements.announce(Announcement(category: .operation, key: "undo", text: title, priority: .medium))
        if let inverse {
            let next = Self.entry(for: inverse, windowID: entry.windowID, tabID: entry.tabID)
            steps[next.id] = inverse
            if isRedo { undoStack.append(next) } else { redoStack.append(next) }
            trim()
        }
        return .performed(jobID: entry.id)
    }

    private func pop(isRedo: Bool) {
        if isRedo { _ = redoStack.popLast() } else { _ = undoStack.popLast() }
    }

    private func ask(_ kind: UndoProblemRequest.Kind, entry: UndoEntry, validation: UndoRecord.Validation, isRedo: Bool, anchor: DialogAnchor) async -> UndoProblemChoice {
        guard let dialogs = app.dialogs else {
            return kind == .volumeDisconnected || kind == .impossible ? .keep : .cancel
        }
        let message = entry.record.message(for: validation) ?? ""
        return await dialogs.showUndoProblem(UndoProblemRequest(kind: kind, message: message, actionName: entry.actionName, isRedo: isRedo), anchor: anchor)
    }
}

/// The `UndoManager` every browser window returns (OPS-106, OPS-111): a façade over the
/// ``UndoCoordinator`` so AppKit's Edit menu, the responder chain and `validateMenuItem` see
/// the file history. Menu titles follow the catalog patterns in both languages (OPS-108).
/// Text fields keep their own undo managers (the field editors override `undoManager`).
public final class FileUndoManager: UndoManager {
    private weak var coordinator: UndoCoordinator?

    init(coordinator: UndoCoordinator) {
        self.coordinator = coordinator
        super.init()
        groupsByEvent = false
    }

    public override var canUndo: Bool { coordinator?.canUndo ?? false }
    public override var canRedo: Bool { coordinator?.canRedo ?? false }
    public override var undoActionName: String { coordinator?.undoActionName ?? "" }
    public override var redoActionName: String { coordinator?.redoActionName ?? "" }
    public override var undoMenuItemTitle: String { coordinator?.undoMenuTitle ?? loc("undo.menu.plain") }
    public override var redoMenuItemTitle: String { coordinator?.redoMenuTitle ?? loc("redo.menu.plain") }

    public override func undoMenuTitle(forUndoActionName actionName: String) -> String {
        actionName.isEmpty ? loc("undo.menu.plain") : UndoRecord.undoMenuTitle(actionName: actionName)
    }

    public override func redoMenuTitle(forUndoActionName actionName: String) -> String {
        actionName.isEmpty ? loc("redo.menu.plain") : UndoRecord.redoMenuTitle(actionName: actionName)
    }

    public override func undo() {
        guard let coordinator else { return }
        Task { await coordinator.undo() }
    }

    public override func redo() {
        guard let coordinator else { return }
        Task { await coordinator.redo() }
    }
}
