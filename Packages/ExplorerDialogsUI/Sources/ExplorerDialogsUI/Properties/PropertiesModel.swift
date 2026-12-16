import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The edits of a Properties window that are applied with Apply or OK (PANE-107, D-48). Nothing
/// is written before that; Cancel discards them.
public struct PropertiesChanges: Hashable {
    /// The new display name (single item, PANE-108) or volume label (PANE-144).
    public var name: String?
    /// Read-only (Locked).
    public var locked: Bool?
    /// Hidden.
    public var hidden: Bool?
    /// Hide extension (PANE-119).
    public var extensionHidden: Bool?
    /// Stationery pad (PANE-119).
    public var stationery: Bool?
    /// Include in Time Machine backups, inverted (PANE-115, DEV-156).
    public var excludedFromBackup: Bool?
    /// Allow Spotlight to index this folder (PANE-115, DEV-168).
    public var spotlightIndexing: Bool?
    /// Compress contents (PANE-116).
    public var compressed: Bool?
    /// Unblock: remove the quarantine (PANE-118).
    public var unblock = false
    /// The Finder comment (D-25); `""` removes it.
    public var comment: String?
    /// Tags added to every item (MAC-G026).
    public var addedTags: [FinderTag] = []
    /// Tag names removed from every item.
    public var removedTags: [String] = []
    /// Details tab edits (PANE-128), one change per field.
    public var details: [PropertyField: PropertyChange] = [:]
    /// Security tab edits (PANE-121).
    public var permissions: [PermissionChange] = []
    /// Customize ▸ Optimize this folder for (PANE-138).
    public var folderTemplate: FolderTemplateChange?
    /// Customize ▸ folder picture (PANE-139).
    public var folderPicture: FolderPictureChange?
    /// Customize ▸ custom icon (PANE-140, PANE-156).
    public var customIcon: CustomIconChange?
    /// Security ▸ "Ignore ownership on this volume" (DEV-023, DEV-171).
    public var ignoresOwnership: Bool?
    /// The typed Target of a symbolic link (PANE-154, DEV-177): the link is re-created on Apply.
    public var linkTarget: String?
    /// The typed URL of an Internet shortcut (PANE-158).
    public var shortcutAddress: String?

    /// No edits.
    public init() {}

    /// Whether nothing was edited.
    public var isEmpty: Bool { self == PropertiesChanges() }

    /// The attribute changes that go to ``AttributeJob`` (they ask for a scope on folders).
    public var attributeChanges: [PropertyChange] {
        var changes: [PropertyChange] = []
        if let locked { changes.append(.locked(locked)) }
        if let hidden { changes.append(.hidden(hidden)) }
        if let excludedFromBackup { changes.append(.excludedFromBackup(excludedFromBackup)) }
        return changes
    }
}

/// Optimize this folder for (PANE-138).
public struct FolderTemplateChange: Hashable, Sendable {
    /// The folder type.
    public var folderType: FolderType
    /// "Also apply this template to all subfolders".
    public var appliesToSubfolders: Bool

    /// A change.
    public init(folderType: FolderType, appliesToSubfolders: Bool) {
        self.folderType = folderType
        self.appliesToSubfolders = appliesToSubfolders
    }
}

/// The folder picture (PANE-139).
public enum FolderPictureChange: Hashable, Sendable {
    /// Shows this image on the folder.
    case set(URL)
    /// Restore Default.
    case remove
}

/// The custom icon (PANE-140).
public enum CustomIconChange: Hashable, Sendable {
    /// PNG or ICNS data.
    case set(Data)
    /// Restore Default.
    case remove
}

/// The outcome of Apply / OK.
public enum PropertiesApplyOutcome: Hashable, Sendable {
    /// Nothing to apply.
    case nothingToDo
    /// The changes were submitted (and, for Apply, finished).
    case applied
    /// A question was cancelled or a value is invalid; the window stays open.
    case cancelled
}

