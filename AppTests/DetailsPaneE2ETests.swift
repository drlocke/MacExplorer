import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The details pane of a real window with the app's adapters (PANE-074, PANE-016): a folder
    /// this Mac shares over SMB names its share, through the same `NetworkSharingService` the
    /// navigation pane's shared badge reads (`sharing -l` is scripted; nothing is shared).
    @Suite(.timeLimit(.minutes(2))) struct DetailsPaneE2ETests {
        @Test func aFolderSharedOverSMBNamesItsShare() async throws {
            let runner = ScriptedSharingRunner()
            let fixture = try await AppTestFixture.make { configuration in
                configuration.networkSharing = NetworkSharingService(service: FileSharingService(runner: runner, administrator: nil, cacheLifetime: .zero))
            }
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            #expect(fixture.environment.chromeDependencies.networkSharing != nil, "the chrome reads the Mac's shared folders")
            let projects = try fixture.folder("Documents/Projects")
            let privateFolder = try fixture.folder("Documents/Private")
            runner.output = ScriptedSharingRunner.listing([("Team Files", projects.path, true), ("Old", privateFolder.path, false)])
            let (window, tab) = try await fixture.openKeyWindow(at: projects.deletingLastPathComponent())
            let rightPane = try fixture.assembly(of: window).controller.panes.rightPane
            if !rightPane.mode.showsDetails { _ = await fixture.environment.menuTarget.perform(.viewDetailsPane)?.value }
            try await eventuallyOnMain(timeout: .seconds(5), "the details pane is shown") { rightPane.details != nil }
            let model = try #require(rightPane.details?.model)
            try await fixture.select([projects], in: tab)
            try await eventuallyOnMain(timeout: .seconds(10), "the share is named (\(model.content.sharingStatus ?? "no sharing line"))") {
                model.content.sharingStatus?.contains("Team Files") == true
            }
            // The line in the app's language (the strings themselves are ChromeUI's, tested there).
            #expect(["Shared on the network as “Team Files”", "Im Netzwerk als „Team Files“ freigegeben"].contains(model.content.sharingStatus ?? ""))
            try await fixture.select([privateFolder], in: tab)
            try await eventuallyOnMain(timeout: .seconds(10), "another folder shows its own facts") { model.content.header.title == "Private" }
            await settle(300)
            #expect(model.content.sharingStatus?.contains("Old") != true, "a share point not shared over SMB is not named")
            #expect(runner.requests.allSatisfy { $0.arguments == ["-l"] }, "only the read-only listing runs")
        }
    }
}
