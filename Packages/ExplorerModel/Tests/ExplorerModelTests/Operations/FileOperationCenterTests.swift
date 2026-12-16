import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

nonisolated func undoRecord(_ kind: FileOperationKind, from: String, to: String, volume: String? = nil) -> UndoRecord {
    UndoRecord(kind: kind, items: [UndoRecord.Item(before: .path(.init(path: from, volumeUUID: volume)), after: .path(.init(path: to, volumeUUID: volume)))],
               date: Date(timeIntervalSinceReferenceDate: 800_000_000))
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct FileOperationCenterTests {
    @Test func submittedJobsAppearAndFinish() async throws {
        let fixture = try await ModelFixture.make()
        let center = fixture.app.operations
        let id = try #require(await center.submit(.copy(sources: [fixture.url("Documents/a.txt")], destination: fixture.url("Downloads"))))
        try await eventuallyOnMain { center.job(id) != nil }
        #expect(center.hasActiveJobs)
        fixture.fakes.runner.report(id, completedItems: 0, totalItems: 1)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [fixture.url("Downloads/a.txt")]))
        let state = await center.completion(of: id)
        #expect(state?.isFinished == true)
        #expect(!center.hasActiveJobs)
        center.forgetFinishedJobs()
        #expect(center.jobs.isEmpty)
    }

    @Test func controlsReachTheEngine() async throws {
        let fixture = try await ModelFixture.make()
        let center = fixture.app.operations
        let id = try #require(await center.submit(.newFolder(in: fixture.url("Documents"), name: nil)))
        center.pause(id)
        center.resume(id)
        center.cancel(id)
        center.startNow(id)
        center.cancelAll()
        try await eventuallyOnMain { fixture.fakes.runner.controlCalls.count == 5 }
        #expect(fixture.fakes.runner.controlCalls.map(\.0) == ["pause", "resume", "cancel", "startNow", "cancelAll"])
    }

    // MARK: OPS-G012, partial-copy badges

    /// A copy that ends (here a resumed one) drops the cached partial-copy answers and redraws
    /// the folders it wrote on every tab, so the "Partial copy" badge goes at once instead of
    /// after the cache expired and the view scrolled.
    @Test func aCopyThatEndsRefreshesThePartialCopyBadges() async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.fileSystem.addFolder(fixture.home + "/Downloads/Backup")
        let window = try await fixture.openWindow(at: "Downloads")
        let browser = RecordingBrowserViewController()
        window.activeTab?.browserView = browser
        let marker = PartialCopyMarker(.macExplorer(UUID()))
        let facts = fixture.app.itemFacts
        facts.partialCopyProbe = { _ in marker.state }
        await facts.prepare([folder])
        #expect(facts.partialCopyBadge(of: folder) != nil)
        // The copy completes the folder; the answer is cached until the job ends.
        marker.state = .complete
        #expect(facts.partialCopyBadge(of: folder) != nil, "cached")
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/Backup")], destination: fixture.url("Downloads"))))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [folder.url]))
        _ = await fixture.app.operations.completion(of: id)
        #expect(browser.invalidatedItems.contains(folder.id))
        await facts.prepare([folder])
        #expect(facts.partialCopyBadge(of: folder) == nil)
    }

    // MARK: OPS-011, undo registration

    @Test func resultsAreSelectedInTheOriginatingTabAndUndoIsRegistered() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        let origin = OperationOrigin(windowID: window.id, tabID: tab.id)
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/a.txt")], destination: fixture.url("Downloads")),
                                                                  origin: origin))
        let created = fixture.url("Downloads/a.txt")
        fixture.fileSystem.addFile(created.path(percentEncoded: false))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [created], undo: undoRecord(.copy, from: "/x", to: created.path)))
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.app.undo.undoStack.count == 1)
        #expect(tab.selection.pendingSelection == [ItemID(url: created)])
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [created]), in: fixture.home + "/Downloads")
        try await eventuallyOnMain { tab.selection.selectedIDs == [ItemID(url: created)] }
    }

    @Test func buildFailuresAreReported() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.jobs.setBuildError(ExplorerError(.unsupported))
        #expect(await fixture.app.operations.submit(.newFolder(in: fixture.url("Documents"), name: nil)) == nil)
        #expect(fixture.fakes.sounds.sounds == ["beep"])
    }

    // MARK: Delete confirmations (OPS-076, OPS-077)

    @Test func deleteAsksOnceAndCancelKeepsEverything() async throws {
        let fixture = try await ModelFixture.make()
        let items = [fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt")]
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        #expect(await fixture.app.operations.deletePermanently(items) == nil)
        #expect(fixture.dialogs.callNames == ["confirmDelete"])
        #expect(fixture.fakes.runner.submittedJobs.isEmpty)
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: true)
        #expect(await fixture.app.operations.deletePermanently(items) != nil)
        #expect(await fixture.app.operations.moveToTrash(items) != nil)
        #expect(fixture.dialogs.callNames == ["confirmDelete", "confirmDelete"])
    }

    @Test func dontAskAgainTurnsTheTrashConfirmationOff() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.filesConfirmTrash.name: .bool(true)])
        fixture.fakes.jobs.setDeleteConfirmation(DeleteConfirmation(kind: .moveToTrash, names: ["a.txt"]))
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: true, suppressesFutureConfirmations: true)
        _ = await fixture.app.operations.moveToTrash([fixture.url("Documents/a.txt")])
        try await eventuallyOnMain { fixture.app.settings[AppSettings.Keys.filesConfirmTrash] == false }
    }

    // MARK: OPS-082

    @Test func trashSoundsPlayOncePerOperationWhenEnabled() async throws {
        let fixture = try await ModelFixture.make()
        let id = try #require(await fixture.app.operations.moveToTrash([fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt")]))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(affectedItems: [fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt")]))
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.fakes.sounds.sounds == ["moveToTrash"])
        try await fixture.set(false, for: AppSettings.Keys.generalSoundsTrash)
        let second = try #require(await fixture.app.operations.moveToTrash([fixture.url("Documents/c.txt")]))
        fixture.fakes.runner.finish(second, outcome: OperationOutcome(affectedItems: [fixture.url("Documents/c.txt")]))
        _ = await fixture.app.operations.completion(of: second)
        #expect(fixture.fakes.sounds.sounds == ["moveToTrash"])
    }

    @Test func emptyTrashConfirmsAndPlaysItsSound() async throws {
        let fixture = try await ModelFixture.make()
        let id = try #require(await fixture.app.operations.emptyTrash(itemCount: 12))
        #expect(fixture.dialogs.callNames == ["confirmDelete"])
        fixture.fakes.runner.finish(id, outcome: OperationOutcome())
        _ = await fixture.app.operations.completion(of: id)
        #expect(fixture.fakes.sounds.sounds == ["emptyTrash"])
    }

    // MARK: OPS-050

    @Test func longJobsNotifyOnlyWhileInactive() async throws {
        let fixture = try await ModelFixture.make()
        fixture.app.applicationDidResignActive()
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt"),
                                                                                    fixture.url("Documents/c.txt")], destination: fixture.url("Downloads"))))
        fixture.scheduler.advance(by: 11)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: (1...3).map { fixture.url("Downloads/\($0).txt") }))
        _ = await fixture.app.operations.completion(of: id)
        try await eventuallyOnMain { fixture.notifications.posted.count == 1 }
        let notification = fixture.notifications.posted[0]
        guard case .showFolder(let folder) = notification.action else {
            Issue.record("expected Show Folder, got \(notification.action)")
            return
        }
        #expect(folder.modelPath == fixture.url("Downloads").modelPath)
        #expect(notification.body.contains("3"))

        fixture.app.applicationDidBecomeActive()
        let short = try #require(await fixture.app.operations.submit(.newFolder(in: fixture.url("Documents"), name: nil)))
        fixture.scheduler.advance(by: 20)
        fixture.fakes.runner.finish(short, outcome: OperationOutcome(createdItems: [fixture.url("Documents/New folder")]))
        _ = await fixture.app.operations.completion(of: short)
        fixture.app.applicationDidResignActive()
        let quick = try #require(await fixture.app.operations.submit(.newFolder(in: fixture.url("Documents"), name: nil)))
        fixture.scheduler.advance(by: 2)
        fixture.fakes.runner.finish(quick, outcome: OperationOutcome(createdItems: [fixture.url("Documents/New folder 2")]))
        _ = await fixture.app.operations.completion(of: quick)
        await fixture.settle()
        #expect(fixture.notifications.posted.count == 1)
    }

    @Test func notificationTextsInBothLanguages() {
        var state = OperationJobState(id: UUID(), progress: OperationProgress(kind: .copy, destinationName: "B", totalItems: 3,
                                                                              startedAt: Date(timeIntervalSinceReferenceDate: 0)),
                                      origin: .none, isWaitingForUser: false, providerRenames: [], submittedAt: 0)
        state.outcome = OperationOutcome(createdItems: [URL(filePath: "/B/1"), URL(filePath: "/B/2"), URL(filePath: "/B/3")])
        LocalizationOverride.withLanguage("en") {
            #expect(OperationAnnouncements.notificationText(for: state)?.body == "Copied 3 items to “B”")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(OperationAnnouncements.notificationText(for: state)?.body == "3 Objekte nach „B“ kopiert")
        }
        state.outcome = OperationOutcome(skippedItems: [URL(filePath: "/B/1"), URL(filePath: "/B/2")])
        LocalizationOverride.withLanguage("en") {
            #expect(OperationAnnouncements.notificationText(for: state)?.body == "2 items couldn’t be copied")
        }
    }

    // MARK: OPS-G024, OPS-G028

    @Test func copiesIntoCloudFoldersWaitForTheUpload() async throws {
        let fixture = try await ModelFixture.make()
        let cloud = fixture.home + "/Library/Mobile Documents/com~apple~CloudDocs"
        fixture.fileSystem.addFolder(cloud)
        fixture.fakes.cloud.setProvider("iCloud Drive", forFolder: cloud)
        let destination = URL(filePath: cloud, directoryHint: .isDirectory)
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/Report.pdf")], destination: destination)))
        let copied = destination.appending(component: "Report.pdf")
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [copied]))
        _ = await fixture.app.operations.completion(of: id)
        try await eventuallyOnMain { fixture.app.operations.job(id)?.cloudStatus == .waitingToUpload(provider: "iCloud Drive") }
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.app.operations.job(id)?.statusText == "Copied – waiting to upload to iCloud Drive")
        }
        #expect(fixture.fakes.cloud.watchedItems(of: id) == [copied])

        // OPS-G028: the provider renames the copy within 60 s.
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: cloud) == 1 }
        let renamed = destination.appending(component: "Report 2.pdf")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [renamed], removed: [copied]), in: cloud)
        try await eventuallyOnMain { fixture.app.operations.job(id)?.providerRenames.count == 1 }
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.app.operations.job(id)?.summaryLines.last
                == "iCloud Drive renamed “Report.pdf” to “Report 2.pdf” because an item with that name already exists.")
        }
        fixture.scheduler.advance(by: FileOperationCenter.providerRenameWindow + 1)
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: cloud) == 0 }

        fixture.fakes.cloud.send(.finished(job: id, allUploaded: true))
        try await eventuallyOnMain { fixture.app.operations.job(id)?.cloudStatus == nil }
    }

    @Test func pausedSyncIsReportedNeutrally() async throws {
        let fixture = try await ModelFixture.make()
        let cloud = fixture.home + "/Library/CloudStorage/OneDrive-Personal"
        fixture.fileSystem.addFolder(cloud)
        fixture.fakes.cloud.setProvider("OneDrive", forFolder: cloud, syncPaused: true)
        let destination = URL(filePath: cloud, directoryHint: .isDirectory)
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/a.txt")], destination: destination)))
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [destination.appending(component: "a.txt")]))
        try await eventuallyOnMain { fixture.app.operations.job(id)?.cloudStatus == .syncPaused(provider: "OneDrive") }
        LocalizationOverride.withLanguage("de") {
            #expect(fixture.app.operations.job(id)?.statusText == "Kopiert – Synchronisierung für OneDrive ist angehalten")
        }
        #expect(fixture.app.operations.job(id)?.failure == nil)
    }

    @Test func administratorOperationsSayTheyCannotBeUndone() {
        var state = OperationJobState(id: UUID(), progress: OperationProgress(kind: .copy, startedAt: Date()), origin: .none,
                                      isWaitingForUser: false, providerRenames: [], submittedAt: 0)
        state.outcome = OperationOutcome(notes: [.administratorRightsUsed])
        LocalizationOverride.withLanguage("en") {
            #expect(state.summaryLines.contains(UndoRecord.administratorRightsNotice))
            #expect(UndoRecord.administratorRightsNotice.contains("administrator rights"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(state.summaryLines.contains(UndoRecord.administratorRightsNotice))
            #expect(UndoRecord.administratorRightsNotice.contains("Administratorrechte"))
        }
    }
}

