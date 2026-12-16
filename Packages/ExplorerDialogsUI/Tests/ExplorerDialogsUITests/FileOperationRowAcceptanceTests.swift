import AppKit
import Darwin
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The progress rows of the File Operations window: the source and destination names are links
/// that open new tabs (OPS-041), an error the job waits on is shown inside its row with the
/// warning glyph, the text and Skip / Try Again (A11Y-G012), and items that could not be
/// uploaded after a copy turn the row orange with a Show List (OPS-G025).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FileOperationRowAcceptanceTests {
    private func dialogs(_ fixture: DialogFixture) -> FileOperationDialogs {
        FileOperationDialogs(center: fixture.center, environment: fixture.environment, host: fixture.host, placement: DialogPlacementResolver(),
                             windowPresenter: RecordingWindowPresenter())
    }

    private func row(_ controller: FileOperationsWindowController, _ id: UUID) async throws -> FileOperationRowView {
        controller.update()
        try await eventuallyOnMain { controller.rowViews[id] != nil }
        controller.update()
        guard let view = controller.rowViews[id] else { throw FixtureError.missingView }
        return view
    }

    /// The links of a headline label, by linked text.
    private func links(of label: LinkLabel) -> [String: URL] {
        guard let storage = label.textStorage else { return [:] }
        var links: [String: URL] = [:]
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let url = value as? URL { links[(storage.string as NSString).substring(with: range)] = url }
        }
        return links
    }

    // MARK: OPS-G025

    /// A finished copy into iCloud Drive whose item is waiting to upload.
    private func copyIntoICloud(_ fixture: DialogFixture) async throws -> (UUID, URL) {
        let cloud = fixture.url("Library/Mobile Documents/com~apple~CloudDocs")
        fixture.fakes.fileSystem.addFolder(cloud.path(percentEncoded: false))
        fixture.fakes.cloud.setProvider("iCloud Drive", forFolder: cloud.path(percentEncoded: false))
        let id = try await fixture.submit(progress(destination: "iCloud Drive", items: 1), destination: cloud)
        let copied = cloud.appending(component: "Report.pdf")
        try await fixture.finish(id, outcome: OperationOutcome(createdItems: [copied]))
        try await eventuallyOnMain("the upload is followed") { fixture.center.job(id)?.cloudStatus == .waitingToUpload(provider: "iCloud Drive") }
        return (id, copied)
    }

    @Test func itemsThatCouldNotBeUploadedTurnTheRowOrangeWithAShowList() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = dialogs(fixture)
        let (id, copied) = try await copyIntoICloud(fixture)
        let failure = CloudUploadFailure(url: copied, message: "Your iCloud storage is full.", isQuotaExceeded: true)
        try await inLanguage("en") {
            let waiting = try await row(dialogs.operationsWindow, id)
            #expect(waiting.progressBar.tint == .neutral, "waiting to upload is not an error")
            fixture.fakes.cloud.send(.failed(job: id, failures: [failure]))
            try await eventuallyOnMain("the upload failed") { fixture.center.job(id)?.needsAttention == true }
            let view = try await row(dialogs.operationsWindow, id)
            #expect(view.row.tint == .uploadFailed)
            #expect(view.progressBar.tint == .uploadFailed)
            #expect(OperationProgressBar.color(for: view.progressBar.tint) == .systemOrange, "the row turns orange")
            #expect(view.statusLabel.stringValue == "1 item couldn’t be uploaded")
            let summary = try #require(view.summaryView, "the row keeps a summary with the items")
            #expect(summary.titleLabel.stringValue == "1 item couldn’t be uploaded")
            #expect(!summary.listButton.isHidden)
            #expect(summary.listButton.title == "Show List")
            #expect(!summary.isTableVisible, "the list waits behind Show List")
            summary.listButton.performClick(nil)
            #expect(summary.isTableVisible)
            #expect(summary.listButton.title == "Hide List")
            #expect(summary.summary.entries.map(\.name) == ["Report.pdf"])
            #expect(summary.summary.entries.map(\.reason) == ["Your iCloud storage is full."], "the provider's message is the reason")
            #expect(summary.tableView.numberOfRows == 1)
            summary.listButton.performClick(nil)
            #expect(!summary.isTableVisible)
            #expect(!view.dismissButton.isHidden, "the row can be closed")
        }
        await inLanguage("de") {
            dialogs.operationsWindow.update()
            let summary = OperationSummary(state: fixture.center.job(id)!)
            #expect(summary?.title == "1 Objekt konnte nicht hochgeladen werden")
            #expect(FileOperationRow(state: fixture.center.job(id)!, formatter: fixture.environment.formatter).statusText
                == "1 Objekt konnte nicht hochgeladen werden")
            let view = OperationSummaryView(summary: summary!, canShowItems: false)
            #expect(view.listButton.title == "Liste anzeigen")
            view.toggleList()
            #expect(view.listButton.title == "Liste ausblenden")
        }
    }

    @Test func aFailedJobStaysRedAndAFinishedUploadIsNeutral() async throws {
        let fixture = try await DialogFixture.make()
        let failed = OperationJobState(id: UUID(), progress: progress(phase: .failed), failure: OperationFailure(error: ExplorerError(.writeFailed)),
                                       origin: .none, isWaitingForUser: false, providerRenames: [], submittedAt: 0)
        #expect(FileOperationRow(state: failed, formatter: fixture.environment.formatter).tint == .attention)
        let uploaded = OperationJobState(id: UUID(), progress: progress(phase: .finished), outcome: OperationOutcome(), origin: .none,
                                         isWaitingForUser: false, cloudStatus: .waitingToUpload(provider: "iCloud Drive"), providerRenames: [],
                                         submittedAt: 0)
        #expect(FileOperationRow(state: uploaded, formatter: fixture.environment.formatter).tint == .neutral)
        var upload = uploaded
        upload.cloudStatus = .uploadFailed(count: 2, provider: "iCloud Drive")
        upload.uploadFailures = [CloudUploadFailure(url: URL(filePath: "/tmp/a.txt"), message: "Quota", isQuotaExceeded: true),
                                 CloudUploadFailure(url: URL(filePath: "/tmp/b.txt"), message: "Quota", isQuotaExceeded: true)]
        #expect(FileOperationRow(state: upload, formatter: fixture.environment.formatter).tint == .uploadFailed)
        let summary = try #require(OperationSummary(state: upload))
        #expect(summary.uploadFailureCount == 2)
        #expect(summary.listsUploadFailuresOnly)
    }

    // MARK: OPS-041

    @Test func sourceAndDestinationNamesAreLinksThatOpenNewTabs() async throws {
        let fixture = try await DialogFixture.make()
        fixture.installNavigation()
        let documents = fixture.url("Documents")
        let downloads = fixture.url("Downloads")
        fixture.environment.sourceFolderOfJob = { _ in documents }
        let dialogs = dialogs(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(items: 3), destination: downloads)
            let view = try await row(dialogs.operationsWindow, id)
            let links = links(of: view.headlineLabel)
            #expect(links["Documents"]?.dialogPath == documents.dialogPath, "the source name is a link")
            #expect(links["Downloads"]?.dialogPath == downloads.dialogPath, "the destination name is a link")
            let label = view.headlineLabel
            for name in ["Documents", "Downloads"] {
                let link = try #require(links[name])
                #expect(label.delegate?.textView?(label, clickedOnLink: link, at: 0) == true)
            }
            #expect(fixture.openedFolders.map(\.dialogPath) == [documents.dialogPath, downloads.dialogPath], "each link opens its folder in a new tab")
        }
    }

    @Test func theSourceFolderComesFromTheTabTheJobStartedIn() async throws {
        let fixture = try await DialogFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let id = await fixture.center.submit(job: ScriptedJob(kind: .copy, initialProgress: progress(items: 2)),
                                             origin: OperationOrigin(windowID: window.id, tabID: tab.id), destination: fixture.url("Downloads"),
                                             itemCount: 2)
        try await eventuallyOnMain { fixture.center.job(id) != nil }
        let state = try #require(fixture.center.job(id))
        #expect(DialogEnvironment.sourceFolder(of: state, app: fixture.app)?.dialogPath == fixture.url("Documents").dialogPath)
        let other = await fixture.center.submit(job: ScriptedJob(kind: .copy, initialProgress: progress(source: "Pictures", items: 2)),
                                                origin: OperationOrigin(windowID: window.id, tabID: tab.id), destination: nil, itemCount: 2)
        try await eventuallyOnMain { fixture.center.job(other) != nil }
        let otherState = try #require(fixture.center.job(other))
        #expect(DialogEnvironment.sourceFolder(of: otherState, app: fixture.app) == nil, "a source name that is not the tab's folder gets no link")
    }

    // MARK: A11Y-G012

    static let item = URL(filePath: "/Users/alex/Documents/report.docx")

    static var readFailed: OperationFailure {
        OperationFailure(error: ExplorerError(.readFailed, url: item, domain: NSPOSIXErrorDomain, code: Int(EIO), posixCode: EIO),
                         item: item, context: FailureContext(phase: .sourceDataRead, role: .source, volumeName: "IMG", attempts: 1, failureOffset: 4_096))
    }

    @Test func anErrorIsShownInItsRowWithGlyphTextAndSkipAndTryAgain() async throws {
        let fixture = try await DialogFixture.make()
        let dialogs = dialogs(fixture)
        try await inLanguage("en") {
            let id = try await fixture.submit(progress(items: 5, done: 1))
            let job = try #require(fixture.center.job(id)?.progress)
            let failure = Self.readFailed
            let task = Task { await dialogs.recover(from: failure, job: job, anchor: DialogAnchor(jobID: id)) }
            _ = try await fixture.waitForPresentation()
            let dialog = try #require(dialogs.openErrorDialogs[id])
            let view = try await row(dialogs.operationsWindow, id)
            #expect(!view.errorRow.isHidden, "the row shows the error while the job waits")
            let expectedText = dialog.presentation.title ?? dialog.presentation.message
            #expect(view.errorLabel.stringValue == expectedText)
            #expect(view.errorLabel.accessibilityLabel()?.contains(expectedText) == true)
            let offered = [RecoveryButton.skip, .tryAgain].filter(dialog.presentation.buttons.contains).map(\.rawValue)
            #expect(!offered.isEmpty)
            #expect(Set(view.errorButtons.keys) == Set(offered), "the row offers the sheet's Skip / Try Again")
            #expect(view.errorButtons["skip"]?.title == "Skip")
            #expect(fixture.announcements.contains { $0.1 == .high }, "the error is announced at high priority")
            view.errorButtons["skip"]?.performClick(nil)
            let decision = await task.value
            #expect(decision.recovery == .skip, "the row's Skip answers the job's error sheet")
            dialogs.operationsWindow.update()
            #expect(view.errorRow.isHidden, "the error disappears once it is answered")
            #expect(dialogs.operationsWindow.model.pendingErrors.isEmpty)
        }
    }

    @Test func theRowErrorUsesTheMessageForAlertStyleErrors() async throws {
        let fixture = try await DialogFixture.make()
        let failure = OperationFailure(error: ExplorerError(.underlying, url: Self.item, domain: NSPOSIXErrorDomain, code: Int(ENOTSUP),
                                                            posixCode: ENOTSUP, underlyingDescription: "Operation not supported"),
                                       item: Self.item, context: FailureContext(phase: .destinationWrite, operation: .copy))
        let dialog = OperationErrorDialog(failure: failure, job: progress(items: 2), environment: fixture.environment)
        #expect(dialog.rowError.text == (dialog.presentation.title ?? dialog.presentation.message))
        #expect(!dialog.rowError.text.isEmpty)
    }
}
