#if !DISTRIBUTION
import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The dialogs `--snapshot-dialog` reviews besides the browser window (MAC-G088, PANE-165): the
/// localization runs launch the app in German with `-NSShowNonLocalizedStrings YES` (a string
/// without its German value shows as its key in capitals) and in German double length, and read
/// each dialog's accessibility texts and clipped labels from the snapshot's JSON.
///
/// The dialogs are ExplorerDialogsUI's real ones, built by the app's dialog coordinator over an
/// off-screen host (``SnapshotDialogs/host``): nothing is shown on screen, no modal session runs,
/// and every dialog is answered or cancelled before the snapshot quits. The Settings window reads
/// no login-item or default-app state of the Mac (``SnapshotSettingsSystemServices``).
@MainActor
enum SnapshotDialogs {
    /// The host the snapshot's dialog coordinator presents on (recorded, never shown).
    static let host = SnapshotDialogHost()

    /// Renders a reviewed window as a picture (the snapshot session writes
    /// `<stem>-<window>.png`; A11Y-G135).
    static var picture: ((String, NSWindow) -> Void)?

    /// The dialog coordinator of a snapshot that reviews `dialog`: Properties keeps the app's
    /// own (it opens a separate window); every other dialog is presented on ``host``.
    static func makeDialogs(for dialog: LaunchArguments.SnapshotDialog?) -> ((AppEnvironment) -> any DialogPresenting)? {
        guard let dialog, dialog != .properties, dialog != .volumeProperties else { return nil }
        return { environment in
            DialogPresenterFactory.make(for: environment, host: host, windowPresenter: SnapshotWindowPresenter(),
                                        settingsSystem: SnapshotSettingsSystemServices())
        }
    }

    /// The longest wait for a dialog to appear.
    static let presentationTimeout: Duration = .seconds(10)

    /// Reviews `dialog` over the browser window of `tab`; the reviews by name ("settings.view",
    /// "replaceOrSkip", "fileOperations.details" …).
    static func review(_ dialog: LaunchArguments.SnapshotDialog, tab: TabModel, window: WindowModel, home: URL,
                       environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        guard let coordinator = environment.app.dialogs as? DialogCoordinator else { return [:] }
        let anchor = DialogAnchor(windowID: window.id)
        switch dialog {
        case .properties:
            return await SnapshotSession.reviewProperties(of: tab, home: home, environment: environment)
        case .volumeProperties:
            return await SnapshotSession.reviewProperties(of: URL(fileURLWithPath: "/", isDirectory: true), environment: environment)
        case .settings:
            return await reviewSettings(coordinator)
        case .conflicts, .fileOperations, .fileOperationsError:
            return await reviewBlockedCopy(dialog, coordinator: coordinator, home: home, environment: environment)
        case .batchRename:
            let items = tab.contents.snapshot.items.filter { !$0.isFolderLike }
            let request = BulkRenameRequest(items: Array(items.prefix(3)), lastRules: [])
            return await reviewSheet("batchRename") { _ = await coordinator.bulkRename(request, anchor: anchor) }
        case .serverEditor:
            let list = SnapshotFixture.servers()
            guard let nas = list.servers.first(where: { $0.address == "nas.local" }) else { return [:] }
            let request = ServerEditorRequest(server: nas, isNew: false, groups: list.groups.map(\.name), groupName: list.groups.first?.name ?? "",
                                              savedPasswords: nas.passwordKeys)
            var reviews = await reviewSheet("serverEditor") { _ = await coordinator.editServer(request, anchor: anchor) }
            let new = ServerEditorRequest(server: ServerEntry(name: "", address: "", system: .linux, ways: [ServerWay(kind: .ssh)]), isNew: true, groups: request.groups)
            reviews.merge(await reviewSheet("serverEditor.new") { _ = await coordinator.editServer(new, anchor: anchor) }) { _, new in new }
            let connect = ConnectToServerRequest(initialAddress: "smb://nas.local/media")
            reviews.merge(await reviewSheet("connectToServer") { _ = await coordinator.connectToServer(connect, anchor: anchor) }) { _, new in new }
            return reviews
        case .sshImport:
            let request = SSHImportRequest(hosts: SnapshotFixture.sshHosts, existing: ["raspberry"], groups: SnapshotFixture.servers().groups.map(\.name))
            return await reviewSheet("sshImport") { _ = await coordinator.chooseSSHHosts(request, anchor: anchor) }
        case .chooseDetails:
            let request = ChooseDetailsRequest(location: tab.location, columns: tab.resolvedView.settings.columns)
            return await reviewSheet("chooseDetails") { _ = await coordinator.chooseDetails(request, anchor: anchor) }
        case .freeUpCloud:
            let cloud = CloudProvider(id: "OneDrive-Personal", kind: .oneDrive, providerName: "OneDrive", accountName: "Personal",
                                      rootURL: home.appending(path: "Library/CloudStorage/OneDrive-Personal", directoryHint: .isDirectory))
            return await reviewSheet("freeUpCloud", settles: .milliseconds(500)) {
                _ = await coordinator.cloud.freeUpSpace(in: cloud, app: environment.app, service: SnapshotCloudSpace(cloud: cloud), anchor: anchor)
            }
        case .folderPicker:
            let item = tab.selection.selectedItems.first?.url ?? home.appending(components: "Documents", "Meeting notes.md")
            let request = FolderPickerRequest(purpose: .moveTo, itemCount: 1, initialFolder: home.appending(component: "Documents", directoryHint: .isDirectory),
                                              itemName: FileNameCodec.display(fromPOSIX: item.lastPathComponent))
            return await reviewSheet("folderPicker", settles: .milliseconds(500)) { _ = await coordinator.chooseFolder(request, anchor: anchor) }
        }
    }

