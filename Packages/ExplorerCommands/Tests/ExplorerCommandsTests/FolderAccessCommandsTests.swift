import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// DEV-162: the buttons of the "You don't currently have permission to access this folder" page,
/// Open as Administrator (Read-Only) and Get Access Permanently…, on a folder whose listing fails
/// with EACCES (fake). The administrator helper is a recording fake; the ACL entry itself is
/// written to a temporary folder the test owns, which needs no administrator rights.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct FolderAccessCommandsTests {
    /// Records the privileged requests and runs none of them.
    nonisolated final class RecordingPrivileged: PrivilegedExecuting, @unchecked Sendable {
        // @unchecked: every access goes through `lock`.
        private let lock = NSLock()
        private var recorded: [PrivilegedRequest] = []
        var requests: [PrivilegedRequest] { lock.withLock { recorded } }

        func execute(_ request: PrivilegedRequest) async throws -> String {
            lock.withLock { recorded.append(request) }
            return ""
        }
    }

    /// Records the folders shown read-only.
    final class RecordingAdministratorFolders: AdministratorFolderBrowsing {
        private(set) var shown: [(folder: URL, tab: UUID)] = []
        var error: ExplorerError?

        func showReadOnly(_ folder: URL, in tab: TabModel) async throws(ExplorerError) {
            if let error { throw error }
            shown.append((folder, tab.id))
        }
    }

    /// A window on `Private`, a folder that exists on disk but whose listing is refused.
    private func setup() async throws -> (CommandFixture, TabModel, URL) {
        let fixture = try await CommandFixture.make()
        try fixture.realFolder("Private")
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: fixture.folderURL("Private")), for: fixture.home + "/Private")
        let window = try await fixture.openWindow(at: "Private")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the access-denied page shows") {
            if case .accessDenied? = tab.placeholder { return true }
            return false
        }
        return (fixture, tab, fixture.folderURL("Private"))
    }

    @Test func bothButtonsActOnTheFolderOfTheAccessDeniedPage() async throws {
        let (fixture, tab, folder) = try await setup()
        #expect(FolderAccessCommands.deniedFolder(in: fixture.context())?.commandPath == folder.commandPath)
        #expect(FolderAccessCommands.deniedFolder(in: fixture.context(payload: .url(folder)))?.commandPath == folder.commandPath)
        // Without the helper and the read-only listing both are dimmed.
        #expect(!fixture.state(.fileOpenAsAdministrator).isEnabled)
        #expect(!fixture.state(.fileGetAccessPermanently).isEnabled)
        fixture.environment.privileged = RecordingPrivileged()
        fixture.environment.administratorFolders = RecordingAdministratorFolders()
        #expect(fixture.state(.fileOpenAsAdministrator).isEnabled)
        #expect(fixture.state(.fileGetAccessPermanently).isEnabled)
        #expect(fixture.state(.fileGetAccessPermanently, payload: .url(folder)).isEnabled, "the page passes its folder")
        LocalizationOverride.withLanguage("en") {
            #expect(CommandCatalog.title(of: .fileOpenAsAdministrator) == "Open as Administrator (Read-Only)")
            #expect(CommandCatalog.title(of: .fileGetAccessPermanently) == "Get Access Permanently…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .fileOpenAsAdministrator) == "Als Administrator öffnen (schreibgeschützt)")
            #expect(CommandCatalog.title(of: .fileGetAccessPermanently) == "Dauerhaft Zugriff erhalten\u{00A0}…")
        }
        // A folder that loads has no access-denied page.
        let other = try await fixture.openWindow(at: "Documents")
        #expect(fixture.state(.fileOpenAsAdministrator).isHidden && fixture.state(.fileGetAccessPermanently).isHidden)
        #expect(FolderAccessCommands.deniedFolder(in: fixture.context(other)) == nil)
        _ = tab
    }

    @Test func openAsAdministratorShowsTheFolderReadOnlyInTheTab() async throws {
        let (fixture, tab, folder) = try await setup()
        let browsing = RecordingAdministratorFolders()
        fixture.environment.administratorFolders = browsing
        #expect(await fixture.perform(.fileOpenAsAdministrator, payload: .url(folder)) == .performed)
        #expect(browsing.shown.map(\.folder.commandPath) == [folder.commandPath])
        #expect(browsing.shown.map(\.tab) == [tab.id])
        browsing.error = ExplorerError(.cancelled)
        #expect(await fixture.perform(.fileOpenAsAdministrator) == .cancelled, "declining the authentication changes nothing")
        browsing.error = ExplorerError(.accessDenied, url: folder)
        #expect(await fixture.perform(.fileOpenAsAdministrator) == .performed)
        #expect(fixture.app.feedback.message(for: tab.window?.id)?.kind == .error, "a failure is reported")
    }

    @Test func getAccessPermanentlyWarnsThenAddsTheACLEntryAndReloads() async throws {
        let (fixture, tab, folder) = try await setup()
        let privileged = RecordingPrivileged()
        fixture.environment.privileged = privileged

        // Cancel: nothing changes.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.fileGetAccessPermanently) == .cancelled)
        #expect(fixture.submittedJobs.isEmpty)
        guard case .showAlert(let warning)? = fixture.dialogs.calls.last else {
            Issue.record("expected the warning")
            return
        }
        #expect(warning.message == PermissionsJob.grantAccessWarning(for: folder))
        #expect(warning.informativeText == CommandTexts.grantAccessDetail)
        #expect(warning.buttons.map(\.title) == [CommandTexts.continueButton, AlertButton.cancel.title])
        #expect(warning.style == .warning)
        LocalizationOverride.withLanguage("en") {
            #expect(PermissionsJob.grantAccessWarning(for: folder) == "This changes the permissions of “Private”.")
            #expect(CommandTexts.continueButton == "Continue")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(PermissionsJob.grantAccessWarning(for: folder) == "Dadurch werden die Berechtigungen von „Private“ geändert.")
            #expect(CommandTexts.continueButton == "Fortfahren")
            #expect(CommandTexts.grantAccessDetail.contains("Zugriffsliste"))
        }

        // Continue: the permissions job adds an entry for the current user.
        fixture.fakes.runner.setAutoOutcome(nil)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "continue") }
        #expect(await fixture.perform(.fileGetAccessPermanently) == .performed)
        let job = try #require(fixture.submittedJobs.last as? PermissionsJob)
        #expect(job.targets.map(\.commandPath) == [folder.commandPath])
        guard case .change(let changes, let recursive) = job.operation, case .addEntry(let entry)? = changes.first, changes.count == 1 else {
            Issue.record("expected one ACL entry, got \(job.operation)")
            return
        }
        #expect(!recursive, "the entry is inherited, not copied onto every item")
        #expect(entry.kind == .allow && entry.principal == FolderAccessCommands.currentUser)
        #expect(entry.rights.isSuperset(of: [.readData, .execute, .readAttributes, .readExtendedAttributes, .readSecurity]))
        #expect(!entry.rights.contains(.writeData) && !entry.rights.contains(.delete), "read access only")
        #expect(entry.inheritance.isSuperset(of: [.fileInherit, .directoryInherit]))

        // The job writes the entry (the test owns the folder, so no administrator step is needed).
        let outcome = try await fixture.runLastJob()
        #expect(outcome.affectedItems.map(\.commandPath) == [folder.commandPath])
        let entries = try await AccessControlReader.entries(of: folder).map(\.entry)
        #expect(entries.contains { $0.kind == .allow && $0.principal == FolderAccessCommands.currentUser && $0.rights.contains(.readData) })
        #expect(privileged.requests.isEmpty, "the owner needs no administrator rights")

        // Once the job ends, the tab loads the folder again.
        fixture.fileSystem.setListingError(nil, for: fixture.home + "/Private")
        let id = try #require(fixture.fakes.runner.submittedJobs.last?.id)
        fixture.fakes.runner.finish(id, outcome: outcome)
        try await eventuallyOnMain("the folder loads") { tab.placeholder == nil }
    }

    @Test func getAccessPermanentlyIsDimmedOnNetworkAndReadOnlyVolumes() async throws {
        let (fixture, _, folder) = try await setup()
        fixture.environment.privileged = RecordingPrivileged()
        #expect(FolderAccessCommands.canChangePermissions(of: folder, in: fixture.app))
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", uuid: "SHARE", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas/share"))
        let image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage, isReadOnly: true)
        try await fixture.setVolumes([share, image])
        for locked in ["/Volumes/share/Locked", "/Volumes/Installer/Locked"].map({ URL(filePath: $0, directoryHint: .isDirectory) }) {
            #expect(!FolderAccessCommands.canChangePermissions(of: locked, in: fixture.app))
            #expect(!fixture.state(.fileGetAccessPermanently, payload: .url(locked)).isEnabled)
            #expect(await fixture.perform(.fileGetAccessPermanently, payload: .url(locked)) == .unavailable)
        }
        #expect(fixture.dialogs.calls.isEmpty, "no warning is shown")
    }
}
