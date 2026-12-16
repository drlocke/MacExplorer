import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The item commands beyond the round-1 file commands (OPS-104, OPS-G012, DEV-150, DEV-152 …
/// DEV-160, DEV-178, PANE-122 … PANE-140, CMD-502, D-56): New ▸ Hard Link…, Edit with <app>, Fix
/// Alias…, Resume Copy, Resume in Finder, Restore Previous Versions…, Browse Time Machine
/// Backups…, Remove Properties…, Customize This Folder…, Take Ownership… and Show Clipboard.
///
/// Dialog tabs of the Properties window take Previous Versions, Remove Properties and Customize;
/// hard links, alias repairs and resumed copies run as jobs of the file operation engine.
final class ItemExtrasCommands: CommandHandler {
    let environment: CommandEnvironment
    /// The editors of Edit with, resolved off the main actor and cached.
    let editors: EditorCache
    /// The previous-versions probes of Restore Previous Versions….
    let versions: VersionProbeCache

    init(environment: CommandEnvironment) {
        self.environment = environment
        editors = EditorCache(environment: environment)
        versions = VersionProbeCache(environment: environment)
    }

    let commandIDs: [CommandID] = [
        .fileNewHardLink, .fileEdit, .fileFixAlias, .fileResumeCopy, .fileResumeInFinder, .fileRestorePreviousVersions, .fileBrowseTimeMachine,
        .fileRemoveProperties, .fileCustomizeFolder, .fileTakeOwnership, .editShowClipboard,
    ]

    /// The engine's services for jobs the model has no intent for.
    private func operationServices(in context: CommandContext) -> OperationServices? {
        environment.operationServices ?? (context.app.services.jobs as? LiveJobFactory)?.services
    }

    /// The one real item a command acts on.
    private func singleRealItem(in context: CommandContext) -> FileItem? {
        guard let item = context.singleItem, item.kind != .virtual, !VirtualItems.isVirtual(item), item.archivePath == nil else { return nil }
        return item
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .fileNewHardLink:
            guard let folder = context.newItemFolder, app.dialogs != nil else { return .disabled }
            return .enabledIf(app.volumes.volume(containing: folder)?.supportsHardLinks ?? true)
        case .fileEdit:
            return editState(in: context)
        case .fileFixAlias:
            guard let item = singleRealItem(in: context), item.kind == .alias || item.kind == .symlink else {
                return context.surface == .contextMenu ? .hidden : .disabled
            }
            return .enabledIf(app.dialogs != nil && context.capabilities.canRenameItems)
        case .fileResumeCopy:
            guard let item = singleRealItem(in: context), item.isFolderLike, item.kind != .package else { return .disabled }
            return .enabledIf(operationServices(in: context) != nil)
        case .fileResumeInFinder:
            guard singleRealItem(in: context) != nil else { return .disabled }
            return .enabledIf(environment.finder != nil)
        case .fileRestorePreviousVersions:
            guard let item = singleRealItem(in: context), item.kind != .volume, !context.isInTrash else { return .disabled }
            if let volume = app.volumes.volume(containing: item.url), !volume.isLocal { return .disabled }
            // PANE-131: enabled while the probe runs or when it found versions.
            return .enabledIf(app.dialogs != nil && versions.lookup(item.url) != false)
        case .fileBrowseTimeMachine:
            return .enabledIf(environment.systemLinks != nil && timeMachineFolder(in: context) != nil)
        case .fileRemoveProperties:
            let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
            return .enabledIf(!files.isEmpty && files.count == context.items.count && app.dialogs != nil && !context.isInTrash)
        case .fileCustomizeFolder:
            return .enabledIf(customizableFolder(in: context) != nil && app.dialogs != nil)
        case .fileTakeOwnership:
            let items = context.fileItems.filter { $0.archivePath == nil }
            return .enabledIf(!items.isEmpty && items.count == context.items.count && app.dialogs != nil && !context.isInTrash)
        case .editShowClipboard:
            return .enabledIf(app.dialogs?.canShowClipboard == true)
        default:
            return .disabled
        }
    }

    /// Edit with <app> (DEV-150): the configured editor of the type or its default app; hidden
    /// when the configured app is not installed. The title follows once the editor is resolved.
    private func editState(in context: CommandContext) -> CommandState {
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
        guard let first = files.first, files.count == context.items.count, let type = ImageCommands.contentType(of: first) else {
            return context.surface == .contextMenu ? .hidden : .disabled
        }
        switch editors.editor(for: type, settings: context.app.settings) {
        case .resolved(let editor?):
            return CommandState(title: .selection(.name(editor.name)))
        case .resolved(nil):
            return .hidden
        case .pending:
            return .enabled
        }
    }

    /// The folder Browse Time Machine Backups opens: the selected folder, a file's folder, else
    /// the current folder.
    private func timeMachineFolder(in context: CommandContext) -> URL? {
        if let item = singleRealItem(in: context) { return item.isFolderLike ? item.url : item.url.parentFolder }
        return context.items.isEmpty ? context.locationFolder : nil
    }

    /// Browse Time Machine Backups… explains first that Time Machine shows the folder open in
    /// Finder (DEV-154): Continue opens it, Cancel stops; "Don't show again" (`ui.dismissedTips`)
    /// skips the explanation from then on. `false` when the user cancelled.
    private func explainTimeMachine(in context: CommandContext) async -> Bool {
        let app = context.app
        let dismissed = app.settings[AppSettings.Keys.uiDismissedTips]
        guard !dismissed.contains(Self.timeMachineTipID), let dialogs = app.dialogs else { return true }
        let request = AlertRequest(message: FileVersionService.browseTimeMachineExplanation, buttons: [
            AlertButton(id: "continue", title: CommandTexts.continueButton, role: .default), .cancel,
        ], suppressionTitle: CommandTexts.dontShowAgain)
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
        guard answer.buttonID == "continue" else { return false }
        if answer.suppressesFutureAlerts { app.set(dismissed + [Self.timeMachineTipID], for: AppSettings.Keys.uiDismissedTips) }
        return true
    }

    /// The `ui.dismissedTips` identifier of the Browse Time Machine Backups explanation.
    static let timeMachineTipID = "versions.browseTimeMachine"

    /// The folder Customize This Folder… applies to.
    private func customizableFolder(in context: CommandContext) -> URL? {
        if let item = singleRealItem(in: context) { return item.isFolderLike && item.kind != .package ? item.url : nil }
        guard context.items.isEmpty, case .folder(let url)? = context.location else { return nil }
        return url
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .fileNewHardLink:
            return await newHardLink(in: context)
        case .fileEdit:
            return await edit(in: context)
        case .fileFixAlias:
            return await fixAlias(in: context)
        case .fileResumeCopy:
            return await resumeCopy(in: context)
        case .fileResumeInFinder:
            guard let item = singleRealItem(in: context), let finder = environment.finder else { return .unavailable }
            do throws(ExplorerError) {
                try await finder.showInFinder([item.url])
            } catch {
                context.report(error)
            }
        case .fileRestorePreviousVersions:
            guard let item = singleRealItem(in: context) else { return .unavailable }
            app.dialogs?.showProperties(PropertiesRequest(items: [item.url], tab: .previousVersions))
        case .fileBrowseTimeMachine:
            guard let folder = timeMachineFolder(in: context), let links = environment.systemLinks else { return .unavailable }
            guard await explainTimeMachine(in: context) else { return .cancelled }
            do throws(ExplorerError) {
                try await links.open([folder], with: .timeMachine)
            } catch {
                context.report(error)
            }
        case .fileRemoveProperties:
            app.dialogs?.showProperties(PropertiesRequest(items: context.fileItems.map(\.url), tab: .details))
        case .fileCustomizeFolder:
            guard let folder = customizableFolder(in: context) else { return .unavailable }
            app.dialogs?.showProperties(PropertiesRequest(items: [folder], tab: .customize))
        case .fileTakeOwnership:
            return await takeOwnership(in: context)
        case .editShowClipboard:
            guard let dialogs = app.dialogs, dialogs.canShowClipboard else { return .unavailable }
            dialogs.showClipboard()
        default:
            return .unhandled
        }
        return .performed
    }

    /// New ▸ Hard Link… (D-56, OPS-104): the user chooses the file; the link ("<name> - Link")
    /// is created in the folder, selected and renamed like other new items; undo removes it.
    private func newHardLink(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let folder = context.newItemFolder, let dialogs = app.dialogs else { return .unavailable }
        let request = FolderPickerRequest(purpose: .chooseFolder, initialFolder: folder, allowsFiles: true)
        guard let target = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
        return .submitted(await app.operations.submit(.createHardLink(target: target, in: folder, name: nil), origin: context.origin(renaming: true)))
    }

    /// Edit with <app> (DEV-150, D-68): more than `files.confirmOpeningMoreThan` files ask first.
    private func edit(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
        guard let first = files.first, let type = ImageCommands.contentType(of: first) else { return .unavailable }
        guard let editor = await editors.resolve(for: type, settings: app.settings) else { return .unavailable }
        if files.count > app.settings[AppSettings.Keys.filesConfirmOpeningMoreThan], let dialogs = app.dialogs {
            guard await dialogs.confirmOpeningMany(count: files.count, verb: .edit, anchor: context.dialogAnchor) else { return .cancelled }
        }
        await app.openIntents.open(files.map(\.url), withApplication: editor.url, window: context.window)
        return .performed
    }

    /// Fix Alias… / Select New Original… (DEV-177, DEV-178): the alias (or symbolic link) points
    /// to the chosen item afterwards and keeps its name, tags, comment and creation date; Edit ▸
    /// Undo points it back (ReplaceAliasJob, SymbolicLinkRetargetJob).
    private func fixAlias(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let item = singleRealItem(in: context), item.kind == .alias || item.kind == .symlink, let dialogs = app.dialogs else { return .unavailable }
        let request = FolderPickerRequest(purpose: .fixAlias, itemCount: 1, initialFolder: item.url.parentFolder, allowsFiles: true,
                                          itemName: item.displayName)
        guard let target = await dialogs.chooseFolder(request, anchor: context.dialogAnchor) else { return .cancelled }
        let intent: FileOperationIntent = item.kind == .symlink
            ? .retargetSymbolicLink(link: item.url, newTarget: target)
            : .replaceAliasTarget(alias: item.url, newTarget: target)
        return .submitted(await app.operations.submit(intent, origin: context.origin(), checksDestination: false))
    }

    /// Resume Copy (OPS-G012): the interrupted copy recorded on a partial-copy folder continues.
    /// When the job ends, the folder's "Partial copy" badge is read again at once (see
    /// ``partialCopyEnded(_:in:)``).
    private func resumeCopy(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let item = singleRealItem(in: context), let services = operationServices(in: context) else { return .unavailable }
        let folder = item.url
        let job: TransferJob? = await Task.detached {
            guard let id = OperationRecovery.partialCopyOperationID(of: folder) else { return nil }
            return OperationRecovery(services: services).resumeJob(for: id)
        }.value
        guard let job else {
            context.report(CommandTexts.notPartialCopy(item.displayName), error: true)
            return .performed
        }
        let id = await app.operations.submit(.job(job), origin: context.origin(selects: false), checksDestination: false)
        if let id {
            let folderID = item.id
            Task { [weak app] in
                guard let app, await app.operations.completion(of: id) != nil else { return }
                Self.partialCopyEnded(folderID, in: app)
            }
        }
        return .submitted(id)
    }

    /// A resumed copy ended (completed, cancelled or failed): the Model's cached partial-copy
    /// answers (kept a few seconds, `ItemFactsProvider`) are dropped and every tab that shows
    /// the folder redraws it, so its "Partial copy" badge goes (or stays) without waiting for
    /// a scroll or a later change of the folder (OPS-G012).
    static func partialCopyEnded(_ folder: ItemID, in app: AppModel) {
        app.itemFacts.invalidatePartialCopies()
        for tab in app.allTabs where tab.contents.item(withID: folder) != nil {
            tab.browserView?.invalidateAppearance(of: [folder])
        }
    }

    /// Take Ownership… (DEV-160): the current user becomes the owner of the items and everything
    /// inside, after the administrator authentication.
    private func takeOwnership(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let items = context.fileItems.filter { $0.archivePath == nil }
        guard !items.isEmpty, let dialogs = app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.takeOwnershipQuestion(items.count == 1 ? items[0].displayName : nil, count: items.count),
                                   informativeText: CommandTexts.takeOwnershipDetail,
                                   buttons: [AlertButton(id: "take", title: CommandTexts.takeOwnershipButton, role: .default), .cancel], style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "take" else { return .cancelled }
        let intent = FileOperationIntent.setPermissions(targets: items.map(\.url), operation: .takeOwnership(uid: getuid(), recursive: true))
        return .submitted(await app.operations.submit(intent, origin: context.origin(selects: false)))
    }
}

