import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Analyze Disk Space (DEV-206).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct StorageCommandsTests {
    @Test func theSelectedFolderElseTheShownOneIsAnalysed() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Raw")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.toolsAnalyzeDiskSpace).isEnabled, "a file cannot be analysed")
        try await fixture.select(["Documents/Raw"], in: tab)
        #expect(fixture.state(.toolsAnalyzeDiskSpace).isEnabled)
        tab.selection.selectNone()
        #expect(await fixture.perform(.toolsAnalyzeDiskSpace) == .performed)
        let view = try #require(tab.storageView)
        #expect(view.rootPath == fixture.folderURL("Documents").commandPath)
        #expect(view.mode == .folders)
        #expect(fixture.app.storage.analysis(of: view.root).state != .idle)
    }
}