/// The state of one Properties window: the items, their loaded facts, the live folder sizes,
/// the pending edits and Apply/OK (PANE-107, PANE-108, PANE-135, PANE-142).
///
/// Changes are collected in ``changes`` and written by ``apply(closing:)`` as operation-center
/// jobs in a safe order: unlock first, then property writes, icons, compression and
/// permissions, then the rename, and locking last (a locked item can't be changed). Folders ask
/// "Confirm Attribute Changes" once (PANE-136).
@MainActor
public final class PropertiesModel {
    /// A change notification.
    public enum Change: Hashable, Sendable {
        /// The items were loaded again.
        case entries
        /// The live size changed.
        case sizes
        /// The pending edits changed.
        case changes
        /// The item was renamed, moved or deleted (title, "no longer exists").
        case identity
        /// Apply started or finished.
        case applying
    }

    /// The request that opened the window.
    public let request: PropertiesRequest
    /// The app model.
    public let app: AppModel
    /// The data source.
    public let dataSource: any PropertiesDataSource
    /// The environment.
    public let environment: DialogEnvironment
    /// The dialog host (sheets on the Properties window).
    public let host: any DialogPresentationHost
    /// The Properties window (sheet parent), set by the window controller.
    public weak var window: NSWindow?

    /// The item URLs (updated when an item is renamed or moved).
    public private(set) var urls: [URL]
    /// The loaded facts, one per URL.
    public private(set) var entries: [PropertiesEntry] = []
    /// The live size of folders and packages (summed over the selection), `nil` before it starts.
    public private(set) var liveSize: FolderSizeSnapshot?
    /// Whether the size walk is running.
    public private(set) var isCalculatingSize = false
    /// The single item was deleted: "The item no longer exists." (PANE-107).
    public private(set) var itemNoLongerExists = false
    /// Whether Apply/OK is running.
    public private(set) var isApplying = false
    /// The pending edits.
    public var changes = PropertiesChanges() {
        didSet {
            guard changes != oldValue else { return }
            notify(.changes)
        }
    }
    /// The last error shown by Apply (tests).
    public private(set) var lastApplyError: String?

    private var observers: [UUID: (Change) -> Void] = [:]
    private var sizeTask: Task<Void, Never>?
    private var identityTasks: [Task<Void, Never>] = []
    private var identitySubscriptions: [FolderIdentitySubscription] = []
    private var applyTask: Task<PropertiesApplyOutcome, Never>?
    private var isStopped = false

    /// A model for `urls` (the request's items).
    public init(request: PropertiesRequest, app: AppModel, dataSource: any PropertiesDataSource, environment: DialogEnvironment,
                host: any DialogPresentationHost) {
        self.request = request
        self.app = app
        self.dataSource = dataSource
        self.environment = environment
        self.host = host
        urls = request.items
    }

    isolated deinit {
        sizeTask?.cancel()
        identityTasks.forEach { $0.cancel() }
    }

    // MARK: Observation

    /// Observes changes; the handler runs synchronously on the main actor.
    @discardableResult
    public func addObserver(_ handler: @escaping (Change) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    /// Removes an observer.
    public func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func notify(_ change: Change) {
        for handler in observers.values { handler(change) }
    }

    // MARK: Derived state

    /// The kind of the window's object.
    public var kind: PropertiesKind {
        if urls.count > 1 { return .multiple }
        return entries.first?.kind ?? .file
    }

    /// The single entry (single-item windows).
    public var entry: PropertiesEntry? { urls.count == 1 ? entries.first : nil }

    /// The summary of the selection (multi-item windows and tri-state attributes).
    public var summary: PropertiesSummary { PropertiesSummary(entries: entries) }

    /// Whether there is anything to apply.
    public var hasPendingChanges: Bool { !changes.isEmpty }

    /// Why the typed values cannot be applied ("Enter a valid URL.", PANE-158), `nil` when they
    /// can; Apply and OK stay disabled meanwhile.
    public var inputProblem: String? {
        if let address = changes.shortcutAddress, InternetShortcutUpdateJob.validatedURL(address) == nil { return loc("properties.link.invalidURL") }
        if let target = changes.linkTarget, target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return loc("properties.alias.emptyTarget") }
        return nil
    }

    /// Records the typed Target of a symbolic link (`nil` when it equals the current one).
    public func setLinkTarget(_ typed: String) {
        let current = entry?.symbolicLinkDestination ?? entry?.item?.linkTarget?.path(percentEncoded: false) ?? ""
        changes.linkTarget = typed == current ? nil : typed
    }