/// The previous-versions probes (PANE-131): run off the main actor when the menu validates an
/// item, cached for ``lifetime`` so a menu that opens again does not probe again.
final class VersionProbeCache {
    /// How long a probe result is used.
    static let lifetime: TimeInterval = 60

    let environment: CommandEnvironment
    private var results: [String: (hasVersions: Bool, date: Date)] = [:]
    private var running: [String: Task<Void, Never>] = [:]

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The probe result: `true`/`false` once known, `nil` while it runs or without a probe.
    func lookup(_ url: URL) -> Bool? {
        guard let probe = environment.versionProbe else { return nil }
        let key = url.commandPath
        if let result = results[key], Date().timeIntervalSince(result.date) < Self.lifetime { return result.hasVersions }
        if running[key] == nil {
            running[key] = Task { [weak self] in
                let found = await probe.hasPreviousVersions(url)
                self?.results[key] = (found, Date())
                self?.running[key] = nil
            }
        }
        return nil
    }

    /// Waits for the running probes (tests).
    func waitForProbes() async {
        for task in running.values { await task.value }
    }
}

/// The Edit with editors (DEV-150): `integrations.editors` or the type's default app, resolved
/// off the main actor (Launch Services) and cached per type and configuration, so validation
/// never blocks.
final class EditorCache {
    /// An editor app.
    struct Editor: Hashable, Sendable {
        var url: URL
        var name: String
    }

