import Foundation

/// What one completed file operation changed, and therefore how to undo it (OPS-106…OPS-111,
/// DEVICES-G9). `UndoCoordinator` (ExplorerModel) registers the record with the app-wide
/// `FileUndoManager`; `UndoExecutor` (ExplorerOperations) validates it against the file system
/// and runs its inverse as a normal job.
///
/// Every item is described by where it was before and where it is after the operation. The
/// inverse follows from that: moved and renamed items move back, created items go to the Trash
/// (never deleted permanently), trashed items are put back, restored items go to the Trash again,
/// replaced originals come back from the Trash, and metadata writes restore the old values.
public struct UndoRecord: Hashable, Codable, Sendable, Identifiable {
    // MARK: Action names (OPS-108)

    /// The action name shown in "Undo %@" / „„%@“ widerrufen“.
    public enum Action: Hashable, Codable, Sendable {
        /// Renaming, moving, copying, trashing and creating items.
        case rename, move, copy, paste, duplicate, moveToTrash, newFolder, newDocument, createAlias, pasteAlias
        /// New Folder with Selection, bulk rename and restoring from the Trash.
        case newFolderWithSelection, batchRename, restore
        /// Archive operations.
        case compress, extract, addToArchive
        /// Creating links.
        case createSymbolicLink, createHardLink, createInternetShortcut
        /// Metadata changes: properties, tags, attributes and permissions.
        case changeProperties, changeTags, changeAttributes, changePermissions
        /// Dropping items on a tag view (MAC-G021): "Add Tag “Red”".
        case addTag(String)
        /// Removing one tag from items (SEARCH-G009: the tag toggle, details pane or Tags…
        /// editor in a tag view): "Remove Tag “Red”".
        case removeTag(String)

        /// The localized action name ("Rename" / „Umbenennen“).
        public var name: String {
            switch self {
            case .rename: loc("operation.action.rename")
            case .move: loc("operation.action.move")
            case .copy: loc("operation.action.copy")
            case .paste: loc("operation.action.paste")
            case .duplicate: loc("operation.action.duplicate")
            case .moveToTrash: loc("operation.action.moveToTrash")
            case .newFolder: loc("operation.action.newFolder")
            case .newDocument: loc("operation.action.newDocument")
            case .createAlias: loc("operation.action.createAlias")
            case .pasteAlias: loc("operation.action.pasteAlias")
            case .newFolderWithSelection: loc("operation.action.newFolderWithSelection")
            case .batchRename: loc("operation.action.batchRename")
            case .restore: loc("operation.action.restore")
            case .compress: loc("operation.action.compress")
            case .extract: loc("operation.action.extract")
            case .addToArchive: loc("operation.action.addToArchive")
            case .createSymbolicLink: loc("operation.action.createSymbolicLink")
            case .createHardLink: loc("operation.action.createHardLink")
            case .createInternetShortcut: loc("operation.action.createInternetShortcut")
            case .changeProperties: loc("operation.action.changeProperties")
            case .changeTags: loc("operation.action.changeTags")
            case .changeAttributes: loc("operation.action.changeAttributes")
            case .changePermissions: loc("operation.action.changePermissions")
            case .addTag(let tag): loc("operation.action.addTag \(tag)")
            case .removeTag(let tag): loc("operation.action.removeTag \(tag)")
            }
        }

