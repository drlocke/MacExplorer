import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

/// Holds a file operation inside an I/O hook until the test releases it (the job is then
/// "running" for as long as the test needs).
nonisolated final class OperationGate: Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let entered = Mutex(false)

    /// Whether the job reached the gate.
    var isWaiting: Bool { entered.withLock { $0 } }

    /// Blocks the engine's queue until ``open()`` (at most 30 s).
    func wait() {
        entered.withLock { $0 = true }
        _ = semaphore.wait(timeout: .now() + 30)
    }

    /// Lets the job continue.
    func open() {
        semaphore.signal()
    }
}

/// The app's operation engine with a signal once the engine has received a cancellation: the
/// test opens a gate only then, so a job held at the gate always meets the cancellation at its
/// next checkpoint (no race between the gate and Quit Anyway / Cancel).
nonisolated final class CancelSignallingRunner: FileOperationRunning {
    private let base: any FileOperationRunning
    private let onCancel: @Sendable () -> Void

    /// Forwards everything to `base`; `onCancel` runs after the engine processed a cancel.
    init(base: any FileOperationRunning, onCancel: @escaping @Sendable () -> Void) {
        self.base = base
        self.onCancel = onCancel
    }

    func updates() -> AsyncStream<OperationUpdate> { base.updates() }
    func submit(_ job: any OperationJob) async -> UUID { await base.submit(job) }
    func outcome(of id: UUID) async throws -> OperationOutcome { try await base.outcome(of: id) }
    func pause(_ id: UUID) async { await base.pause(id) }
    func resume(_ id: UUID) async { await base.resume(id) }
    func startNow(_ id: UUID) async { await base.startNow(id) }

    func cancel(_ id: UUID) async {
        await base.cancel(id)
        onCancel()
    }

    func cancelAll() async {
        await base.cancelAll()
        onCancel()
    }
}

extension AppTestFixture {
    /// A fixture whose operation engine runs with I/O hooks (simulated crashes, gates).
    static func make(hooks: IOHooks, configure: (inout AppConfiguration) -> Void = { _ in }) async throws -> AppTestFixture {
        try await make { configuration in
            let base = configuration.customizeServices
            configuration.customizeServices = { services in
                base(&services)
                guard let live = services.undo as? LiveUndoExecutor else { return }
                var operationServices = live.executor.services
                operationServices.hooks = hooks
                services.undo = LiveUndoExecutor(services: operationServices)
            }
            configure(&configuration)
        }
    }

