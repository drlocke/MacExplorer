import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerSystem
import Foundation
import Observation

/// The upload state of a finished copy into a cloud folder (OPS-G024, OPS-G025).
public nonisolated enum CloudUploadStatus: Hashable, Sendable {
    /// "Copied – waiting to upload to iCloud Drive".
    case waitingToUpload(provider: String)
    /// "Copied – sync is paused for iCloud Drive".
    case syncPaused(provider: String)
    /// Some items failed to upload.
    case uploadFailed(count: Int, provider: String)

    /// The row text in a neutral style.
    public var text: String {
        switch self {
        case .waitingToUpload(let provider): loc("operation.cloud.waitingToUpload \(provider)")
        case .syncPaused(let provider): loc("operation.cloud.syncPaused \(provider)")
        case .uploadFailed(let count, _): CloudUploadMonitor.failureSummary(count: count)
        }
    }
}

/// A provider-side rename of a just-copied item (OPS-G028).
public nonisolated struct ProviderRename: Hashable, Sendable {
    /// The provider ("iCloud Drive").
    public var provider: String
    /// The name the item was copied with.
    public var originalName: String
    /// The name the provider gave it.
    public var newName: String

    /// The summary line: "iCloud Drive renamed “Report.pdf” to “Report 2.pdf” because an item
    /// with that name already exists."
    public var text: String { loc("operation.cloud.renamed \(provider) \(originalName) \(newName)") }
}

/// One row of the File Operations window, the status bar activity item and the Dock tile.
public nonisolated struct OperationJobState: Hashable, Sendable, Identifiable {
    /// The job identifier.
    public var id: UUID
    /// The latest progress snapshot.
    public var progress: OperationProgress
    /// The status detail of a running job ("Discovering items…").
    public var detail: OperationStatusDetail?
    /// The outcome of a finished job.
    public var outcome: OperationOutcome?
    /// The failure that stopped the job.
    public var failure: OperationFailure?
    /// Where the job was started.
    public var origin: OperationOrigin
    /// Whether a sheet of the job waits for the user.
    public var isWaitingForUser: Bool
    /// The cloud upload state after the job (OPS-G024).
    public var cloudStatus: CloudUploadStatus?
    /// The items that could not be uploaded after the job, with the provider's messages (the
    /// row's Show list, OPS-G025).
    public var uploadFailures: [CloudUploadFailure] = []
    /// Provider renames during the tracking window (OPS-G028).
    public var providerRenames: [ProviderRename]
    /// When the job was submitted (scheduler time).
    public var submittedAt: TimeInterval
    /// The folder the job writes into, when known (announcements use its display name).
    public var destinationFolder: URL?
    /// The number of items the user acted on.
    public var itemCount: Int = 0
    /// When it ended.
    public var finishedAt: TimeInterval?

    /// A job state (the operation center builds them from the engine's updates; tests and
    /// previews of the File Operations window build their own).
    public init(id: UUID, progress: OperationProgress, detail: OperationStatusDetail? = nil, outcome: OperationOutcome? = nil,
                failure: OperationFailure? = nil, origin: OperationOrigin, isWaitingForUser: Bool, cloudStatus: CloudUploadStatus? = nil,
                providerRenames: [ProviderRename], submittedAt: TimeInterval, destinationFolder: URL? = nil, itemCount: Int = 0,
                finishedAt: TimeInterval? = nil) {
        self.id = id
        self.progress = progress
        self.detail = detail
        self.outcome = outcome
        self.failure = failure
        self.origin = origin
        self.isWaitingForUser = isWaitingForUser
        self.cloudStatus = cloudStatus
        self.providerRenames = providerRenames
        self.submittedAt = submittedAt
        self.destinationFolder = destinationFolder
        self.itemCount = itemCount
        self.finishedAt = finishedAt
    }

    /// Whether the job ended.
    public var isFinished: Bool { outcome != nil || failure != nil }

    /// Whether the row is drawn in the attention colour (orange): the job failed, or items it
    /// copied into a cloud folder could not be uploaded (OPS-G025).
    public var needsAttention: Bool {
        if failure != nil { return true }
        if case .uploadFailed? = cloudStatus { return true }
        return false
    }

    /// The row's status line: the cloud state after the job, else the progress text.
    public var statusText: String {
        if let cloudStatus { return cloudStatus.text }
        if let detail { return detail.text }
        return progress.statusText()
    }

    /// The summary lines (notes, provider renames, the administrator notice).
    public var summaryLines: [String] {
        var lines = outcome?.notes.map(\.text) ?? []
        lines += providerRenames.map(\.text)
        if outcome != nil, outcome?.undo == nil, outcome?.notes.contains(.administratorRightsUsed) == true {
            lines.append(UndoRecord.administratorRightsNotice)
        }
        return lines
    }
}

