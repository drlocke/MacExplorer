import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Comparing in the real app with real files (CMP-001 … CMP-011): two selected folders, the
    /// pair of a file, copying to the other side through the Trash, and Undo.
    @Suite(.timeLimit(.minutes(2))) struct ComparisonE2ETests {
        @Test func twoFoldersAreComparedCopiedAndRestored() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let old = try fixture.file("Documents/A/Texts/Offer.md", contents: "price 1200\n")
            let new = try fixture.file("Documents/B/Texts/Offer.md", contents: "price 1450\nmore\n")
            let only = try fixture.file("Documents/A/Draft.txt", contents: "draft")
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)], ofItemAtPath: old.path)
            let documents = fixture.home.appending(component: "Documents", directoryHint: .isDirectory)
            let (window, source) = try await fixture.openKeyWindow(at: documents)
            try await fixture.select([documents.appending(component: "A"), documents.appending(component: "B")], in: source)
            _ = await fixture.environment.menuTarget.perform(.compareSelection)?.value
            let tab = try #require(window.activeTab)
            let model = try #require(tab.comparison)
            try await eventuallyOnMain(timeout: .seconds(10), "the comparison is shown and complete") { tab.browserView != nil && !model.isWorking && model.pairCount == 2 }
            #expect(model.filterCounts[.rightNewer] == 1)
            #expect(model.filterCounts[.onlyLeft] == 1)

            // Copy everything to the right: the newer file is replaced after the preview.
            _ = await fixture.environment.menuTarget.perform(.selectAll)?.value
            _ = await fixture.environment.menuTarget.perform(.compareCopyToRight)?.value
            #expect(fixture.dialogs.callNames.contains("confirmComparisonCopy"))
            #expect(!fixture.dialogs.callNames.contains("resolveConflicts"), "the preview already asked")
            let copied = documents.appending(path: "B/Draft.txt")
            try await eventuallyOnMain(timeout: .seconds(15), "both files are copied") {
                FileManager.default.fileExists(atPath: copied.path) && (try? String(contentsOf: new, encoding: .utf8)) == "price 1200\n"
            }
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(10), "the comparison is up to date") { !model.isWorking && model.filterCounts[.same] == 2 }
            #expect(FileManager.default.fileExists(atPath: only.path))

            // Undo brings the replaced file back.
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await eventuallyOnMain(timeout: .seconds(15), "Undo restores the right side") {
                !FileManager.default.fileExists(atPath: copied.path) && (try? String(contentsOf: new, encoding: .utf8)) == "price 1450\nmore\n"
            }

            // ⌥⌘↓ goes to the first difference of the trees (CMP-012).
            model.select([])
            try fixture.makeKey(window)
            try await fixture.focusItemList(of: tab)
            try fixture.sendPhysicalKey(KeyCode.downArrow, modifiers: [.option, .command], to: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the first difference is selected") { !model.selection.isEmpty }

            // A pair opens in the same tab; Back returns to the folders.
            _ = await tab.navigate(to: .comparison(model.request.inner("Texts/Offer.md")))
            let file = try #require(tab.comparison)
            try await eventuallyOnMain(timeout: .seconds(10), "the lines are compared") { !file.isWorking && file.differenceCount == 1 }
            _ = await tab.goBack()
            #expect(tab.comparison === model)
        }
    }
}