    /// A lookup result.
    enum Lookup: Hashable {
        /// Resolved: the editor, or `nil` when the configured app is missing.
        case resolved(Editor?)
        /// Being resolved.
        case pending
    }

    let environment: CommandEnvironment
    private var entries: [String: Editor?] = [:]
    private var tasks: [String: Task<Editor?, Never>] = [:]

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    private func key(for type: UTType, settings: AppSettings) -> String {
        type.identifier + "|" + settings[AppSettings.Keys.integrationsEditors].sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ",")
    }

    /// The cached editor, starting the lookup when it is unknown.
    func editor(for type: UTType, settings: AppSettings) -> Lookup {
        let key = key(for: type, settings: settings)
        if let entry = entries[key] { return .resolved(entry) }
        _ = task(for: key, type: type, settings: settings)
        return .pending
    }

    /// Resolves the editor (awaiting a running lookup).
    func resolve(for type: UTType, settings: AppSettings) async -> Editor? {
        let key = key(for: type, settings: settings)
        if let entry = entries[key] { return entry }
        return await task(for: key, type: type, settings: settings).value
    }

    private func task(for key: String, type: UTType, settings: AppSettings) -> Task<Editor?, Never> {
        if let running = tasks[key] { return running }
        let resolver = environment.editorResolver
        let task = Task { [weak self] () -> Editor? in
            let editor = await resolver.editor(for: type, settings: settings).map { Editor(url: $0.url, name: $0.name) }
            self?.entries[key] = .some(editor)
            self?.tasks[key] = nil
            return editor
        }
        tasks[key] = task
        return task
    }
}