/// The app's file operations (OPS-041 … OPS-051): submits jobs built from user intents to the
/// `FileOperationEngine`, keeps the observable job list for the progress UI and the Dock tile,
/// bridges the engine's questions to ``DialogPresenting``, registers undo records with the
/// ``UndoCoordinator``, selects results in the originating tab (OPS-011), plays the Trash sounds
/// (OPS-082), posts completion notifications (OPS-050), announces operations for VoiceOver
/// (A11Y-G021) and follows cloud uploads (OPS-G024, OPS-G028).
@Observable
public final class FileOperationCenter {
    /// Jobs that ran longer than this post a notification when the app is inactive (OPS-050).
    public static let notificationThreshold: TimeInterval = 10
    /// Provider renames are followed this long after a copy into a cloud folder (OPS-G028).
    public static let providerRenameWindow: TimeInterval = 60

    /// Every job of the session, oldest first (finished jobs stay until forgotten).
    public private(set) var jobs: [OperationJobState] = []

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let runner: any FileOperationRunning
    @ObservationIgnored private let factory: any OperationJobBuilding
    @ObservationIgnored let announcer: OperationAnnouncements
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var cloudTask: Task<Void, Never>?
    @ObservationIgnored private var renameWatches: [UUID: (subscription: FolderContentSubscription, task: Task<Void, Never>, expiry: ScheduledWork)] = [:]
    @ObservationIgnored private var completionWaiters: [UUID: [CheckedContinuation<OperationJobState?, Never>]] = [:]
    /// Set by ``stopFollowingEngine()``: pending work that resumes afterwards ends without
    /// touching the torn-down app model.
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var controlChain: Task<Void, Never>?
    /// The folders a running job writes into or removes from, whose changes are its own (A11Y-G022).
    @ObservationIgnored private var ownJobFolders: [UUID: [WeakReference<DirectoryModel>]] = [:]
    /// Tag edits shown at once in tag views (SEARCH-G009).
    @ObservationIgnored private(set) lazy var tagEdits = OptimisticTagEdits(app: app)
    /// The synthetic rows of items running transfers are writing (OPS-G005).
    public let inFlight: InFlightItems

    /// A center over the app's services.
    public init(app: AppModel) {
        self.app = app
        runner = app.services.operations
        factory = app.services.jobs
        announcer = OperationAnnouncements(app: app)
        inFlight = InFlightItems(app: app)
    }

    /// Starts following the engine (called once by the app model).
    func start() {
        guard updatesTask == nil else { return }
        let updates = runner.updates()
        updatesTask = Task { [weak self] in
            for await update in updates {
                self?.handle(update)
            }
        }
        if let cloud = app.services.cloud {
            let events = cloud.uploadEvents()
            cloudTask = Task { [weak self] in
                for await event in events {
                    self?.handle(event)
                }
            }
        }
        app.services.dialogBridge.target.onWaitingChange = { [weak self] id, waiting in
            self?.update(id) { $0.isWaitingForUser = waiting }
        }
        app.services.dialogBridge.target.anchorForJob = { [weak self] id in
            let window = self?.jobs.first { $0.id == id }?.origin.windowID
            return DialogAnchor(windowID: window, jobID: id)
        }
    }

