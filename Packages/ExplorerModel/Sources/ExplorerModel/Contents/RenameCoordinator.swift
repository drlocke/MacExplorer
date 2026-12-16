import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation
import Observation

/// The inline rename session of a tab (OPS-084 … OPS-093).
public nonisolated struct RenameSession: Hashable, Sendable {
    /// The item being edited.
    public var itemID: ItemID
    /// The item's URL.
    public var url: URL
    /// The full display name (with extension).
    public var originalName: String
    /// The text the editor starts with (the extension removed when it is hidden, OPS-092).
    public var initialText: String
    /// The initially selected range of `initialText` in UTF-16 units (the stem, OPS-084).
    public var selectedRange: NSRange
    /// The hidden extension that is appended to the typed name (`nil` when shown).
    public var hiddenExtension: String?
    /// Whether the item is a folder (exempt from the extension warning).
    public var isFolder: Bool
    /// The other selected items renamed together (OPS-091), in view order, the edited item
    /// included; empty for a single rename.
    public var multipleItems: [ItemID]
    /// The name rules of the item's volume (OPS-086 typing filter).
    public var rules: NameValidator.NameRules
    /// The item is a volume tile (This Mac): its label is edited and written by `file.rename`
    /// with the typed name as `.string` payload (DEV-016).
    public var isVolume = false

    /// Whether several items are renamed at once.
    public var isMultiple: Bool { multipleItems.count > 1 }
}

/// What a commit did.
public nonisolated enum RenameCommitResult: Hashable, Sendable {
    /// The rename was submitted (or nothing changed); the editor closes.
    case done
    /// The name is invalid; the editor stays with this explanation (OPS-086, OPS-087).
    case invalid(String)
    /// The user cancelled a question; the editor stays with the text selected.
    case returnToEditor
}

/// Where the editor goes after a commit (⇥ / ⇧⇥, OPS-085).
public nonisolated enum RenameContinuation: Hashable, Sendable {
    /// The editor closes.
    case end
    /// The next item in view order is renamed.
    case next
    /// The previous item is renamed.
    case previous
}

/// The inline rename state machine (OPS-084 … OPS-093): stem selection, validation with
/// ``NameValidator`` and the volume's ``NameRules``, hidden extensions (OPS-092), the dot-name
/// question (OPS-093), the extension-change warning (OPS-088), name conflicts with the keep-both
/// name or a folder merge (OPS-089), the multi-item Windows rename "Page (1)…" (OPS-091) and
/// ⇥/⇧⇥ to the next and previous item. Renames go through the ``FileOperationCenter`` and are
/// undoable.
@Observable
public final class RenameCoordinator {
    /// The running session.
    public private(set) var session: RenameSession?
    /// The tab.
    @ObservationIgnored public weak var tab: TabModel?
    @ObservationIgnored private let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Whether an editor is open.
    public var isEditing: Bool { session != nil }

    // MARK: Starting

    /// F2 (or ↩ in the Finder preset): edits the focused item (or `item`); with several items
    /// selected all of them get the typed name (OPS-091). Returns whether editing started.
    @discardableResult
    public func begin(item: ItemID? = nil) -> Bool {
        guard let tab else { return false }
        let selected = tab.selection.selectedItems
        guard let target = item ?? tab.selection.focusedID ?? selected.first?.id, let file = tab.contents.item(withID: target) else { return false }
        // A volume tile of This Mac is renamed although the location renames no items (DEV-016).
        if file.kind == .volume {
            guard let volume = renamableVolume(of: file) else { return false }
            startVolumeSession(for: file, volume: volume)
            tab.browserView?.beginRename(of: target)
            return true
        }
        guard tab.capabilities.canRenameItems else { return false }
        let multiple = selected.count > 1 && selected.contains { $0.id == target } ? selected.map(\.id) : []
        startSession(for: file, multiple: multiple)
        tab.browserView?.beginRename(of: target)
        return true
    }