    /// Records the typed URL of an Internet shortcut (`nil` when it equals the current one).
    public func setShortcutAddress(_ typed: String) {
        let current = entry?.internetShortcut?.url.absoluteString ?? ""
        changes.shortcutAddress = typed.trimmingCharacters(in: .whitespacesAndNewlines) == current ? nil : typed
    }

    /// The target URL of a typed link text: absolute paths as they are, `~` in the home folder,
    /// relative paths from the link's folder.
    func resolvedLinkTarget(_ typed: String, link: URL) -> URL {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "~" || text.hasPrefix("~/") { return URL(filePath: app.homeDirectory.path(percentEncoded: false) + text.dropFirst()) }
        if text.hasPrefix("/") { return URL(filePath: text) }
        return link.deletingLastPathComponent().appending(path: text).standardizedFileURL
    }

    /// Whether Apply and OK can write (the item exists and nothing is running).
    public var canApply: Bool { !itemNoLongerExists && !isApplying }

    /// The window title: "Report.pdf Properties" / „Eigenschaften von Report.pdf“, several items
    /// "A, B, … Properties" (PANE-107, A11Y-G015).
    public var title: String {
        let names = entries.isEmpty ? urls.map { FileNameCodec.displayName(of: $0) } : entries.map(\.displayName)
        if names.count == 1, let name = names.first {
            return loc("properties.title \(entry?.volume.map { VolumeNaming.displayName(for: $0) } ?? name)")
        }
        let shown = names.prefix(2).joined(separator: ", ")
        return loc("properties.title \(names.count > 2 ? shown + ", …" : shown)")
    }

    // MARK: Loading

    /// Loads (or reloads) the facts of every item.
    public func load() async {
        let complete = urls.count == 1
        var loaded: [PropertiesEntry] = []
        for url in urls {
            loaded.append(await PropertiesLoader.load(url, app: app, dataSource: dataSource, complete: complete))
        }
        guard !isStopped else { return }
        entries = loaded
        if urls.count == 1, entries.first?.exists == false {
            itemNoLongerExists = true
        }
        notify(.entries)
    }

    /// Starts the live size walk of folders and packages (PANE-135, PANE-142): the numbers count
    /// up while the window is open (at most 10 updates per second) and the walk stops when the
    /// window closes or the item changes.
    public func startLiveSizes() {
        sizeTask?.cancel()
        let measured = entries.filter { entry in
            guard entry.exists else { return false }
            switch entry.kind {
            case .folder, .package, .application: return true
            default: return false
            }
        }
        guard !measured.isEmpty else {
            liveSize = nil
            isCalculatingSize = false
            sizeTask = nil
            return
        }
        let measuredURLs = Set(measured.map(\.url))
        let loose = entries.filter { $0.exists && !measuredURLs.contains($0.url) }
        var base = FolderSizeSnapshot(logicalSize: loose.reduce(0) { $0 + ($1.item?.size ?? 0) },
                                      allocatedSize: loose.reduce(0) { $0 + ($1.item?.allocatedSize ?? $1.item?.size ?? 0) })
        if urls.count > 1 {
            // A selection counts its own files and folders too; packages count as one file.
            base.fileCount = loose.count + measured.filter { $0.kind != .folder }.count
            base.folderCount = measured.filter { $0.kind == .folder }.count
        }
        sizeBase = base
        sizeParts = measured.map { _ in nil }
        sizePartCountsContents = measured.map { $0.kind == .folder }
        isCalculatingSize = true
        notify(.sizes)
        let streams = measured.map { dataSource.folderSizes(of: $0.url) }
        sizeTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                for (index, stream) in streams.enumerated() {
                    group.addTask { [weak self] in
                        for await snapshot in stream {
                            guard !Task.isCancelled else { return }
                            await self?.recordSize(snapshot, at: index)
                        }
                    }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.isCalculatingSize = false
            self.notify(.sizes)
        }
    }

    private var sizeBase = FolderSizeSnapshot()
    private var sizeParts: [FolderSizeSnapshot?] = []
    private var sizePartCountsContents: [Bool] = []

