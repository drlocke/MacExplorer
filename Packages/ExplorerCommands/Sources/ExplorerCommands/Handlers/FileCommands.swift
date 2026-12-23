import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import Foundation

/// The item-management part of the `file.*` commands: New Window, New Folder and New ▸, Rename,
/// Batch Rename, Duplicate, Create Alias, Properties, Print, Quick access pins, Favorites, Recent,
/// Move to Trash, Delete Permanently and Show Delete Confirmation (OPS-021, OPS-075 … OPS-102,
/// PANE-043, PANE-106, DEV-147).
/// Opening items is ``OpenCommands``.
final class FileCommands: CommandHandler {
    let environment: CommandEnvironment
    /// Whether the first-pin tip was shown in this session (MAC-G032).
    private var didShowPinTip = false
    /// The `ui.dismissedTips` identifier of the first-pin tip.
    static let firstPinTipID = "finderSidebar.firstPin"

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .fileNewWindow, .fileNewFolder, .fileNewFolderWithSelection, .fileNewMenu, .fileNewAlias, .fileNewSymbolicLink,
        .fileNewTextDocument, .fileNewRichTextDocument, .fileNewBitmapImage, .fileNewCompressedFolder, .fileNewFromTemplate,
        .fileOpenTemplatesFolder, .fileProperties, .fileRename, .fileBatchRename, .fileDuplicate, .fileCreateAlias,
        .filePinToQuickAccess, .fileRemoveFromQuickAccess, .fileAddToFavorites, .fileRemoveFromRecent, .fileMoveToTrash,
        .fileDeletePermanently, .filePrint, .fileManageFileMenu, .fileMoreOptionsMenu, .trashShowDeleteConfirmation,
    ]

    /// The built-in template of each New ▸ command.
    static let builtInTemplates: [CommandID: NewItemTemplate.BuiltIn] = [
        .fileNewTextDocument: .textDocument, .fileNewRichTextDocument: .richTextDocument,
        .fileNewBitmapImage: .bitmapImage, .fileNewCompressedFolder: .compressedFolder,
    ]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        // MENUS-G9: a key equivalent that reaches the menu while a text field edits stays enabled,
        // so its chord is not swallowed by a disabled item; performing it edits the text.
        if Self.textFieldKeyCommands.contains(command), editsText(context) { return .enabled }
        return baseState(for: command, in: context).withOptionAlternate(of: command, in: context)
    }

    /// The window-scope key equivalents that a text field's own editing keys share (⌘⌫ and ⌦
    /// of Move to Trash, ⇧⌦ of Delete Permanently, F2 of Rename).
    static let textFieldKeyCommands: Set<CommandID> = [.fileMoveToTrash, .fileDeletePermanently, .fileRename]

    /// Whether the command comes from a key press while the rename, address or search field
    /// edits (MENUS-G9): then it changes only the text.
    func editsText(_ context: CommandContext) -> Bool {
        guard let focus = context.focus, EditCommands.textScopes.contains(focus) else { return false }
        return context.surface == .keyboard || (context.surface == .menuBar && environment.isHandlingKeyEvent())
    }

    private func baseState(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .fileNewWindow, .fileMoreOptionsMenu:
            return .enabled
        case .fileNewFolder, .fileNewMenu, .fileNewTextDocument, .fileNewRichTextDocument, .fileNewBitmapImage, .fileNewCompressedFolder:
            // A library without a save location explains itself (DEV-112).
            return .enabledIf(context.newItemFolder != nil || context.libraryWithoutSaveLocation != nil)
        case .fileNewAlias, .fileNewSymbolicLink:
            return .enabledIf(context.newItemFolder != nil && context.app.dialogs != nil)
        case .fileNewFromTemplate:
            if context.payload == nil { return .enabledIf(context.newItemFolder != nil && context.app.dialogs != nil && environment.templates != nil) }
            return .enabledIf(context.newItemFolder != nil && environment.templates != nil)
        case .fileOpenTemplatesFolder:
            return .enabledIf(environment.templates != nil)
        case .fileNewFolderWithSelection:
            let enabled = !context.fileItems.isEmpty && !context.itemsAreArchiveEntries && context.newItemFolder != nil
            return CommandState.enabledIf(enabled).titled(enabled && context.itemCount > 1 ? .selection(.count(context.itemCount)) : nil)
        case .fileProperties:
            return .enabledIf(context.app.dialogs != nil && (!context.items.isEmpty || context.location != nil))
        case .fileRename:
            return renameState(in: context)
        case .fileBatchRename:
            return .enabledIf(context.app.dialogs != nil && context.capabilities.canRenameItems && !context.fileItems.isEmpty && !context.itemsAreArchiveEntries
                              && !context.itemsOnReadOnlyVolume)
        case .fileDuplicate:
            return .enabledIf(canWriteBesideItems(context))
        case .fileCreateAlias:
            if NetworkCommands.aliasHost(in: context) != nil { return .enabled }
            return CommandState.enabledIf(canWriteBesideItems(context)).titled(context.itemTitle(command))
        case .filePinToQuickAccess:
            return pinState(in: context)
        case .fileRemoveFromQuickAccess:
            // A payload is a frequent folder of Go ▸ Frequent Folders (its ⌥ "Remove from List").
            if case .url? = context.payload { return .enabled }
            return .enabledIf(context.location == .home && !context.folderItems.isEmpty)
        case .fileAddToFavorites:
            let files = context.fileItems.filter { !$0.isFolderLike }
            guard !files.isEmpty, files.count == context.items.count, context.archiveFree else { return .disabled }
            let allFavorites = files.allSatisfy { context.app.stores.favorites.isFavorite($0.url) }
            return CommandState(checkState: allFavorites ? .on : .off, title: allFavorites ? .selection(.variant(.alternate)) : nil)
        case .fileRemoveFromRecent:
            return .enabledIf(context.location == .home && context.fileItems.contains { !$0.isFolderLike })
        case .fileMoveToTrash:
            if let state = deviceDeleteState(in: context) { return state }
            guard !context.isInTrash else { return .disabled }
            let enabled = !context.fileItems.isEmpty && context.capabilities.canMoveItemsToTrash && context.archiveFree && !context.itemsOnReadOnlyVolume
            return CommandState.enabledIf(enabled).titled(enabled ? context.itemTitle(command) : nil)
        case .fileDeletePermanently:
            if let state = deviceDeleteState(in: context) { return state }
            let canDelete = context.capabilities.canDeleteItems || context.capabilities.canMoveItemsToTrash
            return .enabledIf(!context.fileItems.isEmpty && canDelete && context.archiveFree && !context.itemsOnReadOnlyVolume)
        case .filePrint:
            let files = context.fileItems.filter { !$0.isFolderLike }
            return .enabledIf(environment.printer != nil && !files.isEmpty && files.count == context.items.count && context.archiveFree)
        case .fileManageFileMenu:
            return .enabledIf(!context.items.isEmpty)
        case .trashShowDeleteConfirmation:
            return .toggle(context.app.settings[AppSettings.Keys.filesConfirmTrash])
        default:
            return .disabled
        }
    }

    // MARK: Devices (DEV-028)

    /// Delete / Delete Permanently on the files of a camera or phone read "Delete from
    /// Device…"; folders on a device cannot be deleted. `nil` outside devices.
    private func deviceDeleteState(in context: CommandContext) -> CommandState? {
        guard let targets = context.deviceItemTargets else { return nil }
        let enabled = targets.folders.isEmpty && environment.deviceContent(in: context.app) != nil
        return CommandState(isEnabled: enabled, title: .text(DeviceBrowser.deleteFromDeviceTitle))
    }

    /// Delete from Device… (DEV-028): always asks ("You can't undo this action."), deletes the
    /// files through ImageCaptureCore and reloads the device folder.
    private func deleteFromDevice(_ targets: DeviceTargets, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard targets.folders.isEmpty, let service = environment.deviceContent(in: app), let dialogs = app.dialogs else { return .unavailable }
        let deviceName = app.devices.device(targets.device)?.displayName ?? targets.device.rawValue
        let message = targets.names.count == 1
            ? DeviceBrowser.deleteConfirmation(itemName: targets.names[0], deviceName: deviceName)
            : DeviceBrowser.deleteConfirmation(count: targets.names.count, deviceName: deviceName)
        let request = AlertRequest(message: message, buttons: [AlertButton(id: "delete", title: CommandTexts.deleteButton, role: .destructive), .cancel],
                                   style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "delete" else { return .cancelled }
        do {
            let failed = try await service.delete(targets.paths, from: targets.device)
            if !failed.isEmpty { context.report(CommandTexts.deviceDeleteFailed(failed.count), error: true) }
        } catch {
            context.report(error)
        }
        context.tab?.refresh()
        return .performed
    }

    /// Whether File ▸ Rename (F2) acts on the navigation pane: the menu bar or the keyboard while
    /// the tree has the focus (PANE-025); the chrome renames the selected node in place.
    static func renamesNavigationNode(in context: CommandContext) -> Bool {
        guard context.targetKind == nil, context.surface == .menuBar || context.surface == .keyboard else { return false }
        return context.window?.chrome?.focusedArea == .navigationPane
    }

    private func renameState(in context: CommandContext) -> CommandState {
        if Self.renamesNavigationNode(in: context) { return .enabled }
        if Self.targetsVolume(context) {
            // Rename Volume… (DEV-016, PANE-031): one renamable local volume; network and
            // read-only volumes cannot be renamed.
            let enabled = Self.renamableVolume(in: context) != nil && environment.drives != nil
            return CommandState(isEnabled: enabled, title: .selection(.variant(.renameVolume)))
        }
        guard let first = context.items.first else { return .disabled }
        guard context.capabilities.canRenameItems, first.kind != .virtual, context.archiveFree, context.tab != nil, !context.itemsOnReadOnlyVolume else {
            return .disabled
        }
        return CommandState.enabledIf(true).titled(context.itemTitle(.fileRename))
    }

    // MARK: Rename Volume… (DEV-016, PANE-031)

    /// The context-menu targets that are volume nodes or tiles.
    static let volumeTargetKinds: Set<ContextMenuLayout.TargetKind> = [
        .internalVolume, .removableVolume, .networkVolume, .navigationInternalVolume, .navigationRemovableVolume, .navigationNetworkVolume,
    ]

    /// The volume nodes of the navigation pane (renamed in the tree's own row editor).
    static let navigationVolumeKinds: Set<ContextMenuLayout.TargetKind> = [.navigationInternalVolume, .navigationRemovableVolume, .navigationNetworkVolume]

    /// Whether Rename acts on a volume: a volume item is targeted or a volume node was clicked.
    static func targetsVolume(_ context: CommandContext) -> Bool {
        if context.items.contains(where: { $0.kind == .volume }) { return true }
        guard let kind = context.targetKind else { return false }
        return volumeTargetKinds.contains(kind)
    }

    /// The one targeted volume when it can be renamed: local, writable and of a format whose
    /// label can be changed (`VolumeRecord.capabilities.isRenamable`).
    static func renamableVolume(in context: CommandContext) -> VolumeRecord? {
        guard context.items.count <= 1, let volume = DriveCommands.singleVolume(in: context) else { return nil }
        guard volume.capabilities.isRenamable, !volume.isNetworkVolume, !volume.isReadOnly else { return nil }
        return volume
    }

    /// Rename Volume…: without a payload the name is edited inline (the navigation pane's row or
    /// the This Mac tile); the inline editor commits by performing `file.rename` again with the
    /// typed name as `.string` payload, which renames the volume (one undo step).
    private func renameVolume(in context: CommandContext) async -> CommandResult {
        guard let volume = Self.renamableVolume(in: context) else { return .unavailable }
        guard case .string(let typed)? = context.payload else {
            if let kind = context.targetKind, Self.navigationVolumeKinds.contains(kind) {
                return context.window?.chrome?.renameSelectedNavigationNode() == true ? .performed : .unavailable
            }
            guard let tab = context.tab, let item = context.items.first(where: { $0.kind == .volume }) else { return .unavailable }
            return tab.rename.begin(item: item.id) ? .performed : .unavailable
        }
        return await Self.renameVolume(volume, to: typed, environment: environment, in: context)
    }

    /// Validates and writes a volume name; the rename back is the undo step. An invalid name is
    /// reported with the rename balloon's message ("The name is too long for this volume.").
    static func renameVolume(_ volume: VolumeRecord, to typed: String, environment: CommandEnvironment,
                             in context: CommandContext) async -> CommandResult {
        guard let drives = environment.drives else { return .unavailable }
        let validation = NameValidator.validateVolumeName(typed, fileSystem: volume.fileSystemType, isNetworkVolume: volume.isNetworkVolume,
                                                          isReadOnly: volume.isReadOnly)
        switch validation {
        case .empty:
            return .cancelled
        case .valid(let name) where name == volume.name:
            return .performed
        case .valid:
            break
        case .tooLong, .invalidCharacters, .cannotRename:
            context.report(validation.localizedDescription ?? "", error: true)
            return .unavailable
        }
        let previous = volume.name
        let written: String
        do throws(ExplorerError) {
            written = try await drives.renameVolume(volume, to: typed, administrator: environment.administrator)
        } catch {
            if error.kind != .cancelled { context.report(error) }
            return .performed
        }
        let app = context.app
        app.undo.register(volumeRenameStep(mountPoint: volume.mountPoint, to: previous, drives: drives, environment: environment, app: app),
                          windowID: context.window?.id, tabID: context.tab?.id)
        _ = written
        return .performed
    }

    /// The undo step of a volume rename: renames the volume at `mountPoint` to `name` and
    /// returns the step that renames it back (Redo).
    static func volumeRenameStep(mountPoint: URL, to name: String, drives: any DriveServicing, environment: CommandEnvironment,
                                 app: AppModel) -> ModelUndoStep {
        ModelUndoStep(actionName: CommandTexts.actionName(of: .fileRename, variant: .renameVolume)) { [weak app] in
            guard let app, let volume = app.volumes.volume(mountedAt: mountPoint) else { return nil }
            let current = volume.name
            do throws(ExplorerError) {
                _ = try await drives.renameVolume(volume, to: name, administrator: environment.administrator)
            } catch {
                app.feedback.report(error.message, category: .feedback, kind: .error, windowID: app.keyWindow?.id, beep: true)
                return nil
            }
            return volumeRenameStep(mountPoint: mountPoint, to: current, drives: drives, environment: environment, app: app)
        }
    }

    /// Duplicate and Create Alias write next to the items: they need real files and a location
    /// whose items can be created beside (not the Trash, not archives, not read-only volumes).
    private func canWriteBesideItems(_ context: CommandContext) -> Bool {
        guard !context.fileItems.isEmpty, !context.isInTrash, context.archiveFree else { return false }
        if context.isSearchResults || context.isTagView || context.isStoragePage || context.location == .home { return !context.itemsOnReadOnlyVolume }
        return context.capabilities.canCreateItems
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if Self.textFieldKeyCommands.contains(command), editsText(context) {
            // MENUS-G9: ⌘⌫ deletes to the start of the line in the field; F2 changes nothing.
            if command != .fileRename { _ = environment.forwardDeleteKeyToFieldEditor() }
            return .performed
        }
        switch command {
        case .fileNewWindow:
            await openNewWindow(in: context)
        case .fileNewFolder:
            guard let folder = context.newItemFolder else { return await context.explainMissingSaveLocation() ?? .unavailable }
            return .submitted(await app.operations.submit(.newFolder(in: folder, name: nil), origin: context.origin(renaming: true)))
        case .fileNewFolderWithSelection:
            guard let folder = context.newItemFolder else { return .unavailable }
            let urls = context.fileItems.map(\.url)
            return .submitted(await app.operations.submit(.newFolderWithSelection(items: urls, in: folder), origin: context.origin(renaming: true)))
        case .fileNewMenu, .fileMoreOptionsMenu, .fileManageFileMenu:
            return .performed
        case .fileNewTextDocument, .fileNewRichTextDocument, .fileNewBitmapImage, .fileNewCompressedFolder:
            guard let type = Self.builtInTemplates[command] else { return .unavailable }
            guard let folder = context.newItemFolder else { return await context.explainMissingSaveLocation() ?? .unavailable }
            return .submitted(await app.operations.submit(.newItem(template: .builtIn(type), in: folder), origin: context.origin(renaming: true)))
        case .fileNewFromTemplate:
            return await newFromTemplate(in: context)
        case .fileNewAlias, .fileNewSymbolicLink:
            return await newLink(command, in: context)
        case .fileOpenTemplatesFolder:
            guard let templates = environment.templates else { return .unavailable }
            do {
                let folder = try await templates.ensureTemplatesFolder()
                await app.openIntents.perform(.navigate(.folder(at: folder), selecting: []), in: context.tab)
            } catch {
                context.report(error)
            }
        case .fileProperties:
            return await showProperties(in: context)
        case .fileRename where context.payload == nil && Self.renamesNavigationNode(in: context):
            // F2 in the navigation pane edits the selected node (a volume node too), not the
            // tab's selection; the tree commits a volume's name with a `.string` payload.
            return context.window?.chrome?.renameSelectedNavigationNode() == true ? .performed : .unavailable
        case .fileRename where Self.targetsVolume(context):
            return await renameVolume(in: context)
        case .fileRename:
            guard let tab = context.tab else { return .unavailable }
            let target = context.clickedItem?.id ?? (tab.selection.focusedItem.map(\.id) ?? context.items.first?.id)
            return tab.rename.begin(item: target) ? .performed : .unavailable
        case .fileBatchRename:
            return await batchRename(in: context)
        case .fileDuplicate:
            return .submitted(await app.operations.submit(.duplicate(items: context.fileItems.map(\.url)), origin: context.origin()))
        case .fileCreateAlias:
            if let host = NetworkCommands.aliasHost(in: context) { return await NetworkCommands.createHostAlias(host, in: context) }
            let intent = FileOperationIntent.createAliases(targets: context.fileItems.map(\.url), in: nil, kind: .createAlias)
            return .submitted(await app.operations.submit(intent, origin: context.origin()))
        case .filePinToQuickAccess:
            return await togglePins(in: context)
        case .fileRemoveFromQuickAccess:
            if case .url(let folder)? = context.payload {
                _ = app.stores.recentItems.hideFrequent(folder)
                return .performed
            }
            for folder in context.folderItems {
                if app.stores.quickAccess.isPinned(folder.url) {
                    _ = app.stores.quickAccess.unpin(folder.url)
                } else {
                    _ = app.stores.recentItems.hideFrequent(folder.url)
                }
            }
        case .fileAddToFavorites:
            return await toggleFavorites(in: context)
        case .fileRemoveFromRecent:
            _ = app.stores.recentItems.hideRecent(context.fileItems.filter { !$0.isFolderLike }.map(\.url))
        case .fileMoveToTrash where context.deviceItemTargets != nil, .fileDeletePermanently where context.deviceItemTargets != nil:
            guard let targets = context.deviceItemTargets else { return .unavailable }
            return await deleteFromDevice(targets, in: context)
        case .fileMoveToTrash:
            return .submitted(await app.operations.moveToTrash(context.fileItems.map(\.url), origin: context.origin(selects: false)))
        case .fileDeletePermanently:
            return .submitted(await app.operations.deletePermanently(context.fileItems.map(\.url), origin: context.origin(selects: false)))
        case .filePrint:
            return await printItems(in: context)
        case .trashShowDeleteConfirmation:
            // OPS-077: the same key as Settings ▸ Files ▸ "Display delete confirmation dialog".
            app.set(!app.settings[AppSettings.Keys.filesConfirmTrash], for: AppSettings.Keys.filesConfirmTrash)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Add to Favorites / Remove from Favorites (PANE-045): with every file a favorite they are
    /// removed, otherwise the others are added; with `navigation.home.tagFavoriteFiles` on, the
    /// added files also get the Finder tag "Favorite" / „Favorit“ through a property job.
    private func toggleFavorites(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let files = context.fileItems.filter { !$0.isFolderLike }
        let favorites = app.stores.favorites
        if files.allSatisfy({ favorites.isFavorite($0.url) }) {
            for file in files { _ = favorites.remove(file.url) }
            return .performed
        }
        var added: [FileItem] = []
        for file in files where !favorites.isFavorite(file.url) {
            if case .added = await favorites.add(file.url) { added.append(file) }
        }
        guard app.settings[AppSettings.Keys.navigationHomeTagFavoriteFiles] else { return .performed }
        let tagName = FavoritesStore.favoriteTagName
        let untagged = added.filter { item in !item.tags.contains { $0.name.caseInsensitiveCompare(tagName) == .orderedSame } }
        guard !untagged.isEmpty else { return .performed }
        app.stores.tags.recordUsage(of: [tagName])
        let intent = FileOperationIntent.writeProperties(targets: untagged.map(\.url), changes: [.addTags([FinderTag(name: tagName)])])
        return .submitted(await app.operations.submit(intent, origin: context.origin(selects: false)))
    }

    /// TAB-030 / NAV-121: ⌘N shows the current folder (`general.newWindowOpens = currentFolder`,
    /// the scope folder of a search) or the start location; the new window has an empty history.
    private func openNewWindow(in context: CommandContext) async {
        let app = context.app
        var location: Location?
        if app.settings[AppSettings.Keys.generalNewWindowOpens] == .currentFolder, let current = context.tab?.location {
            if case .search(let request) = current { location = request.scope } else { location = current }
        }
        if location == nil { location = await app.startLocations.resolve().location }
        await app.openWindow(at: location)
    }

    private func newFromTemplate(in context: CommandContext) async -> CommandResult {
        guard let folder = context.newItemFolder, let provider = environment.templates else { return .unavailable }
        let templates: [NewItemTemplate]
        do {
            templates = try await provider.templates()
        } catch {
            context.report(error)
            return .performed
        }
        var template: NewItemTemplate
        if case .string(let identifier)? = context.payload {
            guard let chosen = templates.first(where: { $0.id == identifier }) else { return .unavailable }
            template = chosen
        } else {
            guard let dialogs = context.app.dialogs,
                  let result = await dialogs.newFromTemplate(NewFromTemplateRequest(destination: folder, templates: templates), anchor: context.dialogAnchor) else {
                return .cancelled
            }
            template = result.template
            let name = result.name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { template.defaultName = name }
        }
        return .submitted(await context.app.operations.submit(.newItem(template: template, in: folder), origin: context.origin(renaming: true)))
    }

    /// New ▸ Alias… and Symbolic Link… (OPS-102, OPS-104): Alias… runs the New Alias wizard of
    /// the dialog presenter (`DialogPresenting.newAlias`, or a host's own
    /// ``CommandPanelPresenting/newAliasWizard(in:anchor:)``); Symbolic Link… lets the user
    /// choose the original.
    private func newLink(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard let folder = context.newItemFolder, let dialogs = context.app.dialogs else { return .unavailable }
        if command == .fileNewAlias {
            let result: NewAliasResult?
            switch await environment.panels?.newAliasWizard(in: folder, anchor: context.dialogAnchor) ?? .unsupported {
            case .create(let target, let name): result = NewAliasResult(target: target.wizardTarget, name: name)
            case .cancelled: return .cancelled
            case .unsupported: result = await dialogs.newAlias(NewAliasRequest(folder: folder), anchor: context.dialogAnchor)
            }
            guard let result else { return .cancelled }
            return await createFromAliasWizard(result, in: folder, context: context)
        }
        let request = FolderPickerRequest(purpose: .chooseFolder, initialFolder: folder, allowsFiles: true)
        guard let target = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
        return .submitted(await context.app.operations.submit(.createSymbolicLink(target: target, in: folder, name: nil), origin: context.origin(renaming: true)))
    }

    /// The extensions of location files (`LocationFileJob.pathExtension(for:)`), which a typed
    /// name does not keep twice.
    static let locationFileExtensions: Set<String> = ["inetloc", "afploc", "ftploc", "vncloc", "mailloc", "newsloc", "fileloc"]

    /// The New Alias wizard's result with the name typed on step 2 (OPS-102), validated like
    /// every new name and numbered when taken, as one undoable job built by the Model's intents:
    /// an alias for an item (`createNamedAlias`; a symbolic link with `files.aliasKind =
    /// symbolicLink`), an internet shortcut for a web or mail address (OPS-103: `.webloc` or
    /// `.url` per `files.internetShortcutFormat`) and a location file for a server address
    /// (`.inetloc`, `.afploc` … by scheme). A drop box asks first (NAV-G022, in `submit`).
    private func createFromAliasWizard(_ result: NewAliasResult, in folder: URL, context: CommandContext) async -> CommandResult {
        let intent: FileOperationIntent = switch result.target {
        case .item(let original):
            .createAliases(targets: [original], in: folder, kind: .createAlias, name: result.name)
        case .internetShortcut(let link):
            .createInternetShortcut(link: link, title: nil, in: folder, name: Self.baseName(of: result.name, dropping: ["webloc", "url"]))
        case .locationFile(let address):
            .createLocationFile(address: address, in: folder, name: Self.baseName(of: result.name, dropping: Self.locationFileExtensions))
        }
        return .submitted(await context.app.operations.submit(intent, origin: context.origin()))
    }

    /// A typed shortcut name without the extension its file gets anyway ("Example.webloc" →
    /// "Example"), so the file is not named "Example.webloc.webloc".
    static func baseName(of name: String, dropping extensions: Set<String>) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (trimmed as NSString).pathExtension.lowercased()
        let base = (trimmed as NSString).deletingPathExtension
        return extensions.contains(ext) && !base.isEmpty ? base : trimmed
    }

    /// PANE-106: the selection, else the current folder; virtual locations show their own
    /// Properties (This Mac, Trash, libraries).
    private func showProperties(in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let urls = context.items.filter { $0.kind != .virtual }.map(\.url)
        if !urls.isEmpty {
            // CMD-277 (Appendix A §5.7): an alias's or symbolic link's Properties open on the Alias tab.
            let isLink = context.singleItem.map { $0.kind == .alias || $0.kind == .symlink } ?? false
            dialogs.showProperties(PropertiesRequest(items: urls, tab: isLink ? .alias : nil))
            return .performed
        }
        var target = context.location
        if let item = context.singleItem, case .location(let location)? = VirtualItems.target(of: item) { target = location }
        guard let location = target else { return .unavailable }
        switch location {
        case .folder(let url):
            dialogs.showProperties(PropertiesRequest(items: [url]))
        case .trash:
            dialogs.showSettings(tab: .files)
        case .network:
            // PANE-163: the network has no Properties window; System Settings ▸ Network opens.
            guard let links = environment.systemLinks else { return .unavailable }
            await links.open(.network)
        default:
            dialogs.showProperties(PropertiesRequest(items: [], location: location))
        }
        return .performed
    }

    /// OPS-094: the sheet computes the preview; the renames run as one undo step.
    private func batchRename(in context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let app = context.app
        let request = BulkRenameRequest(items: context.fileItems, lastRules: app.settings[AppSettings.Keys.uiBatchRenameLastRules])
        guard let result = await dialogs.bulkRename(request, anchor: context.dialogAnchor) else { return .cancelled }
        app.set(result.rules, for: AppSettings.Keys.uiBatchRenameLastRules)
        guard !result.renames.isEmpty else { return .performed }
        return .submitted(await app.operations.submit(.batchRename(result.renames), origin: context.origin()))
    }

    /// CMD-196 (D-68): printing more than `files.confirmOpeningMoreThan` documents asks first
    /// (the Print variant of the opening confirmation).
    private func printItems(in context: CommandContext) async -> CommandResult {
        guard let printer = environment.printer else { return .unavailable }
        let urls = context.fileItems.map(\.url)
        let threshold = context.app.settings[AppSettings.Keys.filesConfirmOpeningMoreThan]
        if urls.count > threshold, let dialogs = context.app.dialogs {
            guard await dialogs.confirmOpeningMany(count: urls.count, verb: .print, anchor: context.dialogAnchor) else { return .cancelled }
        }
        do throws(ExplorerError) {
            try await printer.printDocuments(urls)
        } catch {
            context.report(error)
        }
        return .performed
    }

    // MARK: Quick access (PANE-043)

    /// The folders and locations Pin to Quick Access acts on: the selected folders, else the
    /// clicked or current location. Files cannot be pinned; Home is not pinnable.
    private func pinTargets(in context: CommandContext) -> [PinTarget]? {
        if !context.items.isEmpty {
            let folders = context.folderItems.filter { $0.archivePath == nil }
            guard !folders.isEmpty else { return nil }
            return folders.map { .folder($0.url) }
        }
        guard let location = context.location else { return nil }
        switch location {
        case .folder(let url): return [.folder(url)]
        case .home, .search, .archive, .device, .storage: return nil
        default: return [.location(location)]
        }
    }

    private enum PinTarget {
        case folder(URL)
        case location(Location)
    }

    private func isPinned(_ target: PinTarget, in context: CommandContext) -> Bool {
        switch target {
        case .folder(let url): context.app.stores.quickAccess.isPinned(url)
        case .location(let location): context.app.stores.quickAccess.isPinned(location)
        }
    }

    private func pinState(in context: CommandContext) -> CommandState {
        guard let targets = pinTargets(in: context) else { return .disabled }
        let allPinned = targets.allSatisfy { isPinned($0, in: context) }
        return CommandState(checkState: allPinned ? .on : .off, title: allPinned ? .selection(.variant(.alternate)) : nil)
    }

    /// Pins the unpinned targets in selection order; with every target pinned, unpins them.
    /// Either is one Edit ▸ Undo step (PANE-043).
    private func togglePins(in context: CommandContext) async -> CommandResult {
        guard let targets = pinTargets(in: context) else { return .unavailable }
        let app = context.app
        let store = app.stores.quickAccess
        if targets.allSatisfy({ isPinned($0, in: context) }) {
            var removed: [QuickAccessStore.RemovedPin] = []
            for target in targets {
                switch target {
                case .folder(let url): if let pin = store.unpin(url) { removed.append(pin) }
                case .location(let location): if let pin = store.unpin(location) { removed.append(pin) }
                }
            }
            if !removed.isEmpty {
                let name = CommandTexts.actionName(of: .filePinToQuickAccess, variant: .alternate)
                app.undo.register(Self.restoringPins(removed, actionName: name, store: store), windowID: context.window?.id, tabID: context.tab?.id)
            }
        } else {
            var pinned: [UUID] = []
            var pinnedFolders: [URL] = []
            for target in targets where !isPinned(target, in: context) {
                let result: QuickAccessStore.PinResult
                switch target {
                case .folder(let url): result = await store.pin(url)
                case .location(let location): result = await store.pin(location)
                }
                if case .pinned(let pin) = result {
                    pinned.append(pin.id)
                    if case .folder(let url) = target { pinnedFolders.append(url) }
                }
            }
            if !pinned.isEmpty {
                let name = CommandTexts.actionName(of: .filePinToQuickAccess)
                app.undo.register(Self.removingPins(pinned, actionName: name, store: store), windowID: context.window?.id, tabID: context.tab?.id)
            }
            await finderSidebarAfterPinning(pinnedFolders, in: context)
        }
        return .performed
    }

    /// MAC-G032: new folder pins go into Finder's sidebar only while the experimental setting is
    /// on (its self-test passed when it was turned on); otherwise the first pin of a session shows
    /// the tip that pins do not appear in Open and Save dialogs, with [Show in Finder] and "Don't
    /// show again" (`ui.dismissedTips`).
    private func finderSidebarAfterPinning(_ folders: [URL], in context: CommandContext) async {
        let app = context.app
        guard !folders.isEmpty else { return }
        if app.settings[AppSettings.Keys.integrationsFinderAddPinsToFinderSidebar], let sidebar = environment.finderSidebar {
            for folder in folders {
                do throws(ExplorerError) {
                    try await sidebar.addPin(folder)
                } catch {
                    context.report(error)
                }
            }
            return
        }
        let dismissed = app.settings[AppSettings.Keys.uiDismissedTips]
        guard !didShowPinTip, !dismissed.contains(Self.firstPinTipID), let dialogs = app.dialogs else { return }
        didShowPinTip = true
        let request = AlertRequest(message: FinderSidebarWriter.firstPinTip, buttons: [
            .ok, AlertButton(id: "showInFinder", title: CommandCatalog.title(of: .fileShowInFinder)),
        ], suppressionTitle: CommandTexts.dontShowAgain)
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
        if answer.suppressesFutureAlerts { app.set(dismissed + [Self.firstPinTipID], for: AppSettings.Keys.uiDismissedTips) }
        guard answer.buttonID == "showInFinder", let finder = environment.finder else { return }
        do throws(ExplorerError) {
            try await finder.showInFinder(folders)
        } catch {
            context.report(error)
        }
    }

    /// The undo step of new pins: they are removed again (the redo puts them back).
    static func removingPins(_ ids: [UUID], actionName: String, store: QuickAccessStore) -> ModelUndoStep {
        ModelUndoStep(actionName: actionName) {
            let removed = ids.compactMap { store.unpin(id: $0) }
            guard !removed.isEmpty else { return nil }
            return restoringPins(removed, actionName: actionName, store: store)
        }
    }

    /// The undo step of removed pins: they return to their former positions (the redo removes
    /// them again).
    static func restoringPins(_ removed: [QuickAccessStore.RemovedPin], actionName: String, store: QuickAccessStore) -> ModelUndoStep {
        ModelUndoStep(actionName: actionName) {
            for pin in removed.sorted(by: { $0.index < $1.index }) { store.restore(pin) }
            return removingPins(removed.map(\.pin.id), actionName: actionName, store: store)
        }
    }
}

extension CommandContext {
    /// Whether none of the items is an entry of a browsed archive.
    var archiveFree: Bool { !itemsAreArchiveEntries }
}
