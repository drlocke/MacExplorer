import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// The `edit.*` commands (OPS-001 … OPS-019, OPS-106 … OPS-111, NAV-018, A11Y-G042): Undo and
/// Redo, Cut, Copy, Paste and its variants, the Copy Path As ▸ family, Copy To ▸ and Move To ▸.
///
/// Validation reads only pasteboard types and the change count (OPS-012); every write goes
/// through the model's ``FileClipboard``, jobs through the ``FileOperationCenter``.
final class EditCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .editUndo, .editRedo, .editCut, .editCopy, .editPaste, .editMoveItemHere, .editPasteAlias, .editPasteAsNewFile,
        .editPasteAndMatchStyle, .editCopyAsPath, .editCopyAsPathUnquoted, .editCopyPathAsMenu, .editCopyName,
        .editCopyNameWithoutExtension, .editCopyParentPath, .editCopyHomeRelativePath, .editCopyAsUNCPath, .editCopyTo, .editMoveTo,
        .editCopyToFolder, .editMoveToFolder,
    ]

    /// The focus scopes of text fields (address, search, rename): their field editors handle the
    /// text commands themselves.
    static let textScopes: Set<KeyShortcut.Scope> = [.addressField, .searchField, .renameField]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        baseState(for: command, in: context).withOptionAlternate(of: command, in: context)
    }

    private func baseState(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .editUndo:
            return CommandState(isEnabled: app.undo.canUndo, title: context.showsItemTitles ? .text(app.undo.undoMenuTitle) : nil)
        case .editRedo:
            return CommandState(isEnabled: app.undo.canRedo, title: context.showsItemTitles ? .text(app.undo.redoMenuTitle) : nil)
        case .editCut:
            let enabled = !Self.realItems(in: context).isEmpty && context.capabilities.canCutItems && context.archiveFree
                && !context.itemsOnReadOnlyVolume
            return CommandState.enabledIf(enabled).titled(enabled ? context.itemTitle(command) : nil)
        case .editCopy:
            if let files = Self.deviceFiles(in: context) {
                // DEV-028: the files of a camera or phone are copied out as their originals.
                return CommandState.enabled.titled(context.itemTitle(command, count: files.count))
            }
            let items = Self.copyableItems(in: context)
            let enabled = !items.isEmpty
            return CommandState.enabledIf(enabled).titled(enabled ? context.itemTitle(command, count: items.count) : nil)
        case .editPaste, .editMoveItemHere, .editPasteAlias:
            return pasteState(command, in: context)
        case .editPasteAsNewFile:
            guard app.clipboard.canPasteAsNewFile else { return .hidden }
            return .enabledIf(pasteDestination(in: context) != nil || context.libraryWithoutSaveLocation != nil)
        case .editPasteAndMatchStyle:
            // Only text fields paste text; their field editors perform it (`pasteAsPlainText:`).
            return .enabledIf(context.focus.map(Self.textScopes.contains) ?? false)
        case .editCopyAsPath, .editCopyAsPathUnquoted, .editCopyPathAsMenu, .editCopyParentPath, .editCopyHomeRelativePath:
            return .enabledIf(!pathTargets(in: context).isEmpty)
        case .editCopyName, .editCopyNameWithoutExtension:
            return .enabledIf(!context.items.isEmpty || context.location?.folderURL != nil)
        case .editCopyAsUNCPath:
            let targets = pathTargets(in: context)
            return .enabledIf(!targets.isEmpty && targets.allSatisfy { uncPath(of: $0, in: context) != nil })
        case .editCopyTo, .editMoveTo:
            if command == .editCopyTo, Self.deviceFiles(in: context) != nil { return .enabled }
            let canMove = context.capabilities.canCutItems && !context.itemsOnReadOnlyVolume
            let enabled = !context.fileItems.isEmpty && context.archiveFree && (command == .editCopyTo || canMove)
            return .enabledIf(enabled)
        case .editCopyToFolder, .editMoveToFolder:
            if command == .editCopyToFolder, Self.deviceFiles(in: context) != nil { return .enabledIf(app.dialogs != nil) }
            let canMove = context.capabilities.canCutItems && !context.itemsOnReadOnlyVolume
            let enabled = !context.fileItems.isEmpty && context.archiveFree && app.dialogs != nil && (command == .editCopyToFolder || canMove)
            return .enabledIf(enabled)
        default:
            return .disabled
        }
    }

    /// The targeted items that are files on disk or archive entries (no hosts, shares, devices,
    /// libraries or other virtual items).
    static func realItems(in context: CommandContext) -> [FileItem] {
        context.items.filter { $0.kind != .virtual && !VirtualItems.isVirtual($0) }
    }

    /// What Copy puts on the pasteboard (OPS-001): the real items of search results, the Trash,
    /// navigation nodes and folders, plus the folder a mounted share leads to; virtual items
    /// without a file (Network hosts, the This Mac root, devices) are left out, so a selection of
    /// only those disables Copy.
    static func copyableItems(in context: CommandContext) -> [FileItem] {
        context.items.compactMap { item in
            guard VirtualItems.isVirtual(item) || item.kind == .virtual else { return item }
            guard case .folder(let url)? = VirtualItems.navigationLocation(of: item) else { return nil }
            return FileItem(url: url, displayName: item.displayName, kind: .folder)
        }
    }

    /// The selected files of a camera or phone (DEV-028), `nil` unless every targeted item is
    /// one: Copy and Copy To download them and copy the originals. Device folders cannot be
    /// copied out this way.
    static func deviceFiles(in context: CommandContext) -> [FileItem]? {
        guard let targets = context.deviceItemTargets, targets.folders.isEmpty, !targets.files.isEmpty else { return nil }
        return context.items
    }

    /// The folder a paste goes into: the clicked folder of "Paste Into Folder", else the
    /// location's paste destination (VIEWS-G235: the tab's root folder).
    private func pasteDestination(in context: CommandContext) -> URL? {
        if context.targetKind == .folder || context.targetKind == .navigationFolder { return context.destinationFolder }
        guard context.capabilities.canPaste else { return nil }
        return context.destinationFolder
    }

    private func pasteState(_ command: CommandID, in context: CommandContext) -> CommandState {
        let clipboard = context.app.clipboard
        guard clipboard.canPaste else {
            return .unavailable(CommandTexts.nothingToPaste)
        }
        guard pasteDestination(in: context) != nil else {
            // A library without a save location explains itself when pasted into (DEV-112).
            return .enabledIf(command != .editPasteAlias && context.libraryWithoutSaveLocation != nil)
        }
        var state = CommandState.enabled
        let isFolderTarget = context.targetKind == .folder || context.targetKind == .navigationFolder
        if command == .editPaste, isFolderTarget {
            state.title = .selection(.variant(.pasteIntoFolder))
        } else if command != .editPasteAlias, context.showsItemTitles, let count = clipboard.ownedItemCount, count > 1 {
            state.title = .selection(.count(count))
        }
        return state
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .editUndo:
            return undoResult(await app.undo.undo(anchor: context.dialogAnchor, invokingTabID: context.tab?.id))
        case .editRedo:
            return undoResult(await app.undo.redo(anchor: context.dialogAnchor, invokingTabID: context.tab?.id))
        case .editCut:
            let items = Self.realItems(in: context)
            guard !items.isEmpty else { return .unavailable }
            return app.clipboard.cut(items, windowID: context.window?.id) ? .performed : .unavailable
        case .editCopy:
            if let files = Self.deviceFiles(in: context) {
                return await app.clipboard.copyDeviceFiles(files, windowID: context.window?.id) ? .performed : .unavailable
            }
            let items = Self.copyableItems(in: context)
            guard !items.isEmpty else { return .unavailable }
            return app.clipboard.copy(items, windowID: context.window?.id) ? .performed : .unavailable
        case .editPaste, .editMoveItemHere:
            guard let folder = pasteDestination(in: context) else { return await context.explainMissingSaveLocation() ?? .unavailable }
            return pasteResult(await app.clipboard.paste(into: folder, origin: context.origin(), forcesMove: command == .editMoveItemHere))
        case .editPasteAlias:
            guard let folder = pasteDestination(in: context) else { return .unavailable }
            return pasteResult(await app.clipboard.pasteAlias(into: folder, origin: context.origin()))
        case .editPasteAsNewFile:
            guard let folder = pasteDestination(in: context) else { return await context.explainMissingSaveLocation() ?? .unavailable }
            return pasteResult(await app.clipboard.pasteAsNewFile(into: folder, origin: context.origin(renaming: true)))
        case .editPasteAndMatchStyle, .editCopyPathAsMenu:
            return .performed
        case .editCopyAsPath:
            app.clipboard.copyPaths(of: pathTargets(in: context), windowID: context.window?.id)
        case .editCopyAsPathUnquoted:
            app.clipboard.copyPaths(of: pathTargets(in: context), format: .plain, windowID: context.window?.id)
        case .editCopyName, .editCopyNameWithoutExtension:
            let names = nameTargets(in: context).map { item in
                command == .editCopyName ? item.displayName : NameGenerator.split(item.displayName, isFolder: item.isFolderLike).base
            }
            copyText(names, in: context)
        case .editCopyParentPath:
            var parents: [String] = []
            for url in pathTargets(in: context) {
                let parent = url.parentFolder.commandPath
                if !parents.contains(parent) { parents.append(parent) }
            }
            copyText(parents, in: context)
        case .editCopyHomeRelativePath:
            let home = app.homeDirectory
            copyText(pathTargets(in: context).map { FileClipboard.pathText($0, format: .plain, abbreviatesHome: true, home: home) }, in: context)
        case .editCopyAsUNCPath:
            copyText(pathTargets(in: context).compactMap { uncPath(of: $0, in: context) }, in: context)
        case .editCopyTo, .editMoveTo:
            guard case .url(let destination)? = context.payload else { return .performed }
            return await transfer(to: destination, moving: command == .editMoveTo, in: context)
        case .editCopyToFolder, .editMoveToFolder:
            return await chooseDestination(moving: command == .editMoveToFolder, in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    private func undoResult(_ outcome: UndoOutcome) -> CommandResult {
        switch outcome {
        case .performed, .discarded: .performed
        case .nothingToUndo: .unavailable
        case .kept: .cancelled
        }
    }

    private func pasteResult(_ result: PasteResult) -> CommandResult {
        switch result {
        case .submitted, .sameFolder: .performed
        case .nothingToPaste: .unavailable
        case .cancelled: .cancelled
        }
    }

    // MARK: Paths (OPS-014, OPS-016, NAV-018)

    /// The URLs the path commands copy: the items in view order, else the current or clicked folder.
    private func pathTargets(in context: CommandContext) -> [URL] {
        let files = context.fileItems.filter { $0.archivePath == nil }
        if !context.items.isEmpty { return files.map(\.url) }
        return context.location?.folderURL.map { [$0] } ?? []
    }

    private func nameTargets(in context: CommandContext) -> [FileItem] {
        if !context.items.isEmpty { return context.items }
        return context.currentFolderItem.map { [$0] } ?? []
    }

    private func uncPath(of url: URL, in context: CommandContext) -> String? {
        let shares = context.app.volumes.volumes.compactMap { volume in
            volume.remountURL.map { NetworkPathParser.MountedShare(mountPoint: volume.mountPoint, remountURL: $0) }
        }
        guard !shares.isEmpty else { return nil }
        return NetworkPathParser.networkPath(for: url, mounts: shares, style: .unc)
    }

    private func copyText(_ lines: [String], in context: CommandContext) {
        guard !lines.isEmpty else { return }
        context.app.clipboard.copyText(lines.joined(separator: "\n"))
        context.app.feedback.report(lines.count == 1 ? CommandTexts.textCopied : CommandTexts.linesCopied(lines.count), category: .clipboard,
                                    windowID: context.window?.id)
    }

    // MARK: Copy To / Move To (OPS-017, OPS-018, A11Y-G042)

    private func transfer(to destination: URL, moving: Bool, in context: CommandContext) async -> CommandResult {
        let app = context.app
        var sources = context.fileItems.map(\.url)
        if !moving, let files = Self.deviceFiles(in: context) {
            // DEV-028: the originals are downloaded from the device first, then copied.
            do {
                sources = try await app.devices.export(files)
            } catch {
                context.report(error.asExplorerError)
                return .performed
            }
        }
        guard !sources.isEmpty else { return .unavailable }
        let intent: FileOperationIntent = moving ? .move(sources: sources, destination: destination) : .copy(sources: sources, destination: destination)
        let id = await app.operations.submit(intent, origin: context.origin(selects: false))
        if id != nil {
            await app.stores.recentDestinations.record(destination, operation: moving ? .moveTo : .copyTo, displayName: app.displayName(ofFolder: destination))
        }
        return .submitted(id)
    }

    private func chooseDestination(moving: Bool, in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let recent = await context.app.stores.recentDestinations.destinations().filter(\.isEnabled).map(\.url)
        // "Select the place where you want to move “a.txt”" names a single item (OPS-017, OPS-018).
        let items = moving ? context.fileItems : (Self.deviceFiles(in: context) ?? context.fileItems)
        let request = FolderPickerRequest(purpose: moving ? .moveTo : .copyTo, itemCount: items.count, recentDestinations: recent,
                                          initialFolder: context.locationFolder, itemName: items.count == 1 ? items[0].displayName : nil)
        guard let destination = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
        return await transfer(to: destination, moving: moving, in: context)
    }
}