    private func recordSize(_ snapshot: FolderSizeSnapshot, at index: Int) {
        guard sizeParts.indices.contains(index), !isStopped else { return }
        sizeParts[index] = snapshot
        var total = sizeBase
        var complete = true
        for (part, countsContents) in zip(sizeParts, sizePartCountsContents) {
            guard let part else {
                complete = false
                continue
            }
            if countsContents {
                total.fileCount += part.fileCount
                total.folderCount += part.folderCount
            }
            total.logicalSize += part.logicalSize
            total.allocatedSize += part.allocatedSize
            total.unreadableFolderCount += part.unreadableFolderCount
            total.skippedDatalessFolderCount += part.skippedDatalessFolderCount
            complete = complete && part.isComplete
        }
        total.isComplete = complete
        liveSize = total
        notify(.sizes)
    }

    /// Stops the size walk and the identity watches (the window closed).
    public func stop() {
        isStopped = true
        sizeTask?.cancel()
        sizeTask = nil
        isCalculatingSize = false
        identityTasks.forEach { $0.cancel() }
        identityTasks.removeAll()
        let subscriptions = identitySubscriptions
        identitySubscriptions.removeAll()
        let watcher = app.services.watcher
        Task { for subscription in subscriptions { await watcher.release(subscription) } }
    }

    /// Whether the size walk task is still running (tests: closing stops it).
    public var isSizeWalkActive: Bool { sizeTask != nil && isCalculatingSize }

    // MARK: Identity (PANE-107: renames, moves, deletion)

    /// Watches the single item: a rename or move updates the title, a deletion shows "The item no
    /// longer exists." and disables Apply and OK.
    public func startWatchingIdentity() async {
        guard urls.count == 1, let url = urls.first, !isStopped else { return }
        let subscription = await app.services.watcher.watchIdentity(of: url)
        guard !isStopped else {
            await app.services.watcher.release(subscription)
            return
        }
        identitySubscriptions.append(subscription)
        let task = Task { [weak self] in
            for await event in subscription.events {
                guard let self else { return }
                await self.handle(event)
            }
        }
        identityTasks.append(task)
    }

    /// Re-validates the item when the window becomes key (a missed event).
    public func revalidateIdentity() async {
        guard let subscription = identitySubscriptions.first, let event = await app.services.watcher.revalidate(subscription) else { return }
        await handle(event)
    }

    /// Applies an identity event.
    public func handle(_ event: FolderIdentityEvent) async {
        switch event {
        case .renamed(let newURL):
            urls = [newURL]
            itemNoLongerExists = false
            await load()
            notify(.identity)
        case .deleted, .volumeUnmounted:
            itemNoLongerExists = true
            sizeTask?.cancel()
            isCalculatingSize = false
            notify(.identity)
        }
    }

    // MARK: Editing helpers

    /// The name the field shows: the display name, without a hidden extension (OPS-092).
    public var editableName: String {
        guard let entry, let item = entry.item else { return entry?.displayName ?? "" }
        if let volume = entry.volume { return volume.name }
        let formatter = DisplayNameFormatter(showsExtensions: app.settings[AppSettings.Keys.viewShowFileNameExtensions])
        return formatter.displayName(for: item)
    }

    /// The extension that is hidden in the name field (appended on rename, OPS-092).
    public var hiddenExtension: String? {
        guard let entry, let item = entry.item, entry.volume == nil else { return nil }
        let formatter = DisplayNameFormatter(showsExtensions: app.settings[AppSettings.Keys.viewShowFileNameExtensions])
        guard formatter.hidesExtension(of: item) else { return nil }
        let ext = (item.displayName as NSString).pathExtension
        return ext.isEmpty ? nil : ext
    }

    /// Records the typed name (`nil` when it equals the current one).
    public func setName(_ typed: String) {
        changes.name = typed == editableName ? nil : typed
    }

    /// The effective tags after the pending edits (single item or the union of a selection).
    public var effectiveTags: [PropertiesTag] {
        var tags = summary.tags
        let removed = Set(changes.removedTags.map { TagRef(name: $0).normalizedName })
        tags.removeAll { removed.contains($0.id) }
        let total = max(1, entries.filter(\.exists).count)
        for tag in changes.addedTags {
            let key = TagRef(name: tag.name).normalizedName
            if let index = tags.firstIndex(where: { $0.id == key }) {
                tags[index].count = total
            } else {
                tags.append(PropertiesTag(tag: tag, count: total, total: total))
            }
        }
        return tags
    }