    /// The operation services of the fixture's engine.
    var operationServices: OperationServices {
        get throws { try #require(app.services.undo as? LiveUndoExecutor).executor.services }
    }

    /// Runs a move with a simulated crash at `call` on `crashName` in a second engine over the
    /// same journals (the process "died" mid-operation). Returns the sources' and the
    /// destination's folders.
    func crashedMove(_ names: [String], from source: String = "S", to destination: String = "D", crashAt call: IOCall = .renameExclusive,
                     crashName: String) async throws -> (source: URL, destination: URL) {
        let sourceFolder = try folder(source)
        let destinationFolder = try folder(destination)
        for name in names { try file("\(source)/\(name)", contents: name) }
        let hooks = IOHooks()
        hooks.crash(at: call, matching: crashName)
        var services = try operationServices
        services.hooks = hooks
        let settingsStore = app.stores.settings
        let engine = FileOperationEngine(services: services, interaction: app.services.dialogBridge.interaction(privileged: nil), settings: { settingsStore.settings })
        let job = TransferJob(mode: .move, sources: names.map { sourceFolder.appending(component: $0) }, destination: destinationFolder, services: services)
        do {
            _ = try await engine.perform(job)
            Issue.record("the move was expected to crash")
        } catch {}
        return (sourceFolder, destinationFolder)
    }
}

extension AppE2E {
    /// Recovery at relaunch (OPS-G010): the launch scan, one "Interrupted Operations" sheet
    /// (ExplorerDialogsUI's `RecoverySheet`), its decisions, Decide Later, the background launch
    /// and journals of a volume that mounts.
    @Suite(.timeLimit(.minutes(2))) struct RecoveryE2ETests {
        /// Records the sheets instead of showing them and answers them with `answer`; with
        /// ``holdsAnswers`` the sheet stays open until ``release()``.
        final class SheetRecorder {
            var sheets: [(report: RecoveryReport, window: WindowModel?)] = []
            var answer: (RecoveryReport) -> [UUID: RecoveryAction] = { _ in [:] }
            var holdsAnswers = false
            private var held: [CheckedContinuation<Void, Never>] = []

            func present(_ report: RecoveryReport, on window: WindowModel?) async -> [UUID: RecoveryAction] {
                sheets.append((report, window))
                if holdsAnswers { await withCheckedContinuation { held.append($0) } }
                return answer(report)
            }

            /// Answers the sheets that are held open.
            func release() {
                holdsAnswers = false
                let waiting = held
                held.removeAll()
                for continuation in waiting { continuation.resume() }
            }
        }

        /// The fixture's coordinator, active, with recorded sheets.
        func coordinator(_ fixture: AppTestFixture, recorder: SheetRecorder) throws -> OperationRecoveryCoordinator {
            let coordinator = try #require(fixture.environment.recovery, "the live engine has recovery")
            coordinator.isApplicationActive = { true }
            coordinator.presentRecovery = { report, window in await recorder.present(report, on: window) }
            return coordinator
        }

        @Test func anInterruptedMoveIsOfferedInOneSheetAndCanBeUndone() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (source, destination) = try await fixture.crashedMove(["a.txt", "b.txt", "c.txt"], crashName: "c.txt")
            #expect(fixture.namesOnDisk(in: destination) == ["a.txt", "b.txt"], "two items moved before the crash")
            // A file that looks like a MacExplorer temp but is in no journal is never deleted.
            let foreign = destination.appending(component: ".mx-ABCDEFGH-ABCDEF.tmp")
            try Data("someone else's".utf8).write(to: foreign)
            let window = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            recorder.answer = { report in Dictionary(uniqueKeysWithValues: report.interrupted.map { ($0.id, RecoveryAction.undoMove) }) }
            let coordinator = try coordinator(fixture, recorder: recorder)
            let report = await coordinator.runAtLaunch()
            #expect(report.interrupted.count == 1)
            #expect(FileManager.default.fileExists(atPath: foreign.path), "foreign temps stay")
            #expect(recorder.sheets.count == 1, "one sheet")
            let (shown, anchor) = try #require(recorder.sheets.first)
            #expect(anchor === window, "on the frontmost window")
            let operation = try #require(shown.interrupted.first)
            #expect(operation.kind == .move)
            #expect(operation.actions == [.finishMove, .undoMove, .decideLater])
            let english = LocalizationOverride.withLanguage("en") { (RecoveryReport.title, operation.summaryLine) }
            #expect(english.0 == "Interrupted Operations")
            #expect(english.1.contains("2 moved, 1 still in “S”"))
            #expect(LocalizationOverride.withLanguage("de") { RecoveryReport.title } == "Unterbrochene Vorgänge")
            #expect(coordinator.carriedOut.map(\.action) == [.undoMove])
            #expect(!coordinator.isPresenting, "the sheet is answered")
            #expect(fixture.namesOnDisk(in: source) == ["a.txt", "b.txt", "c.txt"], "the move is undone")
            #expect(fixture.namesOnDisk(in: destination).isEmpty)
            #expect(await coordinator.runAtLaunch().interrupted.isEmpty, "the journal is gone")
            #expect(recorder.sheets.count == 1)
        }

