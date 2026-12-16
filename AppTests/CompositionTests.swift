import AppKit
import ExplorerBrowserUI
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The adapters the composition root adds between the packages.
    @Suite(.timeLimit(.minutes(2))) struct CompositionTests {
        /// OPS-109: undoing a writer job's metadata change gets its restoration job from
        /// `WriterUndo` (ExplorerModel's `AppServices.live` installs the restorer itself).
        @Test func theUndoExecutorRestoresTheWritersMetadata() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let undo = try #require(fixture.app.services.undo as? LiveUndoExecutor)
            let restorer = try #require(undo.executor.services.metadataRestorer as? WriterUndoRestorer)
            let file = try fixture.file("Documents/Report.txt")
            let comment = restorer.restorationJob(for: [PropertyField.finderComment.rawValue: .string("Draft")], at: file)
            #expect(comment is PropertyWriteJob)
            let icon = restorer.restorationJob(for: [CustomIconJob.undoKey: .string("")], at: file)
            #expect(icon is CustomIconJob)
            #expect(restorer.restorationJob(for: ["view.layout": .string("details")], at: file) == nil)
        }

        /// NAV-141, CMD-044: clearing MacExplorer's history (Tools ▸ Clear History after the
        /// confirmation, Settings ▸ Privacy ▸ Clear) also empties the Dock's recent documents.
        @Test func clearHistoryAlsoClearsTheDockRecents() async throws {
            var cleared = 0
            let fixture = try await AppTestFixture.make { configuration in
                configuration.clearDockRecents = { cleared += 1 }
            }
            defer { fixture.tearDown() }
            let dialogs = RecordingDialogPresenter()
            fixture.app.dialogs = dialogs
            try await fixture.openWindow(at: fixture.home)
            dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
            #expect(await fixture.app.dispatcher.perform(.toolsClearHistory) == .cancelled)
            #expect(cleared == 0)
            dialogs.alertResponse = { _ in AlertResponse(buttonID: "clear") }
            #expect(await fixture.app.dispatcher.perform(.toolsClearHistory) == .performed)
            #expect(cleared == 1)
            // Other commands never touch the Dock's list.
            _ = await fixture.app.dispatcher.perform(.viewRefresh)
            #expect(cleared == 1)
            // Settings ▸ Privacy ▸ Clear goes through the same model hook.
            fixture.app.clearHistory()
            #expect(cleared == 2)
        }

        /// The snapshot mode and the hosted tests never touch the Dock's recent documents of
        /// the real app.
        @Test func snapshotsAndTestsLeaveTheDockRecentsAlone() async throws {
            let root = FileManager.default.temporaryDirectory
            #expect(AppConfiguration.snapshot(root: root, home: root, arguments: LaunchArguments([])).clearDockRecents == nil)
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            #expect(fixture.environment.configuration.clearDockRecents == nil)
        }

        /// D-55: ExplorerSystem's administrator requests run only when they are exactly a command
        /// of ExplorerOperations' allow-list; anything else is refused before a password prompt.
        @Test func administratorRequestsMustBeVettedCommands() async throws {
            func request(_ tool: String, _ arguments: [String]) -> ProcessRequest {
                ProcessRequest(executable: URL(fileURLWithPath: tool), arguments: arguments)
            }
            let share = VettedAdministratorCommands.command(for: request("/usr/sbin/sharing", ["-a", "/Users/alex/Public", "-S", "Public", "-s", "001"]))
            #expect(share?.operation == .shareFolder(URL(fileURLWithPath: "/Users/alex/Public", isDirectory: true), name: "Public"))
            #expect(VettedAdministratorCommands.command(for: request("/usr/sbin/sharing", ["-r", "Public"]))?.operation == .stopSharing(name: "Public"))
            #expect(VettedAdministratorCommands.command(for: request("/usr/sbin/diskutil", ["enableOwnership", "disk4s1"]))?.operation
                == .diskutil(.enableOwnership, arguments: ["disk4s1"]))
            #expect(VettedAdministratorCommands.command(for: request("/usr/bin/mdutil", ["-i", "off", "/Volumes/Data"]))?.operation
                == .setIndexing(volume: URL(fileURLWithPath: "/Volumes/Data", isDirectory: true), enabled: false))
            #expect(VettedAdministratorCommands.command(for: request("/usr/bin/mdutil", ["-E", "/Volumes/Data"])) != nil)
            // Outside the allow-list: other tools, other subcommands, extra options.
            #expect(VettedAdministratorCommands.command(for: request("/bin/sh", ["-c", "true"])) == nil)
            #expect(VettedAdministratorCommands.command(for: request("/usr/sbin/diskutil", ["partitionDisk", "disk4"])) == nil)
            #expect(VettedAdministratorCommands.command(for: request("/usr/sbin/sharing", ["-a", "/Users/alex/Public", "-S", "Public", "-s", "001", "-g", "x"])) == nil)
            #expect(VettedAdministratorCommands.command(for: request("/usr/sbin/sharing", ["-a", "/", "-S", "Root", "-s", "001"])) == nil, "never the root folder")
            let recorder = RecordingPrivilegedExecutor()
            let runner = VettedAdministratorCommands(executor: recorder)
            await #expect(throws: ExplorerError.self) { _ = try await runner.runAsAdministrator(request("/bin/rm", ["-rf", "/tmp/x"])) }
            #expect(recorder.requests.isEmpty, "a refused request never reaches the executor")
            let result = try await runner.runAsAdministrator(request("/usr/sbin/sharing", ["-r", "Public"]))
            #expect(result.succeeded)
            #expect(recorder.requests.first?.commands.map(\.operation) == [.stopSharing(name: "Public")])
            #expect(recorder.requests.first?.reason.isEmpty == false)
        }

        /// DEV-162: the access-denied page's commands get one administrator helper, the
        /// configuration's (a fake in tests), which also serves the engine; the page gets the
        /// owner check.
        @Test func theAccessDeniedCommandsGetTheAdministratorHelperAndTheOwnerCheck() async throws {
            let helper = RecordingPrivilegedExecutor()
            let fixture = try await AppTestFixture.make { $0.privilegedExecutor = helper }
            defer { fixture.tearDown() }
            let commands = fixture.environment.commandEnvironment
            #expect(commands.privileged as? RecordingPrivilegedExecutor === helper, "Get Access Permanently… uses the configured helper")
            #expect(commands.administratorFolders is AdministratorFolderBrowser, "Open as Administrator (Read-Only) is connected")
            #expect(fixture.environment.browserEnvironment.folderOwnership is FolderOwnerLookup, "the page tells other users' folders apart")
        }

        /// OPS-066: "Open Privacy & Security Settings" of the App Management error opens Privacy &
        /// Security ▸ App Management.
        @Test func theAppManagementButtonLinksToItsSettingsPane() {
            #expect(SystemDialogActions.appManagementSettingsURL.absoluteString == "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")
        }
    }
}