    /// The mounted volume of a volume tile when its label can be changed: local, writable and of
    /// a format whose label can be written (`VolumeRecord.capabilities.isRenamable`).
    func renamableVolume(of item: FileItem) -> VolumeRecord? {
        guard let volume = app.volumes.volume(mountedAt: item.url) else { return nil }
        guard volume.capabilities.isRenamable, !volume.isNetworkVolume, !volume.isReadOnly else { return nil }
        return volume
    }

    private func startVolumeSession(for item: FileItem, volume: VolumeRecord) {
        let text = item.displayName
        session = RenameSession(
            itemID: item.id, url: item.url, originalName: text, initialText: text, selectedRange: NSRange(location: 0, length: (text as NSString).length),
            hiddenExtension: nil, isFolder: true, multipleItems: [], rules: app.nameRules(for: volume.mountPoint), isVolume: true
        )
    }

    private func startSession(for file: FileItem, multiple: [ItemID]) {
        guard let tab else { return }
        let showsExtensions = app.settings[AppSettings.Keys.viewShowFileNameExtensions]
        let formatter = DisplayNameFormatter(showsExtensions: showsExtensions)
        let hides = formatter.hidesExtension(of: file)
        let text = formatter.displayName(for: file)
        let range = formatter.editableRange(for: file)
        let nsRange = NSRange(range, in: text)
        let hiddenExtension = hides ? (file.displayName as NSString).pathExtension : nil
        session = RenameSession(
            itemID: file.id, url: file.url, originalName: file.displayName, initialText: text, selectedRange: nsRange,
            hiddenExtension: hiddenExtension, isFolder: file.isFolderLike, multipleItems: multiple,
            rules: app.nameRules(for: tab.folderURL ?? file.url.deletingLastPathComponent())
        )
    }

    /// ⎋ or ⌘.: cancels and restores the old name.
    public func cancel() {
        guard session != nil else { return }
        session = nil
        tab?.browserView?.endRename()
    }

    /// Filters typed or pasted text (OPS-086): the rejected characters and the popover text.
    public func filterTyped(_ text: String) -> (accepted: String, rejected: [Character], message: String?) {
        guard let rules = session?.rules else { return (text, [], nil) }
        let result = NameValidator.filterTyped(text, rules: rules)
        return (result.accepted, result.rejected, result.rejected.isEmpty ? nil : NameValidator.rejectionMessage(for: rules))
    }

    // MARK: Committing