        @Test func finishMoveCompletesTheMove() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (source, destination) = try await fixture.crashedMove(["a.txt", "b.txt", "c.txt"], crashName: "c.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            recorder.answer = { report in Dictionary(uniqueKeysWithValues: report.interrupted.map { ($0.id, RecoveryAction.finishMove) }) }
            let coordinator = try coordinator(fixture, recorder: recorder)
            await coordinator.runAtLaunch()
            #expect(fixture.namesOnDisk(in: destination) == ["a.txt", "b.txt"])
            #expect(fixture.namesOnDisk(in: source) == ["c.txt"], "the item that never moved stays")
            #expect(coordinator.carriedOut.map(\.action) == [.finishMove])
        }

        /// [Close] (or Decide Later) keeps the journal: the next launch asks again.
        @Test func decideLaterKeepsTheJournalForTheNextLaunch() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try await fixture.crashedMove(["a.txt", "b.txt"], crashName: "b.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            let coordinator = try coordinator(fixture, recorder: recorder)
            await coordinator.runAtLaunch()
            #expect(recorder.sheets.count == 1)
            #expect(coordinator.carriedOut.isEmpty, "nothing was decided")
            recorder.answer = { report in Dictionary(uniqueKeysWithValues: report.interrupted.map { ($0.id, RecoveryAction.decideLater) }) }
            #expect(await coordinator.runAtLaunch().interrupted.count == 1, "asked again")
            #expect(recorder.sheets.count == 2)
            #expect(coordinator.carriedOut.isEmpty, "Decide Later does nothing")
            #expect(await coordinator.runAtLaunch().interrupted.count == 1, "and again")
        }

        /// Launched in the background: a notification first, the sheet once the app is active.
        @Test func aBackgroundLaunchNotifiesFirst() async throws {
            let notifier = RecordingDeviceNotifier()
            let fixture = try await AppTestFixture.make { $0.deviceNotifier = notifier }
            defer { fixture.tearDown() }
            _ = try await fixture.crashedMove(["a.txt", "b.txt"], crashName: "b.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            let coordinator = try coordinator(fixture, recorder: recorder)
            coordinator.isApplicationActive = { false }
            await coordinator.runAtLaunch()
            #expect(recorder.sheets.isEmpty)
            let notification = try #require(notifier.posted.first)
            #expect(notification.id == OperationRecoveryCoordinator.notificationID)
            #expect(notification.title == RecoveryReport.title)
            coordinator.isApplicationActive = { true }
            await coordinator.applicationBecameActive()
            #expect(recorder.sheets.count == 1)
            #expect(recorder.sheets.first?.report.interrupted.count == 1)
        }

        /// A journal is processed when its volume mounts (`didMountNotification` → the model's
        /// volume event); a second mount while the sheet is open adds nothing twice.
        @Test func aMountedVolumeOffersItsJournals() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, destination) = try await fixture.crashedMove(["a.txt", "b.txt"], crashName: "b.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            recorder.holdsAnswers = true
            let coordinator = try coordinator(fixture, recorder: recorder)
            coordinator.start()
            defer { coordinator.stop() }
            let uuid = try #require(try destination.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
            let volume = VolumeRecord(id: VolumeID(rawValue: "TEST-DATA"), mountPoint: URL(fileURLWithPath: "/", isDirectory: true), name: "Data",
                                      fileSystemType: "apfs", uuid: uuid, kind: .internalDisk, isInternal: true)
            fixture.app.handle(.mounted(volume))
            try await eventuallyOnMain(timeout: .seconds(5), "the journal is offered") { recorder.sheets.count == 1 }
            #expect(coordinator.isPresenting)
            fixture.app.handle(.mounted(volume))
            try await eventuallyOnMain(timeout: .seconds(5), "the second mount is processed") { coordinator.reports.count == 2 }
            recorder.release()
            try await eventuallyOnMain(timeout: .seconds(5), "the sheet is answered") { !coordinator.isPresenting }
            await settle(200)
            #expect(recorder.sheets.count == 1, "the open sheet already had the journal")
            #expect(recorder.sheets.first?.report.interrupted.count == 1)
        }

