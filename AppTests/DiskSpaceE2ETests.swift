import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Analyze Disk Space and the search for duplicates in a real window over a fixture home; the
    /// Trash is the fixture's folder (DEV-206 … DEV-209).
    @Suite(.timeLimit(.minutes(3))) struct DiskSpaceE2ETests {
        private func write(_ fixture: AppTestFixture, _ path: String, kilobytes: Int, seed: UInt8) throws -> URL {
            let url = try fixture.file(path)
            try Data(repeating: seed, count: kilobytes << 10).write(to: url)
            return url
        }

        private func finished(_ state: @escaping () -> StorageWorkState) async throws {
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(15)), "the work finishes") { if case .finished = state() { true } else { false } }
        }

        @Test func theCommandAnalysesTheSelectedFolderInItsTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try write(fixture, "Documents/Projects/Raw/clip.mov", kilobytes: 800, seed: 1)
            _ = try write(fixture, "Documents/Projects/notes.txt", kilobytes: 40, seed: 2)
            let projects = fixture.home.appending(components: "Documents", "Projects", directoryHint: .isDirectory)
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            #expect(fixture.app.storage.analysis(of: projects).state == .idle, "nothing runs before the command")
            try await fixture.select([projects], in: tab)
            _ = await fixture.environment.menuTarget.perform(.toolsAnalyzeDiskSpace)?.value
            try await finished { fixture.app.storage.analysis(of: projects).state }
            #expect(tab.storageView?.rootPath == Location.normalizedPath(projects.path(percentEncoded: false)))
            #expect(window.activeTab === tab, "the page opens in the same tab")
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the largest item is on top") { tab.listedNames == ["Raw", "notes.txt"] }
            // Back leaves the analysis, forward shows it again without a new run.
            await tab.goBack()
            #expect(tab.storageView == nil)
            await tab.goForward()
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the analysis is still there") { tab.listedNames == ["Raw", "notes.txt"] }
        }

        /// The page works as the second side of a split tab, next to a normal folder (TAB-083).
        @Test func theAnalysisWorksInOneHalfOfASplitTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try write(fixture, "Documents/clip.mov", kilobytes: 500, seed: 3)
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home)
            let side = try #require(window.openSplit(at: .folder(documents)))
            try await fixture.waitUntilLoaded(side)
            await side.analyzeDiskSpace(of: documents)
            try await finished { fixture.app.storage.analysis(of: documents).state }
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the second side lists the analysis") { side.listedNames == ["clip.mov"] }
            #expect(tab.storageView == nil && side.storageView != nil)
            let browser = try #require(fixture.environment.browserEnvironment.viewCache.cachedController(for: side.id))
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the chart is shown") {
                browser.view.subviews.contains { String(describing: type(of: $0)) == "StorageChartView" && !$0.isHidden && $0.frame.height > 100 }
            }
        }

        @Test func markedDuplicatesGoToTheTrashAndUndoBringsThemBack() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let original = try write(fixture, "Documents/report.pdf", kilobytes: 300, seed: 1)
            let copy = try write(fixture, "Downloads/report.pdf", kilobytes: 300, seed: 1)
            let (_, tab) = try await fixture.openKeyWindow(at: fixture.home)
            await tab.analyzeDiskSpace(of: fixture.home)
            await tab.showStorageList(.duplicates)
            let search = fixture.app.storage.duplicates(in: fixture.home)
            try await finished { search.state }
            #expect(search.groups.count == 1 && search.isMarked(ItemID(url: copy)) && !search.isMarked(ItemID(url: original)))
            let trash = try RenameDeleteE2ETests.trashFolder(of: fixture)
            let id = try #require(await fixture.app.storage.trashMarkedFiles(of: search))
            _ = await fixture.app.operations.completion(of: id)
            #expect(FileManager.default.fileExists(atPath: original.path(percentEncoded: false)))
            #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)))
            #expect(fixture.namesOnDisk(in: trash).contains("report.pdf"), "the copy is in the Trash, not deleted")
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "the group is gone") { search.groups.isEmpty }
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(10)), "undo restores the copy") {
                FileManager.default.fileExists(atPath: copy.path(percentEncoded: false)) && search.groups.count == 1
            }
        }
    }
}