    // MARK: Settings

    /// Every pane of the Settings window.
    static func reviewSettings(_ coordinator: DialogCoordinator) async -> [String: SnapshotReview.DialogReview] {
        let settings = coordinator.makeSettingsWindow()
        var reviews: [String: SnapshotReview.DialogReview] = [:]
        for pane in SettingsTab.allCases {
            settings.select(pane, remember: false)
            reviews["settings.\(pane.rawValue)"] = await review(settings.window, as: "settings.\(pane.rawValue)")
        }
        settings.close()
        return reviews
    }

    // MARK: Sheets

    /// Presents a sheet by running `present` (which waits for its answer), reviews the window
    /// it presents and cancels it.
    static func reviewSheet(_ name: String, settles delay: Duration = .zero,
                            present: @escaping @MainActor () async -> Void) async -> [String: SnapshotReview.DialogReview] {
        let before = host.presentations.count
        let task = Task { await present() }
        defer { task.cancel() }
        guard let window = await presentedWindow(after: before) else {
            Log.app.error("Snapshot: the \(name, privacy: .public) dialog did not appear")
            return [:]
        }
        // The folder picker lists its folders asynchronously.
        if delay > .zero { try? await Task.sleep(for: delay) }
        let reviewed = await review(window, as: name)
        task.cancel()
        _ = await task.value
        closeVisibleDialogs()
        return [name: reviewed]
    }

    // MARK: A copy that waits for its conflict