        /// The sheet is ExplorerDialogsUI's: one group per job with that job's buttons; its
        /// decisions are what the coordinator carries out.
        @Test func theDialogsSheetDecidesWhatIsCarriedOut() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (source, _) = try await fixture.crashedMove(["a.txt", "b.txt", "c.txt"], crashName: "c.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let recorder = SheetRecorder()
            var sheets: [RecoverySheet] = []
            recorder.answer = { report in
                let sheet = RecoverySheet(report: report)
                sheets.append(sheet)
                for operation in report.interrupted {
                    let buttons = sheet.actionButtons[operation.id] ?? [:]
                    #expect(Set(buttons.keys) == Set(operation.actions), "one button per action")
                    #expect(buttons[.undoMove]?.title == RecoveryAction.undoMove.title)
                    sheet.decide(.undoMove, for: operation.id)
                }
                return sheet.decisions
            }
            let coordinator = try coordinator(fixture, recorder: recorder)
            await coordinator.runAtLaunch()
            #expect(sheets.count == 1)
            #expect(fixture.namesOnDisk(in: source) == ["a.txt", "b.txt", "c.txt"], "Undo Move was carried out")
            for sheet in sheets { sheet.window.close() }
        }

        /// Without a dialog coordinator (the recording presenter of hosted tests) nothing is
        /// decided: the journal stays for the next launch.
        @Test func withoutTheDialogCoordinatorTheJournalWaits() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try await fixture.crashedMove(["a.txt", "b.txt"], crashName: "b.txt")
            _ = try await fixture.openWindow(at: fixture.home)
            let coordinator = try #require(fixture.environment.recovery)
            coordinator.isApplicationActive = { true }
            #expect(await coordinator.runAtLaunch().interrupted.count == 1)
            #expect(coordinator.carriedOut.isEmpty)
            #expect(await coordinator.runAtLaunch().interrupted.count == 1, "the journal waits")
        }

