import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// The dialog and window states of A11Y-G130 that the browser-window walk cannot reach: built
/// for real by ExplorerDialogsUI's coordinator over a recording dialog host (nothing appears on
/// screen and no modal session runs).
enum DialogAuditState: String, CaseIterable {
    /// Properties of a file, every tab.
    case properties
    /// Properties of a folder, every tab (Sharing and Customize among them).
    case propertiesFolder
    /// Properties of an alias, every tab (Alias among them).
    case propertiesAlias
    /// Properties of a mounted volume (the startup volume), every tab (General, Tools,
    /// Hardware).
    case propertiesVolume
    /// "Replace or Skip Files" with one conflict.
    case replaceOrSkip
    /// "File Conflicts" (Let me decide for each file).
    case fileConflicts
    /// The File Operations window with a running copy, compact.
    case fileOperations
    /// The File Operations window with More details shown and the copy paused.
    case fileOperationsExpanded
    /// The File Operations window whose copy waits in its row for an answer to an error (the
    /// row's error buttons shown).
    case fileOperationsError
    /// The Choose Details sheet.
    case chooseDetails
    /// The Move-to folder picker.
    case folderPicker
    /// The Settings window, every tab.
    case settings
}

/// A browser window and its dialogs for the audits of ``DialogAuditState``.
@MainActor
final class DialogAuditFixture {
    let harness: DialogHarness
    let hooks: IOHooks
    let gate: OperationGate
    let window: WindowModel
    let file: URL
    /// A Finder alias of ``file`` (a bookmark file) next to it.
    let alias: URL
    private var tasks: [Task<Void, Never>] = []
    private var heldCopy: UUID?

    private init(harness: DialogHarness, hooks: IOHooks, gate: OperationGate, window: WindowModel, file: URL, alias: URL) {
        self.harness = harness
        self.hooks = hooks
        self.gate = gate
        self.window = window
        self.file = file
        self.alias = alias
    }