    /// Adds a tag to every item ("Add to All Items" on a mixed tag, typing a new tag).
    public func addTag(_ tag: FinderTag) {
        let key = TagRef(name: tag.name).normalizedName
        changes.removedTags.removeAll { TagRef(name: $0).normalizedName == key }
        let alreadyEverywhere = summary.tags.contains { $0.id == key && !$0.isMixed }
        if alreadyEverywhere {
            changes.addedTags.removeAll { TagRef(name: $0.name).normalizedName == key }
            return
        }
        if !changes.addedTags.contains(where: { TagRef(name: $0.name).normalizedName == key }) {
            changes.addedTags.append(tag)
        }
    }

    /// Removes a tag from every item.
    public func removeTag(named name: String) {
        let key = TagRef(name: name).normalizedName
        changes.addedTags.removeAll { TagRef(name: $0.name).normalizedName == key }
        let present = summary.tags.contains { $0.id == key }
        if present, !changes.removedTags.contains(where: { TagRef(name: $0).normalizedName == key }) {
            changes.removedTags.append(name)
        }
    }

    // MARK: Apply (D-48)

    /// Applies the pending edits. Questions (rename rules, extension change, conflicts, attribute
    /// scope, the app unblock warning) are asked first as sheets on the Properties window; the
    /// jobs are then submitted one after the other. With `closing` (OK) the jobs run on after the
    /// window closed and the method returns once they were submitted.
    @discardableResult
    public func apply(closing: Bool = false) async -> PropertiesApplyOutcome {
        guard canApply else { return .cancelled }
        guard hasPendingChanges else { return .nothingToDo }
        guard inputProblem == nil else { return .cancelled }
        isApplying = true
        notify(.applying)
        defer {
            isApplying = false
            notify(.applying)
        }
        guard let plan = await prepare() else { return .cancelled }
        let execution = Task { [weak self] () -> PropertiesApplyOutcome in
            guard let self else { return .cancelled }
            await self.execute(plan)
            return .applied
        }
        applyTask = execution
        if closing {
            changes = PropertiesChanges()
            return .applied
        }
        let outcome = await execution.value
        changes = PropertiesChanges()
        await load()
        startLiveSizes()
        environment.announce(loc("accessibility.properties.changesApplied"), .medium)
        return outcome
    }

    /// The running execution (tests await it).
    public var pendingExecution: Task<PropertiesApplyOutcome, Never>? { applyTask }

    /// One job of an apply.
    struct Step {
        var intent: FileOperationIntent
    }

    /// A prepared apply: the jobs and the store changes.
    struct Plan {
        var steps: [Step] = []
        var volumeRename: (VolumeRecord, String)?
        var ignoresOwnership: (VolumeRecord, Bool)?
        var folderTemplate: (URL, FolderTemplateChange)?
        var folderPicture: (URL, FolderPictureChange)?
        var renamedURL: URL?
    }

    private var origin: OperationOrigin { OperationOrigin(windowID: nil, tabID: nil, selectsResults: false) }