    /// Stops following the engine and the upload monitor (``AppModel/tearDown()``).
    func stopFollowingEngine() {
        isStopped = true
        updatesTask?.cancel()
        cloudTask?.cancel()
        updatesTask = nil
        cloudTask = nil
        for job in Array(renameWatches.keys) { stopTracking(job) }
        let waiters = completionWaiters.values.flatMap(\.self)
        completionWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: nil) }
    }

    // MARK: Reading

    /// The jobs that still run.
    public var activeJobs: [OperationJobState] { jobs.filter { !$0.isFinished } }
    /// Whether any job runs (the status bar activity item, the Dock tile).
    public var hasActiveJobs: Bool { jobs.contains { !$0.isFinished } }
    /// The combined fraction of the running jobs (Dock tile progress bar).
    public var overallFraction: Double { OperationProgress.overallFraction(of: activeJobs.map(\.progress)) }
    /// "2 operations" style subtitle of the File Operations window.
    public var windowSubtitle: String? { OperationProgress.windowSubtitle(for: activeJobs.map(\.progress)) }
    /// A job by identifier.
    public func job(_ id: UUID) -> OperationJobState? { jobs.first { $0.id == id } }

    // MARK: Submitting

    /// Builds and submits a job. The drop-box warning runs first for operations that write into
    /// a folder (NAV-G022; `checksDestination` false when the caller already asked, e.g. a
    /// drop). Returns the job identifier, `nil` when the user cancelled or the job could not be
    /// built (the error is reported).
    @discardableResult
    public func submit(_ intent: FileOperationIntent, origin: OperationOrigin = .none, checksDestination: Bool = true) async -> UUID? {
        if checksDestination, let destination = intent.destinationFolder, intent.writesIntoDestination {
            guard await app.destinationPreflight.confirm(destination: destination, itemCount: intent.itemCount, windowID: origin.windowID) else {
                return nil
            }
        }
        let job: any OperationJob
        do {
            job = try factory.makeJob(for: intent, settings: app.settings)
        } catch {
            let explorerError = (error as? ExplorerError) ?? ExplorerError(error, url: nil)
            app.feedback.report(explorerError.message, category: .operation, kind: .error, windowID: origin.windowID, beep: true, priority: .high)
            return nil
        }
        let id = await submit(job: job, origin: origin, destination: intent.destinationFolder, itemCount: intent.itemCount)
        if let state = self.job(id), state.isFinished {
            // A job that ended before this point is already reconciled.
        } else {
            tagEdits.jobSubmitted(id, intent: intent)
            app.foreignProgress.jobSubmitted(id, intent: intent)
            let originDirectory = origin.tabID.flatMap(app.tab(withID:))?.directory
            inFlight.jobSubmitted(id, intent: intent) { [weak self] source in
                let id = ItemID(url: source)
                if let item = originDirectory?.item(withID: id) { return item }
                return self?.app.directoryModels.existingModel(for: .folderLocation(source.deletingLastPathComponent()))?.item(withID: id)
            }
        }
        return id
    }

    /// Submits a built job.
    @discardableResult
    public func submit(job: any OperationJob, origin: OperationOrigin, destination: URL? = nil, itemCount: Int? = nil) async -> UUID {
        if let tab = origin.tabID.flatMap(app.tab(withID:)), let folder = job.involvedVolumeURLs.last {
            tab.directory?.noteOwnChanges(to: [ItemID(url: folder)])
        }
        // The tab's folder and the destination change because of this job, not because of
        // another app: their changes are not announced (A11Y-G022).
        var folders: [DirectoryModel] = []
        if let model = origin.tabID.flatMap(app.tab(withID:))?.directory { folders.append(model) }
        if let destination, let model = app.directoryModels.existingModel(for: .folderLocation(destination)), !folders.contains(where: { $0 === model }) {
            folders.append(model)
        }
        for model in folders { model.beginOwnJob() }
        let id = await runner.submit(job)
        if !folders.isEmpty {
            if let ended = jobs.first(where: { $0.id == id }), ended.isFinished {
                for model in folders { model.endOwnJob() }
            } else {
                ownJobFolders[id] = folders.map(WeakReference.init)
            }
        }
        if !jobs.contains(where: { $0.id == id }) {
            var progress = job.initialProgress
            progress.id = id
            jobs.append(OperationJobState(id: id, progress: progress, origin: origin, isWaitingForUser: false, providerRenames: [],
                                          submittedAt: app.scheduler.now, destinationFolder: destination, itemCount: itemCount ?? progress.totalItems ?? 0))
        } else {
            update(id) {
                $0.origin = origin
                $0.destinationFolder = destination
                $0.itemCount = itemCount ?? $0.progress.totalItems ?? 0
            }
        }
        announcer.jobSubmitted(id)
        return id
    }

    /// Submits and waits for the end of the job; returns the final row.
    public func perform(_ intent: FileOperationIntent, origin: OperationOrigin = .none, checksDestination: Bool = true) async -> OperationJobState? {
        guard let id = await submit(intent, origin: origin, checksDestination: checksDestination) else { return nil }
        return await completion(of: id)
    }

    /// Runs a job of an automatic rule (RULE-006, RULE-007): it asks nothing, makes no sound and no
    /// announcement, and leaves the list when it ended. The outcome carries the undo record for
    /// the activity list.
    func performAutomatically(_ job: any OperationJob, conflicts: RuleConflictPolicy, destination: URL?) async -> OperationOutcome? {
        let id = await submit(job: UnattendedJob(job, conflicts: conflicts), origin: .automaticRule, destination: destination)
        let state = await completion(of: id)
        jobs.removeAll { $0.id == id }
        return state?.outcome
    }

    /// Waits until a job ended.
    public func completion(of id: UUID) async -> OperationJobState? {
        if let job = job(id), job.isFinished { return job }
        guard !isStopped, job(id) != nil else { return nil }
        return await withCheckedContinuation { continuation in
            completionWaiters[id, default: []].append(continuation)
        }
    }

    /// Move to Trash with the one confirmation of the operation (OPS-075, OPS-077, MAC-G041);
    /// items on volumes without a Trash are deleted after the confirmation (DEVICES-G6).
    ///
    /// With `neverDeletes`, and always from the page of a disk space analysis (DEV-206, DEV-209),
    /// items on such volumes stay where they are and the status bar says why.
    @discardableResult
    public func moveToTrash(_ items: [URL], origin: OperationOrigin = .none, neverDeletes: Bool = false) async -> UUID? {
        let isStoragePage = origin.tabID.flatMap(app.tab(withID:))?.storageView != nil
        return await delete(items, permanently: false, origin: origin, neverDeletes: neverDeletes || isStoragePage)
    }

    /// Delete Permanently (⌥⌘⌫) with its confirmation (OPS-076).
    @discardableResult
    public func deletePermanently(_ items: [URL], origin: OperationOrigin = .none) async -> UUID? {
        await delete(items, permanently: true, origin: origin)
    }

    private func delete(_ items: [URL], permanently: Bool, origin: OperationOrigin, neverDeletes: Bool = false) async -> UUID? {
        guard !items.isEmpty else { return nil }
        let plan = await factory.planDelete(items, permanently: permanently, settings: app.settings)
        if neverDeletes, plan.confirmation?.kind == .deletePermanently {
            app.feedback.report(loc("storage.trash.unavailable"), category: .operation, kind: .error, windowID: origin.windowID, beep: true)
            return nil
        }
        if let confirmation = plan.confirmation {
            guard let dialogs = app.dialogs else { return nil }
            let response = await dialogs.confirmDelete(confirmation, items: items, anchor: .window(origin.windowID))
            guard response.confirmed else { return nil }
            if response.suppressesFutureConfirmations, confirmation.kind == .moveToTrash {
                app.stores.settings.set(false, for: AppSettings.Keys.filesConfirmTrash)
            }
        }
        if let tip = plan.removableDriveTipVolumeName {
            app.feedback.report(DeletePlanner.removableDriveTip(volumeName: tip), category: .operation, windowID: origin.windowID)
        }
        return await submit(job: plan.job, origin: origin, itemCount: items.count)
    }

    /// Empty Trash with its confirmation (DEV-100).
    @discardableResult
    public func emptyTrash(volume: URL? = nil, itemCount: Int, hasItemsOnDisconnectedDrives: Bool = false, origin: OperationOrigin = .none) async -> UUID? {
        if let dialogs = app.dialogs {
            let confirmation = DeletePlanner.emptyTrashConfirmation(itemCount: itemCount, hasItemsOnDisconnectedDrives: hasItemsOnDisconnectedDrives)
            guard await dialogs.confirmDelete(confirmation, anchor: .window(origin.windowID)).confirmed else { return nil }
        }
        return await submit(.emptyTrash(volume: volume), origin: origin, checksDestination: false)
    }

    // MARK: Control

    /// Pauses a job.
    public func pause(_ id: UUID) { control { await $0.pause(id) } }
    /// Resumes a job.
    public func resume(_ id: UUID) { control { await $0.resume(id) } }
    /// Cancels a job.
    public func cancel(_ id: UUID) {
        ModelSignposts.emit(.jobCancelled, job(id).map { "\($0.progress.kind)" } ?? "")
        control { await $0.cancel(id) }
    }
    /// Starts a waiting job now (OPS-047).
    public func startNow(_ id: UUID) { control { await $0.startNow(id) } }
    /// Cancels every job.
    public func cancelAll() { control { await $0.cancelAll() } }

    /// Sends a control to the engine after the previous ones, so Pause followed by Resume
    /// reaches the engine in that order.
    private func control(_ body: @escaping @Sendable (any FileOperationRunning) async -> Void) {
        let previous = controlChain
        let runner = self.runner
        controlChain = Task {
            await previous?.value
            await body(runner)
        }
    }

    /// Removes finished jobs from the list (the File Operations window's Clear).
    public func forgetFinishedJobs() {
        jobs.removeAll { $0.isFinished && $0.cloudStatus == nil }
    }

    // MARK: Engine events

    private func update(_ id: UUID, _ body: (inout OperationJobState) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        body(&jobs[index])
    }

    private func handle(_ update: OperationUpdate) {
        switch update {
        case .submitted(let progress):
            if !jobs.contains(where: { $0.id == progress.id }) {
                jobs.append(OperationJobState(id: progress.id, progress: progress, origin: .none, isWaitingForUser: false, providerRenames: [],
                                              submittedAt: app.scheduler.now))
                announcer.jobSubmitted(progress.id)
            }
        case .progress(let progress, let detail):
            self.update(progress.id) {
                $0.progress = progress
                $0.detail = detail
            }
            inFlight.jobProgressed(progress.id, progress: progress)
            announcer.progressed(progress)
        case .finished(let progress, let outcome):
            finish(progress.id, progress: progress, outcome: outcome, failure: nil)
        case .failed(let progress, let failure):
            finish(progress.id, progress: progress, outcome: nil, failure: failure)
        }
    }

    private func finish(_ id: UUID, progress: OperationProgress, outcome: OperationOutcome?, failure: OperationFailure?) {
        for folder in ownJobFolders.removeValue(forKey: id) ?? [] { folder.object?.endOwnJob() }
        tagEdits.jobFinished(id, outcome: outcome, failure: failure)
        inFlight.jobFinished(id)
        app.foreignProgress.jobFinished(id)
        if !jobs.contains(where: { $0.id == id }) {
            jobs.append(OperationJobState(id: id, progress: progress, origin: .none, isWaitingForUser: false, providerRenames: [], submittedAt: app.scheduler.now))
        }
        let now = app.scheduler.now
        self.update(id) {
            $0.progress = progress
            $0.outcome = outcome
            $0.failure = failure
            $0.detail = nil
            $0.isWaitingForUser = false
            $0.finishedAt = now
        }
        guard let state = job(id) else { return }
        refreshPartialCopyBadges(state, outcome: outcome)
        let isAutomatic = outcome?.isAutomatic ?? false
        if let outcome {
            updateSearchResults(outcome)
            if !isAutomatic {
                registerUndo(outcome, state: state)
                selectResults(outcome, state: state)
                playSounds(outcome, kind: progress.kind)
                followCloudUploads(outcome, state: state)
            }
            refreshCapacities(outcome, state: state)
            app.cloudSpace.operationFinished(outcome, kind: progress.kind)
            app.storage.operationFinished(outcome, destination: state.destinationFolder, kind: progress.kind)
            for tab in app.allTabs { tab.comparisons.operationFinished(outcome) }
            if isAutomatic { announcer.forget(id) } else { announcer.finished(state, outcome: outcome) }
        } else if let failure {
            announcer.failed(state, failure: failure)
        }
        if !isAutomatic { postNotificationIfNeeded(state) }
        for waiter in completionWaiters.removeValue(forKey: id) ?? [] { waiter.resume(returning: state) }
    }

    /// A copy or duplicate that ends (completed, cancelled or failed, also a resumed copy) adds
    /// or removes the "Partial copy" marker of the folders it wrote (OPS-G012). Drop the cached
    /// answers and redraw those folders on every tab, so the badge follows at once instead of
    /// after the cache expired and the view scrolled.
    private func refreshPartialCopyBadges(_ state: OperationJobState, outcome: OperationOutcome?) {
        guard state.progress.kind == .copy || state.progress.kind == .duplicate else { return }
        app.itemFacts.invalidatePartialCopies()
        var urls = (outcome?.createdItems ?? []) + (outcome?.affectedItems ?? [])
        if let destination = state.destinationFolder { urls.append(destination) }
        // Only the top-level items can carry the marker; a huge flat copy redraws a bounded set
        // (the visible rows re-read their state on the next contents change anyway).
        let ids = Set(urls.prefix(Self.partialCopyRedrawLimit).map { ItemID(url: $0) })
        guard !ids.isEmpty else { return }
        for tab in app.allTabs { tab.browserView?.invalidateAppearance(of: ids) }
    }

    /// The most items a finished copy redraws for its partial-copy badges.
    static let partialCopyRedrawLimit = 2_048

    private func registerUndo(_ outcome: OperationOutcome, state: OperationJobState) {
        guard state.origin.registersUndo, var record = outcome.undo else { return }
        if let action = state.origin.undoActionOverride { record.action = action }
        app.undo.register(record, origin: state.origin)
    }

    /// Search results and tag views follow MacExplorer's own renames, moves and trashing at
    /// once, also while `search.liveResults` is off (SRCH-027): a renamed result keeps its row
    /// and its selection, a trashed or deleted one goes and the next row is selected.
    private func updateSearchResults(_ outcome: OperationOutcome) {
        guard let record = outcome.undo else { return }
        var moved: [ItemID: URL] = [:]
        var removed: [ItemID] = []
        for item in record.items {
            guard case .path(let before) = item.before else { continue }
            let oldID = ItemID(url: URL(filePath: before.path))
            switch item.after {
            case .path(let after) where after.path != before.path: moved[oldID] = URL(filePath: after.path)
            case .trash, .absent: removed.append(oldID)
            case .path: break
            }
        }
        guard !moved.isEmpty || !removed.isEmpty else { return }
        for model in app.directoryModels.models {
            switch model.location {
            case .search, .tag: break
            default: continue
            }
            let relocations = moved.compactMap { old, url in model.item(withID: old).map { (old: old, new: $0.relocated(to: url)) } }
            let gone = removed.filter { model.table.contains($0) }
            guard !relocations.isEmpty || !gone.isEmpty else { continue }
            // A renamed selected result stays selected under its new identity.
            for tab in app.windows.flatMap(\.allTabs) where tab.directory === model {
                let renamed = relocations.filter { tab.selection.selectedIDs.contains($0.old) }.map(\.new.id)
                if !renamed.isEmpty { tab.selection.expectSelection(of: renamed, reveals: false) }
            }
            model.applyLocalRelocations(relocations, removing: gone)
        }
    }

    private func selectResults(_ outcome: OperationOutcome, state: OperationJobState) {
        guard state.origin.selectsResults, !outcome.suppressesSelection, let tab = state.origin.tabID.flatMap(app.tab(withID:)) else { return }
        let produced = outcome.createdItems.isEmpty ? outcome.affectedItems : outcome.createdItems
        guard let folder = tab.folderURL?.modelPath else { return }
        let ids = produced.filter { $0.deletingLastPathComponent().modelPath == folder }.map { ItemID(url: $0) }
        guard !ids.isEmpty else { return }
        tab.directory?.noteOwnChanges(to: ids)
        tab.expectResults(ids, renaming: state.origin.renamesResult && ids.count == 1)
    }

    /// A finished copy, move, delete or Empty Trash changed the free space of the volumes it
    /// wrote to or removed from (VIEWS-G261).
    private func refreshCapacities(_ outcome: OperationOutcome, state: OperationJobState) {
        var folders = Set<String>()
        if let destination = state.destinationFolder { folders.insert(destination.modelPath) }
        for url in outcome.createdItems + outcome.affectedItems { folders.insert(url.deletingLastPathComponent().modelPath) }
        var refreshed = Set<String>()
        for path in folders {
            let url = URL(filePath: path, directoryHint: .isDirectory)
            guard let volume = app.volumes.volume(containing: url), refreshed.insert(volume.cacheKey).inserted else { continue }
            app.capacities.refresh(volume, reason: .operationFinished)
        }
    }

    private func playSounds(_ outcome: OperationOutcome, kind: FileOperationKind) {
        let enabled = app.settings[AppSettings.Keys.generalSoundsTrash]
        switch kind {
        case .moveToTrash where !outcome.affectedItems.isEmpty:
            app.services.sounds.playTrashSound(.moveToTrash, enabled: enabled)
        case .emptyTrash where !outcome.wasCancelled:
            app.services.sounds.playTrashSound(.emptyTrash, enabled: enabled)
        default:
            break
        }
    }

    private func postNotificationIfNeeded(_ state: OperationJobState) {
        guard app.settings[AppSettings.Keys.generalNotificationsOperationsFinished], !app.isApplicationActive,
              let finished = state.finishedAt, finished - state.submittedAt > Self.notificationThreshold,
              let presenter = app.notifications else { return }
        guard let text = OperationAnnouncements.notificationText(for: state) else { return }
        let resultFolder = (state.outcome?.createdItems.first ?? state.outcome?.affectedItems.first).map { URL(filePath: $0.deletingLastPathComponent().modelPath, directoryHint: .isDirectory) }
        let destination = state.destinationFolder ?? resultFolder
        let request = UserNotificationRequest(id: state.id, title: text.title, body: text.body,
                                              action: destination.map { .showFolder($0) } ?? .showSummary(jobID: state.id))
        Task { await presenter.post(request) }
    }

    // MARK: Cloud (OPS-G024, OPS-G028)

    private func followCloudUploads(_ outcome: OperationOutcome, state: OperationJobState) {
        guard let cloud = app.services.cloud, state.progress.kind == .copy || state.progress.kind == .move || state.progress.kind == .duplicate else { return }
        let items = outcome.createdItems.isEmpty ? outcome.affectedItems : outcome.createdItems
        guard let first = items.first else { return }
        Task { [weak self] in
            guard let provider = await cloud.providerName(for: first) else { return }
            let paused = await cloud.isSyncPaused(for: first)
            guard let self, !self.isStopped else { return }
            self.update(state.id) { $0.cloudStatus = paused ? .syncPaused(provider: provider) : .waitingToUpload(provider: provider) }
            await cloud.watchUploads(of: items, job: state.id)
            guard !self.isStopped else {
                await cloud.stopWatchingUploads(job: state.id)
                return
            }
            self.trackProviderRenames(of: items, provider: provider, job: state.id)
        }
    }

    private func handle(_ event: CloudUploadEvent) {
        switch event {
        case .pending:
            break
        case .failed(let job, let failures):
            var provider = ""
            var total = failures.count
            update(job) { state in
                provider = switch state.cloudStatus {
                case .waitingToUpload(let name)?, .syncPaused(let name)?, .uploadFailed(_, let name)?: name
                case nil: ""
                }
                state.uploadFailures += failures.filter { failure in !state.uploadFailures.contains { $0.url == failure.url } }
                total = state.uploadFailures.count
                state.cloudStatus = .uploadFailed(count: total, provider: provider)
            }
            postUploadFailure(job: job, failures: failures, provider: provider)
        case .finished(let job, _):
            update(job) { state in
                if case .uploadFailed = state.cloudStatus { return }
                state.cloudStatus = nil
            }
        }
    }

    // MARK: Temps (OPS-G011)

    /// The items that are temps of running or journaled operations: listings leave them out,
    /// even with hidden items shown; `nil` without an operation engine.
    public var activeTemporaryItems: ItemPredicate? {
        guard let names = app.services.temporaryNames else { return nil }
        return ItemPredicate(id: "operationTemporaries") { item in Self.isActiveTemporary(item, names: names) }
    }

    /// Whether an item is a temp of a running or journaled operation.
    nonisolated static func isActiveTemporary(_ item: FileItem, names: any OperationTemporaryNames) -> Bool {
        guard TemporaryNames.isTemporaryName(item.name) else { return false }
        let folder = item.url.deletingLastPathComponent().modelPath
        if names.isActive(item.name, inFolder: folder) { return true }
        // The engine records POSIX paths; `/private/var` and `/var` name the same folder.
        let canonical = Location.canonicalPath(folder)
        return names.activeNames.contains { Location.canonicalPath(Location.normalizedPath($0.key)) == canonical && $0.value.contains(item.name) }
    }

    /// "Temporary file of a MacExplorer operation" for a file of the temp shape that no running
    /// or journaled operation owns (another Mac's, or a leftover): the views show it dimmed with
    /// this tooltip while hidden items are shown (OPS-G011); `nil` for every other item.
    public func foreignTemporaryFileToolTip(for item: FileItem) -> String? {
        guard TemporaryNames.isTemporaryName(item.name) else { return nil }
        if let names = app.services.temporaryNames, Self.isActiveTemporary(item, names: names) { return nil }
        return TemporaryNames.foreignTemporaryFileToolTip
    }

    /// While MacExplorer is inactive, an upload error is also a notification with the provider's
    /// action: Show opens the job's summary, "Manage Storage…" the storage settings when the
    /// provider ran out of space (OPS-G025).
    private func postUploadFailure(job: UUID, failures: [CloudUploadFailure], provider: String) {
        guard !app.isApplicationActive, !failures.isEmpty, let presenter = app.notifications else { return }
        let note = CloudUploadMonitor.failureNotification(job: job, failures: failures, providerName: provider)
        var links: [UserNotificationRequest.LinkAction] = []
        if failures.contains(where: \.isQuotaExceeded), let url = Self.manageStorageURL(provider: provider) {
            links.append(UserNotificationRequest.LinkAction(id: "manageStorage", title: CloudUploadMonitor.manageStorageTitle, url: url))
        }
        let request = UserNotificationRequest(id: job, title: note.title, body: note.body, action: .showSummary(jobID: job), linkActions: links)
        Task { await presenter.post(request) }
    }

    /// Where "Manage Storage…" leads: iCloud's storage settings for iCloud Drive; other
    /// providers manage their storage in their own apps, which the File Operations window's
    /// row offers (OPS-G026), so their notification has Show only.
    static func manageStorageURL(provider: String) -> URL? {
        provider == iCloudDriveProviderName ? FolderSyncState.iCloudStorageSettingsURL : nil
    }

    /// The provider name ExplorerSystem's detector gives iCloud Drive (a product name, never
    /// translated).
    static let iCloudDriveProviderName = "iCloud Drive"

    private func trackProviderRenames(of items: [URL], provider: String, job: UUID) {
        guard let folder = items.first?.deletingLastPathComponent() else { return }
        let names = Dictionary(items.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        let watcher = app.services.watcher
        Task { [weak self] in
            let subscription = await watcher.watchContents(of: folder, tier: .foreground)
            guard let self, !self.isStopped else {
                await watcher.release(subscription)
                return
            }
            let task = Task { [weak self] in
                for await change in subscription.changes {
                    self?.inspect(change, names: names, provider: provider, job: job)
                }
            }
            let expiry = self.app.scheduler.schedule(after: Self.providerRenameWindow) { [weak self] in
                self?.stopTracking(job)
            }
            self.renameWatches[job] = (subscription, task, expiry)
        }
    }

    private func inspect(_ change: DirectoryChangeSet, names: [String: URL], provider: String, job: UUID) {
        let removed = change.removed.filter { names[$0.lastPathComponent] != nil }
        guard !removed.isEmpty, !change.added.isEmpty else { return }
        for original in removed {
            let base = NameGenerator.split(original.lastPathComponent, isFolder: false)
            guard let renamed = change.added.first(where: { candidate in
                let split = NameGenerator.split(candidate.lastPathComponent, isFolder: false)
                return split.pathExtension == base.pathExtension && split.base.hasPrefix(base.base) && candidate.lastPathComponent != original.lastPathComponent
            }) else { continue }
            let rename = ProviderRename(provider: provider, originalName: FileNameCodec.displayName(of: original), newName: FileNameCodec.displayName(of: renamed))
            update(job) { $0.providerRenames.append(rename) }
            app.undo.itemWasRenamedByProvider(from: original, to: renamed)
            if let tab = self.job(job)?.origin.tabID.flatMap(app.tab(withID:)), tab.selection.isSelected(ItemID(url: original)) {
                tab.selection.expectSelection(of: [ItemID(url: renamed)], reveals: false)
            }
        }
    }

    private func stopTracking(_ job: UUID) {
        guard let watch = renameWatches.removeValue(forKey: job) else { return }
        watch.task.cancel()
        watch.expiry.cancel()
        let watcher = app.services.watcher
        Task { await watcher.release(watch.subscription) }
    }
}

extension FileOperationIntent {
    /// Whether the intent writes new items into ``destinationFolder`` (drop-box warning).
    nonisolated var writesIntoDestination: Bool {
        switch self {
        case .copy, .move, .transfer, .extract, .createAliases, .createNamedAlias, .createInternetShortcut, .createNamedInternetShortcut,
             .createLocationFile, .newDocument:
            true
        default: false
        }
    }
}