        /// OPS-G034: a crash ended an operation that had already skipped an item. At the next
        /// launch its end-of-operation summary appears in File Operations, rebuilt from the
        /// journal, before the journals are processed.
        @Test func theSummaryOfACrashedOperationIsRebuiltAtLaunch() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let destination = try fixture.folder("D")
            let locked = try fixture.file("S/locked.txt")
            let copied = try fixture.file("S/copied.txt")
            let journals = try fixture.operationServices.journals
            let id = UUID()
            let header = JournalHeader(operationID: id, kind: .copy, createdAt: Date(), destination: JournalLocation(path: destination.path),
                                       sources: [JournalLocation(path: locked.path), JournalLocation(path: copied.path)],
                                       sourceName: "S", destinationName: "D", itemCount: 2)
            let journal = try journals.create(header)
            var skipped = JournalEntry(.skipped)
            skipped.item = locked.path
            skipped.reason = "The item is locked."
            journal.append(skipped)
            journal.makeDurable()
            // No end record: the process "crashed" here.
            #expect(journals.journal(for: id)?.endStatus == nil)
            _ = try await fixture.openWindow(at: fixture.home)
            let coordinator = try #require(fixture.environment.recovery)
            coordinator.isApplicationActive = { true }
            coordinator.presentRecovery = { report, _ in
                Dictionary(uniqueKeysWithValues: report.interrupted.map { ($0.id, RecoveryAction.decideLater) })
            }
            await coordinator.runAtLaunch()
            #expect(coordinator.recoveredSummaryCount == 1, "one summary is rebuilt")
            let model = try harness.coordinator.fileOperations.operationsWindow.model
            let recovered = try #require(model.recoveredSummaries[id], "File Operations shows the crashed operation's summary")
            #expect(recovered.summary.entries.map(\.name) == ["locked.txt"])
            #expect(recovered.summary.entries.first?.reason == "The item is locked.")
            #expect(harness.presenter.calls.contains(.orderFront(makeKey: false)), "File Operations comes forward without taking the focus")
        }

        /// OPS-G012: a cancelled copy offers [Resume] in File Operations; Resume copies what is
        /// missing from the cancelled copy's journal.
        @Test func aCancelledCopyResumesFromFileOperations() async throws {
            let hooks = IOHooks()
            let gate = OperationGate()
            let harness = try await DialogHarness.make(hooks: hooks) { configuration in
                configuration.decorateOperations = { engine in CancelSignallingRunner(base: engine) { gate.open() } }
            }
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let first = try fixture.file("Documents/one.txt", contents: "one")
            let second = try fixture.file("Documents/two.txt", contents: "two")
            let destination = try fixture.folder("Backup")
            hooks.before(.openSource, matching: "one.txt") { _ in gate.wait() }
            let job = TransferJob(mode: .copy, sources: [first, second], destination: destination, services: try fixture.operationServices)
            let id = await fixture.app.operations.submit(job: job, origin: .none, destination: destination, itemCount: 2)
            try await eventuallyOnMain(timeout: .seconds(5), "the copy reached the gate") { gate.isWaiting }
            fixture.app.operations.cancel(id)
            try await fixture.waitForOperations()
            let state = try #require(fixture.app.operations.job(id))
            #expect(state.progress.phase == .cancelled)
            #expect(!fixture.namesOnDisk(in: destination).contains("two.txt"), "the cancelled copy stopped before the second file")
            let model = try harness.coordinator.fileOperations.operationsWindow.model
            #expect(model.canResumeCopy(state), "a cancelled copy offers [Resume]")
            await model.resumeCopy(id)
            try await fixture.waitForNames(["one.txt", "two.txt"], in: destination)
            try await fixture.waitForOperations()
            #expect(try String(contentsOf: destination.appending(component: "two.txt"), encoding: .utf8) == "two")
            #expect(fixture.environment.recovery?.carriedOut.last?.action == .resumeCopy)
            try await eventuallyOnMain(timeout: .seconds(5), "the resumed copy replaces the cancelled journal") {
                (try? fixture.operationServices.journals.journal(for: id)) == nil
            }
        }
    }

    /// Sleep prevention and quit protection (OPS-049) with a real running job.
    @Suite(.timeLimit(.minutes(2))) struct QuitProtectionE2ETests {
        /// Starts a copy of two files that waits at the gate on the first and returns its
        /// identity; the second file always has a checkpoint before it (a cancellation that
        /// arrived while the job waited ends it as cancelled).
        func startHeldCopy(_ fixture: AppTestFixture, hooks: IOHooks, gate: OperationGate) async throws -> UUID {
            let source = try fixture.file("Documents/big.txt", contents: String(repeating: "x", count: 4096))
            let second = try fixture.file("Documents/second.txt", contents: String(repeating: "y", count: 4096))
            let destination = try fixture.folder("Backup")
            // Opening the source file (clones and plain copies both open it).
            hooks.before(.openSource, matching: "big.txt") { _ in gate.wait() }
            let job = TransferJob(mode: .copy, sources: [source, second], destination: destination, services: try fixture.operationServices)
            let id = await fixture.app.operations.submit(job: job, origin: .none, destination: destination, itemCount: 2)
            try await eventuallyOnMain(timeout: .seconds(5), "the copy reached the gate") { gate.isWaiting }
            return id
        }

        @Test func aRunningJobKeepsTheMacAwake() async throws {
            let hooks = IOHooks()
            let gate = OperationGate()
            let fixture = try await AppTestFixture.make(hooks: hooks)
            defer { fixture.tearDown() }
            let guardian = fixture.environment.operationActivity
            #expect(!guardian.isHoldingActivity)
            #expect(OperationActivityGuard.options.contains(.idleSystemSleepDisabled))
            #expect(OperationActivityGuard.options.contains(.automaticTerminationDisabled))
            var finished = 0
            guardian.onAllJobsFinished = { finished += 1 }
            _ = try await startHeldCopy(fixture, hooks: hooks, gate: gate)
            try await eventuallyOnMain(timeout: .seconds(5), "the activity is held") { guardian.isHoldingActivity }
            gate.open()
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "the activity is released") { !guardian.isHoldingActivity }
            #expect(finished == 1)
        }

        /// OPS-049: Quit Anyway cancels the jobs cleanly: the running copy ends as cancelled with
        /// its journal's end status `cancelled`, so the next launch offers no recovery. The copy
        /// waits at a gate that opens only after the engine received Quit Anyway's cancellation,
        /// so it can never finish first.
        @Test func quitAnywayCancelsCleanlyAndTheNextLaunchShowsNoRecovery() async throws {
            let hooks = IOHooks()
            let gate = OperationGate()
            let fixture = try await AppTestFixture.make(hooks: hooks) { configuration in
                configuration.decorateOperations = { engine in CancelSignallingRunner(base: engine) { gate.open() } }
            }
            defer { fixture.tearDown() }
            let id = try await startHeldCopy(fixture, hooks: hooks, gate: gate)
            var questions: [AlertRequest] = []
            fixture.environment.alertOverride = { request, _ in
                questions.append(request)
                return AlertResponse(buttonID: QuitProtection.quitButtonID)
            }
            var replies: [Bool] = []
            #expect(QuitProtection.terminateReply(for: fixture.environment) { replies.append($0) } == .terminateLater)
            try await eventuallyOnMain(timeout: .seconds(10), "the app may quit") { replies == [true] }
            #expect(questions.count == 1)
            #expect(!fixture.app.operations.hasActiveJobs, "Quit Anyway waited for the cancelled job")
            #expect(fixture.app.operations.job(id)?.progress.phase == .cancelled, "the job was cancelled, not completed")
            #expect(!FileManager.default.fileExists(atPath: fixture.home.appending(path: "Backup/second.txt").path), "the copy stopped")
            let journals = try fixture.operationServices.journals
            let journal = try #require(journals.journal(for: id), "the cancelled copy keeps its journal")
            #expect(journal.endStatus == .cancelled, "the journal ends as cancelled")
            for url in journals.journalURLs() {
                #expect(journals.read(url)?.endStatus == .cancelled, "every journal ends as cancelled")
            }
            let recovery = OperationRecovery(services: try fixture.operationServices)
            #expect(await recovery.scan().interrupted.isEmpty, "no recovery sheet at the next launch")
        }

        /// Closing every browser window never stops a running job; without windows and with
        /// `general.keepRunningWithoutWindows` off the app quits only after the job.
        @Test func closingAllWindowsKeepsTheJobRunning() async throws {
            let hooks = IOHooks()
            let gate = OperationGate()
            let fixture = try await AppTestFixture.make(hooks: hooks)
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.generalKeepRunningWithoutWindows, false)
            _ = try await fixture.openWindow(at: fixture.home)
            let id = try await startHeldCopy(fixture, hooks: hooks, gate: gate)
            for window in fixture.app.windows { fixture.app.closeWindow(window) }
            #expect(fixture.app.windows.isEmpty)
            #expect(!AppDelegate.terminatesWithoutWindows(fixture.environment), "the app keeps running for the job")
            #expect(fixture.app.operations.job(id)?.isFinished == false)
            gate.open()
            try await fixture.waitForOperations()
            #expect(fixture.app.operations.job(id)?.failure == nil)
            #expect(FileManager.default.fileExists(atPath: fixture.home.appending(path: "Backup/big.txt").path), "the copy finished")
            #expect(AppDelegate.terminatesWithoutWindows(fixture.environment), "now it may quit")
        }
    }
}