    /// Asks the questions and builds the jobs; `nil` = cancelled.
    func prepare() async -> Plan? {
        var plan = Plan()
        let targets = entries.filter(\.exists).map(\.url)
        guard !targets.isEmpty else { return nil }
        var rename: RenameDecision = .none
        if let name = changes.name, let entry {
            if let volume = entry.volume {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty, trimmed != volume.name { plan.volumeRename = (volume, trimmed) }
            } else {
                let renamer = PropertiesRenamer(model: self)
                rename = await renamer.decide(typed: name, for: entry)
                if case .cancelled = rename { return nil }
            }
        }
        var scope = AttributeJob.Scope.itemsOnly
        let attributeChanges = changes.attributeChanges
        if !attributeChanges.isEmpty, entries.contains(where: \.isFolderLike) {
            guard let chosen = await AttributeScopeSheet.ask(changes: attributeChanges, model: self) else { return nil }
            scope = chosen
        }
        if changes.unblock, entries.contains(where: { $0.kind == .application && $0.isQuarantined }) {
            let content = AlertContent(message: loc("properties.unblock.appWarning"), style: .warning, buttons: [
                DialogButtonSpec(id: "unblock", title: loc("properties.unblock.confirm"), role: .normal),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ])
            guard await runAlert(content).buttonID == "unblock" else { return nil }
        }

        // 1. Unlock (and the other attribute changes) first: a locked item can't be written.
        var lateAttributes: [PropertyChange] = []
        if changes.locked == false {
            plan.steps.append(Step(intent: .setAttributes(targets: targets, changes: attributeChanges, scope: scope)))
        } else {
            lateAttributes = attributeChanges
        }
        // 2. Property writes (one job, one undo step).
        let writes = propertyWrites()
        if !writes.isEmpty {
            plan.steps.append(Step(intent: .writeProperties(targets: targets, changes: writes)))
        }
        // 3. Compression, custom icon, permissions.
        if let compressed = changes.compressed {
            plan.steps.append(Step(intent: .job(FileCompressionJob(targets: targets, compress: compressed))))
        }
        if let icon = changes.customIcon, let target = targets.first {
            switch icon {
            case .set(let data): plan.steps.append(Step(intent: .job(CustomIconJob(target: target, image: data))))
            case .remove: plan.steps.append(Step(intent: .job(CustomIconJob(target: target, image: nil))))
            }
        }
        if !changes.permissions.isEmpty {
            plan.steps.append(Step(intent: .setPermissions(targets: targets, operation: .change(changes.permissions, recursive: false))))
        }
        // The link's target and the shortcut's address (re-created atomically, undoable).
        if let typed = changes.linkTarget, let link = targets.first, entry?.kind == .symbolicLink {
            plan.steps.append(Step(intent: .retargetSymbolicLink(link: link, newTarget: resolvedLinkTarget(typed, link: link))))
        }
        if let typed = changes.shortcutAddress, let file = targets.first, let url = InternetShortcutUpdateJob.validatedURL(typed) {
            plan.steps.append(Step(intent: .updateInternetShortcut(file: file, url: url)))
        }
        // 4. The rename.
        var lateTargets = targets
        switch rename {
        case .rename(let newName):
            if let url = targets.first {
                plan.steps.append(Step(intent: .rename(item: url, newName: newName)))
                let newURL = FileNameCodec.appending(displayName: newName, to: url.deletingLastPathComponent(), isDirectory: entry?.isFolderLike ?? false)
                plan.renamedURL = newURL
                lateTargets = [newURL]
            }
        case .merge(let existing):
            if let url = targets.first {
                plan.steps.append(Step(intent: .transfer(mode: .move, items: [
                    TransferItem(source: url, destinationFolder: url.deletingLastPathComponent(), destinationName: existing.lastPathComponent),
                ])))
                plan.renamedURL = existing
                lateTargets = [existing]
            }
        case .none, .cancelled:
            break
        }
        // 5. Locking last.
        if !lateAttributes.isEmpty {
            plan.steps.append(Step(intent: .setAttributes(targets: lateTargets, changes: lateAttributes, scope: scope)))
        }
        if let ignores = changes.ignoresOwnership, let volume = entry?.volume { plan.ignoresOwnership = (volume, ignores) }
        if let template = changes.folderTemplate, let folder = targets.first { plan.folderTemplate = (folder, template) }
        if let picture = changes.folderPicture, let folder = targets.first { plan.folderPicture = (folder, picture) }
        return plan
    }

    /// The PropertyWriter changes (tags, comment, flags, unblock, Details edits).
    func propertyWrites() -> [PropertyChange] {
        var writes: [PropertyChange] = []
        if urls.count == 1, !(changes.addedTags.isEmpty && changes.removedTags.isEmpty) {
            writes.append(.tags(effectiveTags.map(\.tag)))
        } else {
            if !changes.addedTags.isEmpty { writes.append(.addTags(changes.addedTags)) }
            if !changes.removedTags.isEmpty { writes.append(.removeTags(changes.removedTags)) }
        }
        if let comment = changes.comment { writes.append(.finderComment(comment.isEmpty ? nil : comment)) }
        if let extensionHidden = changes.extensionHidden { writes.append(.extensionHidden(extensionHidden)) }
        if let stationery = changes.stationery { writes.append(.stationery(stationery)) }
        if let indexing = changes.spotlightIndexing { writes.append(.spotlightIndexing(indexing)) }
        if changes.unblock { writes.append(.quarantine(nil)) }
        writes.append(contentsOf: changes.details.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { changes.details[$0] })
        return writes
    }