    /// Copies Documents ▸ "Meeting notes.md" into Documents ▸ Archive, which already has a file of
    /// that name: the copy waits for the "Replace or Skip Files" answer. `.conflicts` reviews that
    /// dialog and "File Conflicts" (Let me decide for each file); `.fileOperations` reviews the
    /// File Operations window with the waiting copy, compact and with More details;
    /// `.fileOperationsError` reviews it while the copy's row also waits for the answer to a read
    /// error (its error buttons shown), which is skipped afterwards. The copy is cancelled
    /// afterwards.
    static func reviewBlockedCopy(_ dialog: LaunchArguments.SnapshotDialog, coordinator: DialogCoordinator, home: URL,
                                  environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        let documents = home.appending(component: "Documents", directoryHint: .isDirectory)
        let source = documents.appending(component: "Meeting notes.md")
        let archive = documents.appending(component: "Archive", directoryHint: .isDirectory)
        do {
            try Data("An older copy of the notes.\n".utf8).write(to: archive.appending(component: "Meeting notes.md"))
        } catch {
            Log.app.error("Snapshot: the conflicting file could not be written: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return [:]
        }
        let operations = environment.app.operations
        guard let jobID = await operations.submit(.copy(sources: [source], destination: archive), origin: .none) else {
            Log.app.error("Snapshot: the copy did not start")
            return [:]
        }
        // The File Operations window may appear first (after its show delay): wait for the
        // conflict's own dialog.
        let asked = ContinuousClock.now.advanced(by: presentationTimeout)
        while coordinator.fileOperations.openConflictFlows.values.first?.replaceOrSkipDialog == nil, ContinuousClock.now < asked {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let flow = coordinator.fileOperations.openConflictFlows.values.first, let replaceOrSkip = flow.replaceOrSkipDialog else {
            Log.app.error("Snapshot: the copy did not ask about its conflict")
            operations.cancelAll()
            return [:]
        }
        var reviews: [String: SnapshotReview.DialogReview] = [:]
        switch dialog {
        case .fileOperations:
            coordinator.showFileOperations()
            let window = coordinator.fileOperations.operationsWindow
            window.update()
            reviews["fileOperations"] = await review(window.panel, as: "fileOperations")
            window.model.showsMoreDetails = true
            window.update()
            reviews["fileOperations.details"] = await review(window.panel, as: "fileOperations.details")
            window.model.showsMoreDetails = false
            coordinator.hideFileOperations()
            replaceOrSkip.choose(.stop)
        case .fileOperationsError:
            reviews.merge(await reviewErrorRow(of: jobID, source: source, coordinator: coordinator, environment: environment)) { _, new in new }
            replaceOrSkip.choose(.stop)
        default:
            reviews["replaceOrSkip"] = await review(replaceOrSkip.window, as: "replaceOrSkip")
            replaceOrSkip.choose(.decide)
            let decided = ContinuousClock.now.advanced(by: presentationTimeout)
            while flow.fileConflictsDialog == nil, ContinuousClock.now < decided {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if let conflicts = flow.fileConflictsDialog {
                reviews["fileConflicts"] = await review(conflicts.window, as: "fileConflicts")
                conflicts.cancelButton.performClick(nil)
            } else {
                Log.app.error("Snapshot: File Conflicts did not appear")
            }
        }
        operations.cancelAll()
        let deadline = ContinuousClock.now.advanced(by: presentationTimeout)
        while operations.hasActiveJobs, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        closeVisibleDialogs()
        return reviews
    }

    /// The File Operations window while the row of `jobID` waits for the answer to a read error
    /// of `source`: the row shows the error with its buttons. Skip answers it afterwards.
    static func reviewErrorRow(of jobID: UUID, source: URL, coordinator: DialogCoordinator,
                               environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        guard let job = environment.app.operations.job(jobID)?.progress else {
            Log.app.error("Snapshot: the copy's job is gone")
            return [:]
        }
        let failure = OperationFailure(error: ExplorerError(.readFailed, url: source, domain: NSPOSIXErrorDomain, code: Int(EIO), posixCode: EIO), item: source,
                                       context: FailureContext(phase: .sourceDataRead, role: .source, attempts: 1, failureOffset: 4_096))
        let dialogs = coordinator.fileOperations
        let recovery = Task { _ = await dialogs.recover(from: failure, job: job, anchor: DialogAnchor(jobID: jobID)) }
        let shown = ContinuousClock.now.advanced(by: presentationTimeout)
        while dialogs.openErrorDialogs[jobID] == nil, ContinuousClock.now < shown {
            try? await Task.sleep(for: .milliseconds(50))
        }
        coordinator.showFileOperations()
        let window = dialogs.operationsWindow
        window.update()
        while window.rowViews[jobID]?.errorButtons.isEmpty != false, ContinuousClock.now < shown {
            try? await Task.sleep(for: .milliseconds(50))
            window.update()
        }
        var reviews: [String: SnapshotReview.DialogReview] = [:]
        if window.rowViews[jobID]?.errorButtons.isEmpty == false {
            reviews["fileOperations.error"] = await review(window.panel, as: "fileOperations.error")
        } else {
            Log.app.error("Snapshot: the copy's row shows no error")
        }
        window.model.answerError(of: jobID, buttonID: "skip")
        let answered = ContinuousClock.now.advanced(by: presentationTimeout)
        while dialogs.openErrorDialogs[jobID] != nil, ContinuousClock.now < answered {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if dialogs.openErrorDialogs[jobID] != nil { recovery.cancel() }
        _ = await recovery.value
        coordinator.hideFileOperations()
        return reviews
    }

    // MARK: Support

    /// The window the host presents after `count` presentations (bounded wait).
    static func presentedWindow(after count: Int) async -> NSWindow? {
        let deadline = ContinuousClock.now.advanced(by: presentationTimeout)
        while host.presentations.count <= count, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return host.presentations.count > count ? host.presentations.last?.window : nil
    }

    /// Lays a dialog out, lets its asynchronous content arrive, renders and reviews it.
    static func review(_ window: NSWindow, as name: String) async -> SnapshotReview.DialogReview {
        window.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        picture?(name, window)
        return SnapshotReview.DialogReview(window: window)
    }

    /// Closes the dialogs still on the host.
    static func closeVisibleDialogs() {
        for presentation in host.visible { presentation.window.close() }
    }
}

/// Sample numbers for the sheet Free Up Space in a cloud. It looks at no file and frees none.
private nonisolated struct SnapshotCloudSpace: CloudSpaceServicing {
    let cloud: CloudProvider

    func clouds() async -> [CloudProvider] { [cloud] }
    func roots(of cloud: CloudProvider) async -> [URL] { [cloud.rootURL] }
    func obstacle(for url: URL) async -> CloudSpaceObstacle? { .unknownStatus }
    func free(_ url: URL) async -> CloudSpaceOutcome { .skipped(.unknownStatus) }
    func survey(_ urls: [URL], progress: (@Sendable (CloudSpaceSurvey.Tally) -> Void)?) async throws(CancellationError) -> CloudSpaceSurvey {
        let files = (0..<120).map { CloudSpaceSurvey.File(path: cloud.rootURL.path + "/\($0)", bytes: 104_857_600, lastUsed: .distantPast) }
        return CloudSpaceSurvey(freeable: files, kept: [.keptOnDevice: .init(count: 12, bytes: 3_400_000_000), .notUploaded: .init(count: 1, bytes: 52_000_000)])
    }
    func openApp(of cloud: CloudProvider) async -> Bool { false }
}
#endif
