import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Navigation through the menu bar, the keyboard and the address bar (CMD-505, NAV-030 …
    /// NAV-032, NAV-090 ff.): menu key equivalents through `NSApp.sendEvent`, the item list's own
    /// keys through its window.
    @Suite(.timeLimit(.minutes(2))) struct NavigationE2ETests {
        @Test func backForwardAndUpThroughTheGoMenu() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let projects = try fixture.folder("Documents/Projects")
            let window = try await fixture.openWindow(at: documents)
            try fixture.makeKey(window)
            let tab = try #require(window.activeTab)
            _ = await tab.navigate(to: .appFolder(projects))
            #expect(tab.location.folderURL?.lastPathComponent == "Projects")
            let target = fixture.environment.menuTarget
            _ = await target.perform(.goBack)?.value
            #expect(tab.location.folderURL?.lastPathComponent == "Documents")
            _ = await target.perform(.goForward)?.value
            #expect(tab.location.folderURL?.lastPathComponent == "Projects")
            _ = await target.perform(.goUp)?.value
            #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        }

        @Test func goMenuItemsNavigateTheActiveTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            try fixture.makeKey(window)
            let tab = try #require(window.activeTab)
            let target = fixture.environment.menuTarget
            _ = await target.perform(.goDownloads)?.value
            #expect(tab.location.folderURL?.lastPathComponent == "Downloads")
            _ = await target.perform(.goHomeFolder)?.value
            #expect(tab.location.folderURL?.lastPathComponent == "alex")
            _ = await target.perform(.goThisMac)?.value
            #expect(tab.location == .thisMac)
            _ = await target.perform(.goHome)?.value
            #expect(tab.location == .home)
            _ = await target.perform(.goNetwork)?.value
            #expect(tab.location == .network)
        }

        @Test func typingAPathIntoTheAddressBarNavigates() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let target = try fixture.folder("Pictures/Holiday")
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let chrome = try fixture.assembly(of: window).controller
            chrome.focusAddressBar(editing: true, text: nil)
            await settle()
            let nsWindow = try #require(chrome.window)
            let editor = try #require(nsWindow.firstResponder as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(target.path, replacementRange: editor.selectedRange())
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            let tab = try #require(window.activeTab)
            try await eventuallyOnMain(timeout: .seconds(10), "the typed path is opened") { tab.location.folderURL?.lastPathComponent == "Holiday" }
            #expect(tab.canGoBack)
        }

        /// ⌘[ and ⌘] go back and forward through the menu's key equivalents.
        @Test func commandBracketsGoBackAndForward() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let invoices = try fixture.folder("Documents/Invoices")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            _ = await tab.navigate(to: .appFolder(invoices))
            try await fixture.waitUntilLoaded(tab)
            // The keys this Mac's input source sends for ⌘[ and ⌘] (AppKit localizes the two key
            // equivalents: on German they lie elsewhere than on U.S.).
            let back = try #require(fixture.physicalKeyCode(firing: "[", modifiers: .command), "a key of this layout types ⌘[")
            let forward = try #require(fixture.physicalKeyCode(firing: "]", modifiers: .command), "a key of this layout types ⌘]")
            try fixture.sendPhysicalKey(back, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘[ goes back") { tab.location.folderURL?.lastPathComponent == "Documents" }
            try fixture.sendPhysicalKey(forward, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘] goes forward") { tab.location.folderURL?.lastPathComponent == "Invoices" }
        }

        /// The item list's keys: ↩ opens the selected folder, ⌘↑ goes up and ⌫ goes back
        /// (Windows preset), with the focus on the item list.
        @Test func itemListKeysOpenGoUpAndGoBack() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let archive = try fixture.folder("Documents/Archive")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            try await fixture.select([archive], in: tab)
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(KeyCharacters.returnKey, keyCode: KeyCode.returnKey, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "↩ opens the folder") { tab.location.folderURL?.lastPathComponent == "Archive" }
            try await fixture.waitUntilLoaded(tab)
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(KeyCharacters.upArrow, keyCode: KeyCode.upArrow, modifiers: [.command, .numericPad, .function], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘↑ goes up") { tab.location.folderURL?.lastPathComponent == "Documents" }
            try await fixture.waitUntilLoaded(tab)
            // Going up selects the folder we came from (NAV-090).
            try await eventuallyOnMain(timeout: .seconds(5), "the previous folder is selected") { tab.selection.selectedIDs == [ItemID(url: archive)] }
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(KeyCharacters.delete, keyCode: KeyCode.delete, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌫ goes back") { tab.location.folderURL?.lastPathComponent == "Archive" }
            #expect(fixture.namesOnDisk(in: documents) == ["Archive"], "⌫ never deletes")
        }

        /// Up from a folder of the home ends at the home folder, then its volume and This Mac.
        @Test func goUpClimbsToThisMac() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, tab) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            _ = window
            var steps = 0
            while tab.canGoUp, steps < 40 {
                _ = await fixture.environment.menuTarget.perform(.goUp)?.value
                steps += 1
            }
            #expect(tab.location == .thisMac, "the chain ends at This Mac")
            #expect(!tab.canGoUp)
            #expect(fixture.app.dispatcher.state(of: .goUp, in: try #require(fixture.environment.menuTarget.context())).isEnabled == false)
        }

        /// The Go ▸ History list holds the tab's visited locations; choosing one jumps there.
        @Test func theHistoryMenuJumpsToAnEntry() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, tab) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            for name in ["Music", "Movies", "Pictures"] {
                _ = await tab.navigate(to: .appFolder(try fixture.folder(name)))
                try await fixture.waitUntilLoaded(tab)
            }
            let context = try #require(fixture.environment.menuTarget.context())
            let contents = await fixture.environment.dynamicMenus.contents(for: .history, parent: .goHistory, context: context)
            let entries = contents.compactMap { content -> CommandMenuEntry? in
                if case .entry(let entry) = content, entry.kind == .item { return entry }
                return nil
            }
            let documents = try #require(entries.first { $0.title == "Documents" }, "History lists \(entries.map(\.title))")
            let command = try #require(documents.command)
            _ = await fixture.environment.menuTarget.perform(command, payload: documents.payload)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "jumped") { tab.location.folderURL?.lastPathComponent == "Documents" }
            #expect(tab.canGoForward)
        }

        @Test func theWindowTitleFollowsTheActiveTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let tab = window.openTab(at: .appFolder(fixture.home.appending(component: "Music", directoryHint: .isDirectory)))
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "title of the new tab") { nsWindow.title == "Music" }
            #expect(nsWindow.representedURL?.lastPathComponent == "Music")
        }
    }
}