/// Upload errors after a copy into a cloud folder (OPS-G025).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct CloudUploadFailureTests {
    private func copyIntoICloud(_ fixture: ModelFixture) async throws -> (UUID, URL) {
        let cloud = fixture.home + "/Library/Mobile Documents/com~apple~CloudDocs"
        fixture.fileSystem.addFolder(cloud)
        fixture.fakes.cloud.setProvider("iCloud Drive", forFolder: cloud)
        let destination = URL(filePath: cloud, directoryHint: .isDirectory)
        let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/Report.pdf")], destination: destination)))
        let copied = destination.appending(component: "Report.pdf")
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [copied]))
        try await eventuallyOnMain { fixture.app.operations.job(id)?.cloudStatus == .waitingToUpload(provider: "iCloud Drive") }
        return (id, copied)
    }

    @Test func aQuotaErrorTurnsTheRowOrangeAndNotifiesWithManageStorageWhileInactive() async throws {
        let fixture = try await ModelFixture.make()
        let (id, copied) = try await copyIntoICloud(fixture)
        #expect(fixture.app.operations.job(id)?.needsAttention == false)
        fixture.app.applicationDidResignActive()
        let failure = CloudUploadFailure(url: copied, message: "Your iCloud storage is full.", isQuotaExceeded: true)
        fixture.fakes.cloud.send(.failed(job: id, failures: [failure]))
        try await eventuallyOnMain { fixture.app.operations.job(id)?.cloudStatus == .uploadFailed(count: 1, provider: "iCloud Drive") }
        let job = try #require(fixture.app.operations.job(id))
        #expect(job.needsAttention, "the row turns orange")
        #expect(job.uploadFailures == [failure], "the Show list")
        LocalizationOverride.withLanguage("en") {
            #expect(job.statusText == "1 item couldn’t be uploaded")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(job.statusText == "1 Objekt konnte nicht hochgeladen werden")
        }
        try await eventuallyOnMain { fixture.notifications.posted.count == 1 }
        let notification = try #require(fixture.notifications.posted.first)
        #expect(notification.id == id)
        #expect(notification.action == .showSummary(jobID: id))
        #expect(notification.linkActions.map(\.id) == ["manageStorage"])
        #expect(notification.linkActions.first?.url == FolderSyncState.iCloudStorageSettingsURL)
        #expect(notification.linkActions.first?.title == CloudUploadMonitor.manageStorageTitle)

        // The upload stays failed when monitoring ends.
        fixture.fakes.cloud.send(.finished(job: id, allUploaded: false))
        await fixture.settle()
        #expect(fixture.app.operations.job(id)?.needsAttention == true)
    }

    @Test func whileActiveTheRowAloneReportsTheError() async throws {
        let fixture = try await ModelFixture.make()
        let (id, copied) = try await copyIntoICloud(fixture)
        let failure = CloudUploadFailure(url: copied, message: "The server is unavailable.", isQuotaExceeded: false)
        fixture.fakes.cloud.send(.failed(job: id, failures: [failure]))
        try await eventuallyOnMain { fixture.app.operations.job(id)?.needsAttention == true }
        await fixture.settle()
        #expect(fixture.notifications.posted.isEmpty, "the app is active: no notification")
    }
}

/// The partial-copy state the fake probe answers (changed by the test).
nonisolated final class PartialCopyMarker: @unchecked Sendable {
    // @unchecked: the state is only touched under the lock.
    private let lock = NSLock()
    private var storedState: ItemFactsProvider.PartialCopyState

    init(_ state: ItemFactsProvider.PartialCopyState) {
        storedState = state
    }

    var state: ItemFactsProvider.PartialCopyState {
        get { lock.withLock { storedState } }
        set { lock.withLock { storedState = newValue } }
    }
}