    /// Commits the typed text (↩, focus loss, ⇥): validates, asks the dot-name and extension
    /// questions and resolves conflicts, then submits the rename and continues with the next or
    /// previous item.
    @discardableResult
    public func commit(_ typed: String, then continuation: RenameContinuation = .end) async -> RenameCommitResult {
        guard let session, let tab else { return .done }
        if session.isVolume { return await commitVolume(typed, session: session, tab: tab, continuation: continuation) }
        let proposed = fullName(for: typed, session: session)
        let validation = NameValidator.validate(proposed, rules: session.rules, isFolder: session.isFolder, originalName: session.originalName)
        guard let name = validation.name else {
            finish(then: continuation)
            return .done
        }
        if validation.isUnchanged {
            finish(then: continuation)
            return .done
        }
        if let error = validation.errors.first {
            return .invalid(error.localizedDescription)
        }
        var finalName = name
        let anchor = DialogAnchor.window(tab.window?.id)
        for warning in validation.warnings {
            switch warning {
            case .beginsWithDot:
                guard let dialogs = app.dialogs else { continue }
                let request = LeadingDotRequest(name: finalName, message: warning.localizedDescription, informativeText: warning.localizedDetail,
                                                useTitle: loc("rename.dot.use"))
                guard await dialogs.confirmLeadingDot(request, anchor: anchor) else { return .returnToEditor }
            case .extensionChange(let old, let new):
                guard app.settings[AppSettings.Keys.filesWarnOnExtensionChange], !session.isMultiple, let dialogs = app.dialogs else { continue }
                let request = ExtensionChangeRequest(
                    item: session.url, oldExtension: old, newExtension: new, message: warning.localizedDescription,
                    useTitle: new.map { loc("rename.extension.use \($0)") } ?? loc("rename.extension.remove"),
                    keepTitle: old.map { loc("rename.extension.keep \($0)") } ?? loc("rename.extension.keepNone")
                )
                switch await dialogs.confirmExtensionChange(request, anchor: anchor) {
                case .useNew: break
                case .keepOld:
                    let base = NameGenerator.split(finalName, isFolder: false).base
                    finalName = old.map { base + "." + $0 } ?? base
                case .cancel: return .returnToEditor
                }
            default:
                continue
            }
        }
        if session.isMultiple {
            return await commitMultiple(typed: finalName, session: session, tab: tab, continuation: continuation)
        }
        switch await resolveConflict(name: finalName, session: session, tab: tab, anchor: anchor) {
        case .proceed(let resolved):
            finalName = resolved
        case .merged:
            finish(then: continuation)
            return .done
        case .cancelled:
            return .returnToEditor
        }
        let newURL = FileNameCodec.appending(displayName: finalName, to: session.url.deletingLastPathComponent(), isDirectory: session.isFolder)
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id, selectsResults: true)
        tab.directory?.noteOwnChanges(to: [session.itemID, ItemID(url: newURL)])
        finish(then: continuation)
        await app.operations.submit(.rename(item: session.url, newName: finalName), origin: origin, checksDestination: false)
        return .done
    }

    /// Commits a volume label (DEV-016): validated with the volume format's rules (FAT labels in
    /// upper case, at most 11 characters …); a valid new name is written by `file.rename` with
    /// the name as `.string` payload, which also registers the undo step. An invalid name keeps
    /// the editor open with the balloon's message.
    private func commitVolume(_ typed: String, session: RenameSession, tab: TabModel, continuation: RenameContinuation) async -> RenameCommitResult {
        guard let item = tab.contents.anyItem(withID: session.itemID), let volume = renamableVolume(of: item) else {
            finish(then: continuation)
            return .done
        }
        let validation = NameValidator.validateVolumeName(typed, fileSystem: volume.fileSystemType, isNetworkVolume: volume.isNetworkVolume,
                                                          isReadOnly: volume.isReadOnly)
        switch validation {
        case .empty:
            finish(then: continuation)
            return .done
        case .valid(let name):
            finish(then: continuation)
            guard name != volume.name else { return .done }
            let context = CommandContext(app: app, window: tab.window, tab: tab, surface: .programmatic, clickedItem: item,
                                         items: [item], payload: .string(name))
            await app.dispatcher.perform(.fileRename, in: context)
            return .done
        case .tooLong, .invalidCharacters, .cannotRename:
            return .invalid(validation.localizedDescription ?? "")
        }
    }

    /// The full display name for the typed text (OPS-092): the hidden extension is appended,
    /// unless `files.avoidDoubleExtension` is on and the text already ends with it.
    public func fullName(for typed: String, session: RenameSession) -> String {
        guard let hidden = session.hiddenExtension, !hidden.isEmpty else { return typed }
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if app.settings[AppSettings.Keys.filesAvoidDoubleExtension], trimmed.lowercased().hasSuffix("." + hidden.lowercased()) {
            return trimmed
        }
        return trimmed + "." + hidden
    }

    private enum ConflictResolution {
        case proceed(String)
        case merged
        case cancelled
    }

    private func resolveConflict(name: String, session: RenameSession, tab: TabModel, anchor: DialogAnchor) async -> ConflictResolution {
        let siblings = tab.directory?.table.rows ?? CompactItemTable()
        guard let existing = siblings.first(where: {
            $0.id != session.itemID && NameValidator.namesCollide($0.displayName, name, isCaseSensitive: session.rules.isCaseSensitive)
        }) else { return .proceed(name) }
        guard let dialogs = app.dialogs else { return .cancelled }
        let item = tab.directory?.item(withID: session.itemID)
        let bothFolders = session.isFolder && existing.isFolderLike
        let isPackage = item?.kind == .package || existing.kind == .package
        if bothFolders, !isPackage {
            let request = RenameConflictRequest(
                item: session.url, existing: existing.url, proposedName: name, kind: .folder,
                message: loc("rename.conflict.folder \(name)"), informativeText: nil, confirmTitle: loc("rename.conflict.merge")
            )
            guard await dialogs.resolveRenameConflict(request, anchor: anchor) == .merge else { return .cancelled }
            let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id, selectsResults: true)
            let parent = session.url.deletingLastPathComponent()
            await app.operations.submit(.transfer(mode: .move, items: [TransferItem(source: session.url, destinationFolder: parent, destinationName: name)]),
                                        origin: origin, checksDestination: false)
            return .merged
        }
        if session.isFolder != existing.isFolderLike {
            // OPS-063: a file and a folder cannot share a name.
            let message = session.isFolder ? loc("rename.conflict.fileExists") : loc("rename.conflict.folderExists")
            let request = RenameConflictRequest(
                item: session.url, existing: existing.url, proposedName: name, kind: .typeMismatch,
                message: message, informativeText: nil, confirmTitle: nil
            )
            _ = await dialogs.resolveRenameConflict(request, anchor: anchor)
            return .cancelled
        }
        let taken = Set(siblings.filter { $0.id != session.itemID }.map { $0.displayName.lowercased() })
        let generator = NameGenerator(style: app.settings[AppSettings.Keys.filesCopyNaming])
        let suggestion = generator.uniqueName(for: name, isFolder: false, strategy: .numbered) { candidate in
            taken.contains(candidate.lowercased())
        }
        let request = RenameConflictRequest(
            item: session.url, existing: existing.url, proposedName: name, kind: .file(suggestedName: suggestion),
            message: loc("rename.conflict.file"), informativeText: loc("rename.conflict.question \(session.originalName) \(suggestion)"),
            confirmTitle: loc("rename.conflict.renameTo \(suggestion)"),
            itemSize: item?.size, itemDateModified: item?.dateModified, existingSize: existing.size, existingDateModified: existing.dateModified
        )
        guard await dialogs.resolveRenameConflict(request, anchor: anchor) == .renameToSuggestion else { return .cancelled }
        return .proceed(suggestion)
    }

    private func commitMultiple(typed: String, session: RenameSession, tab: TabModel, continuation: RenameContinuation) async -> RenameCommitResult {
        let snapshot = tab.contents.snapshot
        let items = session.multipleItems.compactMap { snapshot.item(withID: $0) }
        let selected = Set(session.multipleItems)
        let outside = Set((tab.directory?.table.rows ?? CompactItemTable()).filter { !selected.contains($0.id) }.map { $0.displayName.lowercased() })
        let generator = NameGenerator(style: app.settings[AppSettings.Keys.filesCopyNaming])
        let names = generator.multiRenameNames(
            typedName: typed, focusedItemName: session.originalName,
            items: items.map { NameGenerator.MultiRenameItem(name: $0.displayName, isFolder: $0.isFolderLike) },
            showsExtensions: session.hiddenExtension == nil
        ) { candidate in outside.contains(candidate.lowercased()) }
        for newName in names {
            let validation = NameValidator.validate(newName, rules: session.rules, isFolder: false, isGenerated: true)
            if let error = validation.errors.first { return .invalid(error.localizedDescription) }
        }
        let entries = zip(items, names).map { BatchRenameEntry(url: $0.url, newName: $1) }
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id, selectsResults: true, undoActionOverride: .rename)
        tab.directory?.noteOwnChanges(to: items.map(\.id))
        finish(then: .end)
        _ = continuation
        await app.operations.submit(.batchRename(entries), origin: origin, checksDestination: false)
        return .done
    }

    private func finish(then continuation: RenameContinuation) {
        guard let session, let tab else { return }
        self.session = nil
        tab.browserView?.endRename()
        guard continuation != .end else { return }
        let rows = tab.contents.displayedRows
        let snapshot = tab.contents.snapshot
        guard let position = rows.firstIndex(where: { snapshot.id(atRow: $0) == session.itemID }) else { return }
        let next = continuation == .next ? position + 1 : position - 1
        guard rows.indices.contains(next) else { return }
        let item = snapshot[rows[next]]
        tab.selection.select(item.id, cause: .keyboardMove)
        begin(item: item.id)
    }
}
