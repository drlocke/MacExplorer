import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Two folders in one tab with real files (TAB-083, TAB-084) and switching between
    /// workspaces with their shortcuts (TAB-085), through the real window and key equivalents.
    @Suite(.timeLimit(.minutes(2))) struct WorkspacesE2ETests {
        @Test func copyingToTheOtherSideCopiesTheFile() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let file = try fixture.file("Documents/Report.txt")
            let target = try fixture.folder("Target")
            let (window, tab) = try await fixture.openKeyWindow(at: file.deletingLastPathComponent())
            _ = await fixture.environment.menuTarget.perform(.viewTwoFolders)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "two folders") { window.isSplit }
            let side = try #require(window.inactiveSide)
            _ = await side.navigate(to: .appFolder(target))
            try await fixture.waitUntilLoaded(side)
            // Both sides have their own browser view in the window.
            try await eventuallyOnMain(timeout: .seconds(5), "both sides are shown") { side.browserView != nil && tab.browserView != nil }
            let item = try #require(tab.contents.snapshot.items.first { $0.url.lastPathComponent == "Report.txt" })
            tab.selection.setSelection([item.id], focus: item.id, anchor: item.id)
            _ = await fixture.environment.menuTarget.perform(.editCopyToOtherSide)?.value
            try await eventuallyOnMain(timeout: .seconds(10), "the file arrives") {
                FileManager.default.fileExists(atPath: target.appending(component: "Report.txt").path)
            }
            #expect(FileManager.default.fileExists(atPath: file.path), "a copy keeps the original")
            try await eventuallyOnMain(timeout: .seconds(5), "the other side lists it") { side.contents.snapshot.items.count == 1 }
        }

        @Test func aShortcutSwitchesTheWholeWindowAndBack() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let music = try fixture.folder("Music")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            try await eventuallyOnMain(timeout: .seconds(5), "the view is resolved") { tab.resolvedView.resolution != nil }
            tab.updateView { $0.layout = .largeIcons }
            window.openTab(at: .appFolder(music), activate: false)
            let first = try #require(window.saveWorkspace())
            tab.updateView { $0.layout = .details }
            let other = try #require(window.tabs.last)
            window.closeOtherTabs(except: other)
            _ = try #require(window.saveWorkspace())
            try await fixture.press("1", keyCode: KeyCode.one, modifiers: [.command, .option, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the first workspace") { window.workspaceID == first.id && window.tabs.count == 2 }
            let restored = try #require(window.activeTab)
            try await fixture.waitUntilLoaded(restored)
            #expect(restored.location.folderURL?.lastPathComponent == "Documents")
            try await eventuallyOnMain(timeout: .seconds(5), "its view") { restored.viewSettings.layout == .largeIcons }
            try await fixture.press("2", keyCode: KeyCode.two, modifiers: [.command, .option, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the second workspace") { window.tabs.count == 1 }
            #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Music")
            #expect(fixture.app.windows.count == 1, "the window stays")
        }
    }
}