        /// The action name of a tag edit (SEARCH-G009, SRCH-110): "Add Tag “Red”" when exactly
        /// one tag is added, "Remove Tag “Red”" when exactly one is removed, otherwise
        /// "Change Tags". Tag names compare like Finder (case- and normalization-insensitive),
        /// so a change of only the spelling is a change, not an addition.
        public static func tagEdit(adding added: [String], removing removed: [String]) -> Action {
            func key(_ name: String) -> String {
                name.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: nil)
            }
            let addedKeys = Set(added.map(key)), removedKeys = Set(removed.map(key))
            if removedKeys.isEmpty, addedKeys.count == 1, let tag = added.first { return .addTag(tag) }
            if addedKeys.isEmpty, removedKeys.count == 1, let tag = removed.first { return .removeTag(tag) }
            return .changeTags
        }
    }

    /// The Edit menu title "Undo %@" / „„%@“ widerrufen“ (OPS-108; Foundation's own German
    /// pattern differs, so `FileUndoManager` uses this).
    public static func undoMenuTitle(actionName: String) -> String {
        loc("operation.undo.menuTitle \(actionName)")
    }

    /// The Edit menu title "Redo %@" / „„%@“ wiederholen“.
    public static func redoMenuTitle(actionName: String) -> String {
        loc("operation.redo.menuTitle \(actionName)")
    }

    // MARK: Items

    /// The identity of an item on disk, used to validate an undo (OPS-110): the file resource
    /// identifier where the volume has persistent IDs, otherwise the volume-relative path plus
    /// size and modification date.
    public struct ItemState: Hashable, Codable, Sendable {
        /// The absolute POSIX path.
        public var path: String
        /// The volume the item is on (DEVICES-G9).
        public var volumeUUID: String?
        /// The file resource identifier (only where `volumeSupportsPersistentIDs`).
        public var fileID: UInt64?
        /// The size in bytes when recorded.
        public var size: Int64?
        /// The modification date when recorded.
        public var modificationDate: Date?

        /// An item state.
        public init(path: String, volumeUUID: String? = nil, fileID: UInt64? = nil, size: Int64? = nil, modificationDate: Date? = nil) {
            self.path = path
            self.volumeUUID = volumeUUID
            self.fileID = fileID
            self.size = size
            self.modificationDate = modificationDate
        }

        /// The file name (last path component).
        public var name: String { (path as NSString).lastPathComponent }

        /// Whether an item observed now is the same item (by file ID, else by size and date).
        public func matches(_ observed: ItemState) -> Bool {
            if let fileID, let observedID = observed.fileID { return fileID == observedID }
            return size == observed.size && Self.sameDate(modificationDate, observed.modificationDate)
        }

        /// Whether an item observed now was modified since (size or modification date differ).
        public func wasModified(comparedTo observed: ItemState) -> Bool {
            size != observed.size || !Self.sameDate(modificationDate, observed.modificationDate)
        }

        private static func sameDate(_ a: Date?, _ b: Date?) -> Bool {
            switch (a, b) {
            case (nil, nil): true
            case (let a?, let b?): abs(a.timeIntervalSince(b)) < 0.001
            default: false
            }
        }
    }

    /// Where an item is.
    public enum Placement: Hashable, Codable, Sendable {
        /// At a path in a folder.
        case path(ItemState)
        /// In the Trash, at the recorded Trash location.
        case trash(ItemState)
        /// The item did not exist (created by the operation).
        case absent

        /// The state, unless absent.
        public var state: ItemState? {
            switch self {
            case .path(let state), .trash(let state): state
            case .absent: nil
            }
        }
    }

    /// One item of the operation.
    public struct Item: Hashable, Codable, Sendable {
        /// Where the item was before the operation.
        public var before: Placement
        /// Where the item is after the operation.
        public var after: Placement
        /// The destination item that a Replace moved to the Trash (OPS-G007), restored by undo.
        public var replacedOriginal: ItemState?
        /// The replaced original's place in the Trash.
        public var replacedOriginalInTrash: ItemState?
        /// Metadata values before and after a property write (keyed by property key raw value).
        public var metadataBefore: [String: SettingValue]?
        /// Metadata values after a property write.
        public var metadataAfter: [String: SettingValue]?

        /// A step; only the placements before and after are required.
        public init(
            before: Placement,
            after: Placement,
            replacedOriginal: ItemState? = nil,
            replacedOriginalInTrash: ItemState? = nil,
            metadataBefore: [String: SettingValue]? = nil,
            metadataAfter: [String: SettingValue]? = nil
        ) {
            self.before = before
            self.after = after
            self.replacedOriginal = replacedOriginal
            self.replacedOriginalInTrash = replacedOriginalInTrash
            self.metadataBefore = metadataBefore
            self.metadataAfter = metadataAfter
        }
    }

    /// The record identity.
    public var id: UUID
    /// The action name.
    public var action: Action
    /// The job kind that produced the record.
    public var kind: FileOperationKind
    /// What changed, per item.
    public var items: [Item]
    /// The folder created by New Folder with Selection: trashed after its items moved back, if
    /// empty (OPS-109).
    public var createdContainer: ItemState?
    /// The volumes the record touches (DEVICES-G9): trash location for trash moves, destination
    /// for creations, renames and duplicates, source and destination for moves.
    public var volumeUUIDs: Set<String>
    /// When the operation completed.
    public var date: Date

    /// A record; the ID defaults to a new UUID and the action to the kind's undo action.
    public init(
        id: UUID = UUID(),
        action: Action? = nil,
        kind: FileOperationKind,
        items: [Item],
        createdContainer: ItemState? = nil,
        date: Date
    ) {
        self.id = id
        self.action = action ?? kind.undoAction
        self.kind = kind
        self.items = items
        self.createdContainer = createdContainer
        self.date = date
        var volumes = Set<String>()
        for item in items {
            if let uuid = item.before.state?.volumeUUID { volumes.insert(uuid) }
            if let uuid = item.after.state?.volumeUUID { volumes.insert(uuid) }
            if let uuid = item.replacedOriginalInTrash?.volumeUUID { volumes.insert(uuid) }
        }
        if let uuid = createdContainer?.volumeUUID { volumes.insert(uuid) }
        self.volumeUUIDs = volumes
    }

    /// The localized action name.
    public var actionName: String { action.name }
    /// "Undo Rename" / „„Umbenennen“ widerrufen“.
    public var undoMenuTitle: String { Self.undoMenuTitle(actionName: actionName) }
    /// "Redo Rename" / „„Umbenennen“ wiederholen“.
    public var redoMenuTitle: String { Self.redoMenuTitle(actionName: actionName) }

    /// Whether a job of `kind` registers a record: permanent deletes and emptying the Trash never
    /// do, and neither do operations that needed administrator rights (OPS-111).
    public static func isRegistered(kind: FileOperationKind, neededAdministratorRights: Bool) -> Bool {
        kind.isUndoable && !neededAdministratorRights
    }

    /// The summary text of an elevated operation (OPS-111).
    public static var administratorRightsNotice: String { loc("operation.undo.administratorRights") }

    // MARK: Inverse (OPS-109)

    /// One step of undoing the record.
    public enum InverseStep: Hashable, Sendable {
        /// Rename within the same folder.
        case rename(from: ItemState, to: ItemState)
        /// Move back, with conflict handling.
        case move(from: ItemState, to: ItemState)
        /// Move a created item to the Trash; ask first when it changed since (copies, new items).
        case moveToTrash(ItemState, confirmIfModified: Bool)
        /// Put an item back from the Trash.
        case putBack(fromTrash: ItemState, to: ItemState)
        /// Write the old metadata values back.
        case restoreMetadata(ItemState, values: [String: SettingValue])
        /// Trash the folder of New Folder with Selection if it is empty.
        case trashFolderIfEmpty(ItemState)
    }

    /// The steps of the undo, in execution order.
    public var inverseSteps: [InverseStep] {
        var steps: [InverseStep] = []
        for item in items {
            switch (item.before, item.after) {
            case (.path(let before), .path(let after)):
                if before.path == after.path {
                    if let values = item.metadataBefore { steps.append(.restoreMetadata(after, values: values)) }
                } else if (before.path as NSString).deletingLastPathComponent == (after.path as NSString).deletingLastPathComponent,
                          kind == .rename || kind == .batchRename {
                    steps.append(.rename(from: after, to: before))
                } else {
                    steps.append(.move(from: after, to: before))
                }
            case (.absent, .path(let after)):
                steps.append(.moveToTrash(after, confirmIfModified: true))
            case (.path(let before), .trash(let trashed)):
                steps.append(.putBack(fromTrash: trashed, to: before))
            case (.trash, .path(let after)):
                steps.append(.moveToTrash(after, confirmIfModified: false))
            case (.trash, .absent), (.absent, .trash), (.absent, .absent), (.trash, .trash), (.path, .absent):
                // Nothing outside the Trash to change.
                break
            }
            if let original = item.replacedOriginal, let inTrash = item.replacedOriginalInTrash {
                steps.append(.putBack(fromTrash: inTrash, to: original))
            }
        }
        if let container = createdContainer { steps.append(.trashFolderIfEmpty(container)) }
        return steps
    }

    /// The record Redo registers after the undo ran (the inverse of the inverse, OPS-107):
    /// executing its `inverseSteps` performs the redo. Before and after swap; items that the
    /// undo moved to the Trash are described by their Trash locations (`trashLocations`, keyed
    /// by the path they had), so Redo puts them back. Replaced originals go to the Trash again
    /// before the replacing item returns, and the folder of New Folder with Selection comes back
    /// before its items move into it.
    public func redoRecord(trashLocations: [String: ItemState] = [:], date: Date) -> UndoRecord {
        var redoItems: [Item] = []
        if let container = createdContainer, let trashed = trashLocations[container.path] {
            redoItems.append(Item(before: .path(container), after: .trash(trashed)))
        }
        for item in items {
            if let original = item.replacedOriginal, let inTrash = item.replacedOriginalInTrash {
                redoItems.append(Item(before: .trash(inTrash), after: .path(original)))
            }
            let before = item.after
            var after = item.before
            switch after {
            case .absent, .trash:
                if let path = before.state?.path, let trashed = trashLocations[path] { after = .trash(trashed) }
            case .path:
                break
            }
            redoItems.append(Item(before: before, after: after, metadataBefore: item.metadataAfter, metadataAfter: item.metadataBefore))
        }
        return UndoRecord(action: action, kind: kind, items: redoItems, createdContainer: nil, date: date)
    }

    // MARK: Validation (OPS-110, DEVICES-G9)

    /// What the executor found at an item's current place.
    public struct Observation: Hashable, Sendable {
        /// The item as found now, or `nil` when nothing is there.
        public var found: ItemState?
        /// The name of the item's disconnected volume, when its volume is not mounted.
        public var disconnectedVolumeName: String?

        /// An observation.
        public init(found: ItemState?, disconnectedVolumeName: String? = nil) {
            self.found = found
            self.disconnectedVolumeName = disconnectedVolumeName
        }
    }

    /// The outcome of validating the record before its inverse runs.
    public enum Validation: Hashable, Sendable {
        /// Every item is where the record says; undo without confirmation.
        case ready
        /// Some items were moved, renamed or deleted: [Undo Remaining] [Cancel]. The payload lists
        /// the indices of the items that can still be undone.
        case partial(remaining: [Int])
        /// No item can be undone.
        case impossible
        /// Trashed items are no longer in the Trash (OPS-109).
        case noLongerInTrash
        /// All items are on a disconnected volume: [OK] keeps the entry, [Skip This Step]
        /// discards it (DEVICES-G9).
        case volumeDisconnected(name: String)
        /// Some items are on a disconnected volume: [Undo Remaining] [Cancel].
        case volumePartlyDisconnected(name: String, remaining: [Int])
        /// Created items changed since the operation; the indices need a confirmation before they
        /// go to the Trash.
        case needsConfirmation(modified: [Int])
    }

    /// Validates the record against what the executor observed at each item's current place
    /// (`observations[i]` for `items[i]`; missing observations count as "not found").
    public func validate(observations: [Observation]) -> Validation {
        guard !items.isEmpty else { return .impossible }
        func observation(_ index: Int) -> Observation {
            index < observations.count ? observations[index] : Observation(found: nil)
        }
        let disconnected = items.indices.compactMap { observation($0).disconnectedVolumeName }
        var remaining: [Int] = []
        var modified: [Int] = []
        var missingFromTrash = 0
        for (index, item) in items.enumerated() {
            let observed = observation(index)
            if observed.disconnectedVolumeName != nil { continue }
            guard let expected = item.after.state else {
                remaining.append(index)
                continue
            }
            let inTrash: Bool = { if case .trash = item.after { return true }; return false }()
            guard let found = observed.found else {
                if inTrash { missingFromTrash += 1 }
                continue
            }
            if case .absent = item.before {
                // Created items (copies, new items) still go to the Trash, after a confirmation
                // when they changed since the operation (OPS-109).
                if expected.wasModified(comparedTo: found) { modified.append(index) }
                remaining.append(index)
            } else if expected.matches(found) {
                remaining.append(index)
            } else if inTrash {
                missingFromTrash += 1
            }
        }
        if let name = disconnected.first {
            if disconnected.count == items.count { return .volumeDisconnected(name: name) }
            return .volumePartlyDisconnected(name: name, remaining: remaining)
        }
        if remaining.isEmpty { return missingFromTrash > 0 ? .noLongerInTrash : .impossible }
        if remaining.count < items.count { return .partial(remaining: remaining) }
        if !modified.isEmpty { return .needsConfirmation(modified: modified) }
        return .ready
    }

    // MARK: Messages

    /// The message for a validation outcome, or `nil` for `ready`.
    public func message(for validation: Validation) -> String? {
        switch validation {
        case .ready:
            return nil
        case .partial, .impossible:
            return loc("operation.undo.itemsChanged \(actionName)")
        case .noLongerInTrash:
            return loc("operation.undo.noLongerInTrash")
        case .volumeDisconnected(let name):
            return loc("operation.undo.cannotUndo \(actionName)") + " " + loc("operation.undo.volumeDisconnected \(name)") // lint:allow two complete sentences
        case .volumePartlyDisconnected(let name, _):
            return loc("operation.undo.volumePartlyDisconnected \(name)")
        case .needsConfirmation(let modified):
            let name = modified.first.flatMap { items[$0].after.state?.name } ?? ""
            return loc("operation.undo.changedAfterCopy \(name)")
        }
    }
}