    static func make() async throws -> DialogAuditFixture {
        let hooks = IOHooks()
        let harness = try await DialogHarness.make(hooks: hooks)
        let fixture = harness.fixture
        let file = try fixture.file("Documents/Audit/Quarterly report.docx", contents: String(repeating: "x", count: 14_336))
        let alias = file.deletingLastPathComponent().appending(component: "Quarterly report alias")
        let bookmark = try file.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: alias)
        let window = try await fixture.openWindow(at: file.deletingLastPathComponent())
        try fixture.makeKey(window)
        return DialogAuditFixture(harness: harness, hooks: hooks, gate: OperationGate(), window: window, file: file, alias: alias)
    }

    /// The item whose Properties a state shows: the document, its folder, its alias or the
    /// startup volume (only read).
    func propertiesItem(for state: DialogAuditState) -> URL? {
        switch state {
        case .properties: file
        case .propertiesFolder: file.deletingLastPathComponent()
        case .propertiesAlias: alias
        case .propertiesVolume: URL(fileURLWithPath: "/", isDirectory: true)
        default: nil
        }
    }

    var fixture: AppTestFixture { harness.fixture }
    var anchor: DialogAnchor { DialogAnchor(windowID: window.id) }

    /// Releases a held copy, cancels the open dialogs and tears the fixture down.
    func tearDown() async {
        gate.open()
        for task in tasks { task.cancel() }
        for task in tasks { _ = await task.value }
        try? await fixture.waitForOperations()
        harness.tearDown()
    }

    /// Opens a state and runs `check` on each of its windows (Properties and Settings: one per
    /// tab); returns the issues by window name ("properties.general", "replaceOrSkip" …).
    func walk(_ state: DialogAuditState, check: (NSWindow) -> [String]) async throws -> [String: [String]] {
        let coordinator = try harness.coordinator
        var found: [String: [String]] = [:]
        func record(_ name: String, _ window: NSWindow) async {
            window.contentView?.layoutSubtreeIfNeeded()
            await settle(250)
            window.displayIfNeeded()
            let issues = check(window)
            if !issues.isEmpty { found[name] = issues }
        }
        switch state {
        case .properties, .propertiesFolder, .propertiesAlias, .propertiesVolume:
            let item = try #require(propertiesItem(for: state))
            let before = coordinator.properties.controllers.count
            coordinator.showProperties(PropertiesRequest(items: [item], tab: .general))
            try await eventuallyOnMain(timeout: .seconds(10), "Properties of \(item.lastPathComponent) opens") {
                coordinator.properties.controllers.count > before && coordinator.properties.controllers.last?.tabIDs.isEmpty == false
            }
            let controller = try #require(coordinator.properties.controllers.last)
            let propertiesWindow = try #require(controller.window)
            await settle(500)
            for id in controller.tabIDs {
                _ = controller.select(id)
                await record("\(state.rawValue).\(id.rawValue)", propertiesWindow)
            }
            controller.cancel()
        case .replaceOrSkip, .fileConflicts:
            let conflict = FileConflict(kind: .fileOntoFile, source: file, destination: fixture.home.appending(path: "Downloads/Quarterly report.docx"),
                                        sourceSize: 14_336, sourceDateModified: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                        destinationSize: 2_048, destinationDateModified: Date(timeIntervalSinceReferenceDate: 790_000_000),
                                        remainingConflictsOfSameKind: 0, destinationHasCoarseTimestamps: false)
            let job = OperationProgress(kind: .copy, phase: .running, sourceName: "Audit", destinationName: "Downloads", totalItems: 2, totalBytes: nil,
                                        completedItems: 0, completedBytes: 0, currentItemName: nil, startedAt: Date(), updatedAt: nil, bytesPerSecond: nil, speedSamples: [])
            let presented = harness.host.presentations.count
            let task = Task { _ = await coordinator.resolveConflicts([conflict], job: job, anchor: self.anchor) }
            tasks.append(task)
            let replaceWindow = try await harness.waitForPresentation(after: presented, "Replace or Skip Files")
            if state == .replaceOrSkip {
                await record("replaceOrSkip", replaceWindow)
            } else {
                let flow = try #require(coordinator.fileOperations.openConflictFlows.values.first)
                let decided = harness.host.presentations.count
                try #require(flow.replaceOrSkipDialog).choose(.decide)
                let conflictsWindow = try await harness.waitForPresentation(after: decided, "File Conflicts")
                await record("fileConflicts", conflictsWindow)
            }
            task.cancel()
            _ = await task.value
            for presentation in harness.host.visible { presentation.window.close() }
        case .fileOperations, .fileOperationsExpanded:
            let id = try await startHeldCopy()
            coordinator.showFileOperations()
            let operations = coordinator.fileOperations.operationsWindow
            operations.update()
            try await eventuallyOnMain(timeout: .seconds(5), "the copy's row is shown") { operations.rowViews.count == 1 }
            if state == .fileOperationsExpanded {
                fixture.app.operations.pause(id)
                try await eventuallyOnMain(timeout: .seconds(5), "the copy pauses") { fixture.app.operations.job(id)?.progress.phase == .paused }
                operations.model.showsMoreDetails = true
            }
            operations.update()
            await record(state.rawValue, operations.panel)
            if state == .fileOperationsExpanded {
                operations.model.showsMoreDetails = false
                fixture.app.operations.resume(id)
            }
        case .fileOperationsError:
            // The held copy reports a read error; the error waits in its row with its buttons.
            let id = try await startHeldCopy()
            let job = try #require(fixture.app.operations.job(id)?.progress)
            let failure = OperationFailure(error: ExplorerError(.readFailed, url: file, domain: NSPOSIXErrorDomain, code: Int(EIO), posixCode: EIO), item: file,
                                           context: FailureContext(phase: .sourceDataRead, role: .source, attempts: 1, failureOffset: 4_096))
            let dialogs = coordinator.fileOperations
            let presented = harness.host.presentations.count
            let recovery = Task { _ = await dialogs.recover(from: failure, job: job, anchor: DialogAnchor(jobID: id)) }
            tasks.append(recovery)
            try await eventuallyOnMain(timeout: .seconds(5), "the error waits in its row") { dialogs.openErrorDialogs[id] != nil }
            coordinator.showFileOperations()
            let operations = dialogs.operationsWindow
            operations.update()
            try await eventuallyOnMain(timeout: .seconds(5), "the row shows its error buttons") { operations.rowViews[id]?.errorButtons.isEmpty == false }
            operations.update()
            await record(state.rawValue, operations.panel)
            // Skip answers the error; the copy goes on waiting at the gate.
            if let skip = operations.rowViews[id]?.errorButtons["skip"] { skip.performClick(nil) } else { recovery.cancel() }
            _ = await recovery.value
            for presentation in harness.host.presentations.dropFirst(presented) { presentation.window.close() }
            operations.update()
        case .chooseDetails:
            let tab = try #require(window.activeTab)
            let request = ChooseDetailsRequest(location: tab.location, columns: tab.resolvedView.settings.columns)
            let presented = harness.host.presentations.count
            let task = Task { _ = await coordinator.chooseDetails(request, anchor: self.anchor) }
            tasks.append(task)
            await record("chooseDetails", try await harness.waitForPresentation(after: presented, "Choose Details"))
            task.cancel()
            _ = await task.value
            for presentation in harness.host.visible { presentation.window.close() }
        case .folderPicker:
            let request = FolderPickerRequest(purpose: .moveTo, itemCount: 1, initialFolder: fixture.home.appending(component: "Documents", directoryHint: .isDirectory),
                                              itemName: file.lastPathComponent) // posix-name: the fixture's file
            let presented = harness.host.presentations.count
            let task = Task { _ = await coordinator.chooseFolder(request, anchor: self.anchor) }
            tasks.append(task)
            let picker = try await harness.waitForPresentation(after: presented, "the folder picker")
            await settle(500)
            await record("folderPicker", picker)
            task.cancel()
            _ = await task.value
            for presentation in harness.host.visible { presentation.window.close() }
        case .settings:
            let settings = coordinator.makeSettingsWindow()
            for tab in SettingsTab.allCases {
                settings.select(tab, remember: false)
                await record("settings.\(tab.rawValue)", settings.window)
            }
            settings.close()
        }
        return found
    }

    /// A copy of two files that waits at the gate on the first one (its row stays in File
    /// Operations); released by ``tearDown()``.
    private func startHeldCopy() async throws -> UUID {
        if let heldCopy { return heldCopy }
        let source = try fixture.file("Documents/Audit/big.txt", contents: String(repeating: "x", count: 4096))
        let second = try fixture.file("Documents/Audit/second.txt", contents: String(repeating: "y", count: 4096))
        let destination = try fixture.folder("Backup")
        let gate = gate
        hooks.before(.openSource, matching: "big.txt") { _ in gate.wait() }
        let job = TransferJob(mode: .copy, sources: [source, second], destination: destination, services: try fixture.operationServices)
        let id = await fixture.app.operations.submit(job: job, origin: .none, destination: destination, itemCount: 2)
        try await eventuallyOnMain(timeout: .seconds(5), "the copy reached the gate") { gate.isWaiting }
        heldCopy = id
        return id
    }
}