    /// Submits the jobs one after the other (each waits for the previous) and writes the store
    /// changes.
    func execute(_ plan: Plan) async {
        let center = app.operations
        for (index, step) in plan.steps.enumerated() {
            guard let id = await center.submit(step.intent, origin: origin, checksDestination: false) else { return }
            guard index < plan.steps.count - 1 else { break }
            let state = await center.completion(of: id)
            if state == nil || state?.failure != nil || state?.outcome?.wasCancelled == true { return }
        }
        if let (volume, name) = plan.volumeRename {
            do {
                _ = try await dataSource.renameVolume(volume, to: name)
            } catch {
                await reportApplyError(error)
            }
        }
        if let (volume, ignores) = plan.ignoresOwnership {
            do {
                try await dataSource.setIgnoresOwnership(ignores, on: volume)
            } catch {
                await reportApplyError(error)
            }
        }
        if let (folder, template) = plan.folderTemplate { await CustomizeStore.apply(template, to: plan.renamedURL ?? folder, app: app) }
        if let (folder, picture) = plan.folderPicture { await CustomizeStore.apply(picture, to: plan.renamedURL ?? folder, app: app) }
        if let renamed = plan.renamedURL { urls = [renamed] }
    }

    /// Shows a failed store change of Apply (a volume rename, the ownership setting); a cancelled
    /// administrator prompt shows nothing.
    private func reportApplyError(_ error: any Error) async {
        let explorerError = error as? ExplorerError
        if explorerError?.kind == .cancelled { return }
        let message = explorerError?.message ?? error.localizedDescription
        lastApplyError = message
        _ = await runAlert(AlertContent(message: message, style: .warning, buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)],
                                        playsAlertSound: true))
    }

    /// Runs an alert as a sheet on the Properties window (app-modal without a window).
    func runAlert(_ content: AlertContent, accessory: NSView? = nil) async -> AlertResult {
        let placement: DialogPlacement = window.map { .sheet(parent: $0) } ?? .applicationModal
        return await AlertRunner.run(content, accessoryView: accessory, environment: environment, host: host, placement: placement) { [weak self] alert in
            self?.currentAlert = alert
        }
    }

    /// The most recent alert (tests answer it).
    public private(set) var currentAlert: AlertDialog?
}

// MARK: - Rename (PANE-108)

/// What the rename part of Apply does.
enum RenameDecision: Hashable {
    /// The name did not change.
    case none
    /// Rename to this display name.
    case rename(String)
    /// Merge the folder into this existing folder (OPS-089).
    case merge(into: URL)
    /// A question was cancelled or the name is invalid (the alert was shown).
    case cancelled
}

/// The inline-rename rules for the Properties name field (OPS-086 … OPS-093): the same
/// ``NameValidator`` rules, the same questions with the same String Catalog keys as the item
/// list, and the name conflicts with the keep-both suggestion or a folder merge.
@MainActor
struct PropertiesRenamer {
    let model: PropertiesModel

    func decide(typed: String, for entry: PropertiesEntry) async -> RenameDecision {
        guard let item = entry.item else { return .cancelled }
        let app = model.app
        let isFolder = item.isFolderLike
        var proposed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hidden = model.hiddenExtension, !proposed.isEmpty {
            let avoidsDouble = app.settings[AppSettings.Keys.filesAvoidDoubleExtension] && proposed.lowercased().hasSuffix("." + hidden.lowercased())
            if !avoidsDouble { proposed += "." + hidden }
        }
        let parent = entry.url.deletingLastPathComponent()
        let rules = app.nameRules(for: parent)
        let validation = NameValidator.validate(proposed, rules: rules, isFolder: isFolder, originalName: item.displayName)
        if let error = validation.errors.first ?? (validation.name == nil ? .empty : nil) {
            await showError(error.localizedDescription)
            return .cancelled
        }
        guard var name = validation.name, !validation.isUnchanged else { return .none }
        for warning in validation.warnings {
            switch warning {
            case .beginsWithDot:
                let request = LeadingDotRequest(name: name, message: warning.localizedDescription, informativeText: warning.localizedDetail,
                                                useTitle: loc("ops.rename.dot.use"))
                guard await model.runAlert(ConfirmationContent.leadingDot(request)).buttonID == "use" else { return .cancelled }
            case .extensionChange(let old, let new):
                guard app.settings[AppSettings.Keys.filesWarnOnExtensionChange] else { continue }
                let request = ExtensionChangeRequest(
                    item: entry.url, oldExtension: old, newExtension: new, message: warning.localizedDescription,
                    useTitle: new.map { loc("ops.rename.extension.use \($0)") } ?? loc("ops.rename.extension.remove"),
                    keepTitle: old.map { loc("ops.rename.extension.keep \($0)") } ?? loc("ops.rename.extension.keepNone")
                )
                switch ExtensionChangeChoice(rawValue: await model.runAlert(ConfirmationContent.extensionChange(request)).buttonID) ?? .cancel {
                case .useNew:
                    break
                case .keepOld:
                    let base = NameGenerator.split(name, isFolder: false).base
                    name = old.map { base + "." + $0 } ?? base
                case .cancel:
                    return .cancelled
                }
            default:
                continue
            }
        }
        // Keep “.txt” can bring the name back to the current one.
        if NameValidator.isSameName(name, item.displayName) { return .none }
        return await resolveConflict(name: name, entry: entry, item: item, rules: rules)
    }

    private func resolveConflict(name: String, entry: PropertiesEntry, item: FileItem, rules: NameValidator.NameRules) async -> RenameDecision {
        let app = model.app
        let parent = entry.url.deletingLastPathComponent()
        let candidate = FileNameCodec.appending(displayName: name, to: parent, isDirectory: item.isFolderLike)
        // A case-only rename (OPS-090) finds the item itself.
        if NameValidator.namesCollide(name, item.displayName, isCaseSensitive: rules.isCaseSensitive) { return .rename(name) }
        guard let existing = try? await app.services.fileSystem.item(at: candidate) else { return .rename(name) }
        let bothFolders = item.isFolderLike && existing.isFolderLike && item.kind != .package && existing.kind != .package
        if bothFolders {
            let request = RenameConflictRequest(item: entry.url, existing: existing.url, proposedName: name, kind: .folder,
                                                message: loc("ops.rename.conflict.folder \(name)"), informativeText: nil, confirmTitle: loc("ops.rename.conflict.merge"))
            let answer = await model.runAlert(ConfirmationContent.renameConflict(request)).buttonID
            return answer == RenameConflictChoice.merge.rawValue ? .merge(into: existing.url) : .cancelled
        }
        if item.isFolderLike != existing.isFolderLike {
            let message = item.isFolderLike ? loc("ops.rename.conflict.fileExists") : loc("ops.rename.conflict.folderExists")
            let request = RenameConflictRequest(item: entry.url, existing: existing.url, proposedName: name, kind: .typeMismatch, message: message,
                                                informativeText: nil, confirmTitle: nil)
            _ = await model.runAlert(ConfirmationContent.renameConflict(request))
            return .cancelled
        }
        let siblings = await app.services.addressProbe.children(of: parent)
        let taken = Set(siblings.map { FileNameCodec.display($0.name).lowercased() })
        let generator = NameGenerator(style: app.settings[AppSettings.Keys.filesCopyNaming])
        let suggestion = generator.uniqueName(for: name, isFolder: false, strategy: .numbered) { taken.contains($0.lowercased()) }
        let request = RenameConflictRequest(
            item: entry.url, existing: existing.url, proposedName: name, kind: .file(suggestedName: suggestion),
            message: loc("ops.rename.conflict.file"), informativeText: loc("ops.rename.conflict.question \(item.displayName) \(suggestion)"),
            confirmTitle: loc("ops.rename.conflict.renameTo \(suggestion)"),
            itemSize: item.size, itemDateModified: item.dateModified, existingSize: existing.size, existingDateModified: existing.dateModified
        )
        let answer = await model.runAlert(ConfirmationContent.renameConflict(request)).buttonID
        return answer == RenameConflictChoice.renameToSuggestion.rawValue ? .rename(suggestion) : .cancelled
    }

    private func showError(_ message: String) async {
        let content = AlertContent(message: message, style: .warning, buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)],
                                   playsAlertSound: true)
        _ = await model.runAlert(content)
    }
}
