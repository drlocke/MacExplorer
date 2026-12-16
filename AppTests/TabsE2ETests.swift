import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Tabs through the real command paths (⌘T, ⌘W, ⇧⌘T as menu key equivalents; the Window
    /// menu's tab commands through the menu target): new, close, reopen, duplicate, reorder, move
    /// to a new window, merge, and every tab's own history and view state across a session
    /// save and restore (TAB-001 … TAB-048, TAB-070, TAB-080).
    @Suite(.timeLimit(.minutes(2))) struct TabsE2ETests {
        @Test func commandTOpensATabAndCommandWClosesIt() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            try await fixture.press("t", keyCode: KeyCode.t, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "a second tab") { window.tabs.count == 2 }
            let added = try #require(window.activeTab)
            #expect(added !== first, "the new tab becomes active")
            try await fixture.waitUntilLoaded(added)
            try await fixture.press("w", keyCode: KeyCode.w, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab closes") { window.tabs.count == 1 }
            #expect(window.activeTab === first)
            #expect(fixture.app.windows.count == 1, "closing a tab keeps the window")
        }

        /// TAB-080: ⇧⌘T reopens the closed tab at its place with its history.
        @Test func reopenClosedTabRestoresItsLocationAndHistory() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let documents = try fixture.folder("Documents")
            let projects = try fixture.folder("Documents/Projects")
            let (window, _) = try await fixture.openKeyWindow(at: fixture.home)
            let tab = window.openTab(at: .appFolder(documents))
            try await fixture.waitUntilLoaded(tab)
            _ = await tab.navigate(to: .appFolder(projects))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.press("w", keyCode: KeyCode.w, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "closed") { window.tabs.count == 1 }
            try await fixture.press("t", keyCode: KeyCode.t, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "reopened") { window.tabs.count == 2 }
            let reopened = try #require(window.activeTab)
            #expect(reopened.location.folderURL?.lastPathComponent == "Projects")
            #expect(reopened.canGoBack, "the reopened tab keeps its history")
            _ = await reopened.goBack()
            #expect(reopened.location.folderURL?.lastPathComponent == "Documents")
        }

        @Test func duplicateTabCopiesTheLocationHistoryAndView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let music = try fixture.folder("Music")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            _ = await tab.navigate(to: .appFolder(music))
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(5), "the view is resolved") { tab.resolvedView.resolution != nil }
            _ = await fixture.environment.menuTarget.perform(.viewLayoutList)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "List") { tab.viewSettings.layout == .list }
            _ = await fixture.environment.menuTarget.perform(.tabDuplicate)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "duplicated") { window.tabs.count == 2 }
            let copy = try #require(window.tabs.first { $0 !== tab })
            try await fixture.waitUntilLoaded(copy)
            #expect(copy.location.folderURL?.lastPathComponent == "Music")
            #expect(copy.canGoBack, "the duplicate has the history")
            try await eventuallyOnMain(timeout: .seconds(5), "the duplicate shows the same layout") { copy.viewSettings.layout == .list }
            #expect(window.tabs.firstIndex { $0 === copy } == 1, "the duplicate opens next to its original")
        }

        /// TAB-018: Move Tab Right/Left reorder the strip.
        @Test func tabsMoveLeftAndRight() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")))
            let third = window.openTab(at: .appFolder(try fixture.folder("Movies")))
            try await fixture.waitUntilLoaded(third)
            window.select(first)
            _ = await fixture.environment.menuTarget.perform(.tabMoveRight)?.value
            #expect(window.tabs.map(\.id) == [second.id, first.id, third.id])
            _ = await fixture.environment.menuTarget.perform(.tabMoveRight)?.value
            #expect(window.tabs.map(\.id) == [second.id, third.id, first.id])
            _ = await fixture.environment.menuTarget.perform(.tabMoveLeft)?.value
            #expect(window.tabs.map(\.id) == [second.id, first.id, third.id])
            #expect(window.activeTab === first, "moving keeps the tab active")
        }

        /// TAB-043: Move Tab to New Window takes the tab (with its view) into a window of its
        /// own; Merge All Windows gathers every tab into the key window.
        @Test func moveTabToNewWindowAndMergeAllWindows() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let moving = window.openTab(at: .appFolder(try fixture.folder("Downloads")))
            try await fixture.waitUntilLoaded(moving)
            #expect(window.activeTab === moving)
            _ = await fixture.environment.menuTarget.perform(.tabMoveToNewWindow)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "a second window") { fixture.app.windows.count == 2 }
            let newWindow = try #require(fixture.app.windows.first { $0 !== window })
            #expect(newWindow.tabs.map(\.id) == [moving.id], "the tab itself moves, with its history")
            #expect(window.tabs.map(\.id) == [first.id])
            #expect(fixture.environment.windowFactory.assembly(for: newWindow.id)?.window != nil, "the new window is assembled")
            try fixture.makeKey(window)
            _ = await fixture.environment.menuTarget.perform(.tabMergeAllWindows)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "one window") { fixture.app.windows.count == 1 }
            let merged = try #require(fixture.app.windows.first)
            #expect(Set(merged.tabs.map(\.id)) == [first.id, moving.id])
        }

        /// Every tab keeps its own history and view settings while the other tabs change.
        @Test func everyTabKeepsItsOwnHistoryAndView() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let projects = try fixture.folder("Documents/Projects")
            let downloads = try fixture.folder("Downloads")
            let (window, first) = try await fixture.openKeyWindow(at: documents)
            _ = await first.navigate(to: .appFolder(projects))
            try await fixture.waitUntilLoaded(first)
            let second = window.openTab(at: .appFolder(downloads))
            try await fixture.waitUntilLoaded(second)
            try await eventuallyOnMain(timeout: .seconds(5), "resolved") { second.resolvedView.resolution != nil }
            _ = await fixture.environment.menuTarget.perform(.viewLayoutTiles)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "Tiles in the second tab") { second.viewSettings.layout == .tiles }
            #expect(!second.canGoBack)
            window.select(first)
            try await fixture.waitUntilLoaded(first)
            #expect(first.canGoBack, "the first tab kept its history")
            #expect(first.viewSettings.layout != .tiles, "the second tab's layout did not leak")
            _ = await fixture.environment.menuTarget.perform(.goBack)?.value
            #expect(first.location.folderURL?.lastPathComponent == "Documents")
            #expect(second.location.folderURL?.lastPathComponent == "Downloads", "only the active tab went back")
        }

        /// One key press of the tab-switching chords: the physical key and the modifiers (the
        /// characters come from this Mac's layout).
        struct TabKey: CustomStringConvertible {
            let command: CommandID
            let keyCode: UInt16
            let modifiers: NSEvent.ModifierFlags

            var description: String { "\(command.rawValue) key \(keyCode) \(modifiers.rawValue)" }
        }

        /// ⌃⇥ and ⌃⇧⇥, then ⇧⌘] and ⇧⌘[ on the keys their menu items answer to on this machine's
        /// layout (⇧⌘Ä and ⇧⌘Ö on German, the key-binding probe's physical keys).
        static func tabKeys(_ fixture: AppTestFixture) throws -> [TabKey] {
            var keys = [TabKey(command: .tabNext, keyCode: 48, modifiers: .control),
                        TabKey(command: .tabPrevious, keyCode: 48, modifiers: [.control, .shift])]
            for command in [CommandID.tabNext, .tabPrevious] {
                let shortcut = try #require(fixture.app.keyBindings.shortcuts(for: command).first { $0.chord.modifiers.contains(.command) },
                                            "\(command.rawValue) has a ⇧⌘ bracket binding")
                let physical = try #require(fixture.app.keyBindings.effective(shortcut, for: command).physicalChords.first,
                                            "\(command.rawValue)'s bracket chord has a key on this layout")
                keys.append(TabKey(command: command, keyCode: physical.keyCode, modifiers: KeymapLayoutE2ETests.flags(shortcut.chord.modifiers)))
            }
            return keys
        }

        /// TAB-013: ⌃⇥, ⌃⇧⇥, ⇧⌘] and ⇧⌘[ switch tabs while the address field's field editor is
        /// first responder (key events through `NSApp.sendEvent`), wrapping at the ends.
        @Test func tabKeysSwitchTabsWhileTheAddressFieldEdits() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")))
            let third = window.openTab(at: .appFolder(try fixture.folder("Movies")))
            try await fixture.waitUntilLoaded(third)
            var dispatched: [CommandID] = []
            fixture.environment.menuTarget.onDispatch = { command, _ in dispatched.append(command) }
            for key in try Self.tabKeys(fixture) {
                for (start, expected) in [(second, key.command == .tabNext ? third : first), (key.command == .tabNext ? third : first, key.command == .tabNext ? first : third)] {
                    window.select(start)
                    try await fixture.waitUntilLoaded(start)
                    let editor = try await AddressBarE2ETests.beginEditing(in: window, fixture: fixture)
                    #expect(try AddressBarE2ETests.addressBar(of: window, in: fixture).isEditing, "\(key): the address field edits")
                    let nsWindow = try #require(try fixture.assembly(of: window).window)
                    #expect(nsWindow.firstResponder === editor, "\(key): the field editor is first responder")
                    dispatched.removeAll()
                    try fixture.makeKey(window)
                    try fixture.sendPhysicalKey(key.keyCode, modifiers: key.modifiers, to: window)
                    await fixture.waitForDispatch()
                    try await eventuallyOnMain(timeout: .seconds(5), "\(key) switches from \(start.titleInfo.baseTitle) to \(expected.titleInfo.baseTitle) (dispatched \(dispatched))") {
                        window.activeTab === expected
                    }
                    #expect(!editor.string.contains("\t"), "\(key): nothing is typed into the address field")
                }
            }
        }

        /// TAB-013: ⌃⇥ while an item is renamed commits the typed name before the next tab shows.
        @Test func aTabKeyCommitsTheInlineRenameFirst() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Rename")
            let file = try fixture.file("Documents/Rename/draft.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            let other = window.openTab(at: .appFolder(try fixture.folder("Music")), activate: false)
            try await fixture.waitUntilLoaded(other)
            try await fixture.select([file], in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await eventuallyOnMain(timeout: .seconds(10), "the inline editor edits draft.txt") {
                tab.rename.isEditing && (try? fixture.assembly(of: window).window?.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            let editor = try fixture.fieldEditor(of: window)
            editor.selectAll(nil)
            editor.insertText("final.txt", replacementRange: editor.selectedRange())
            try fixture.sendKey("\t", keyCode: 48, modifiers: .control, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇥ shows the next tab") { window.activeTab === other }
            try await fixture.waitForNames(["final.txt"], in: folder)
            #expect(!tab.rename.isEditing)
            // The editor's commit task finishes after the coordinator's commit returned; the
            // fixture is torn down only afterwards (the editor holds its browser context unowned).
            await settle(500)
        }

        /// TAB-014: ⌘ plus a keypad digit selects no tab (only the number row does).
        @Test func commandWithAKeypadDigitSelectsNoTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, first) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")))
            try await fixture.waitUntilLoaded(second)
            #expect(window.activeTab === second)
            try fixture.makeKey(window)
            try fixture.sendPhysicalKey(83, modifiers: [.command, .numericPad], to: window)
            await fixture.waitForDispatch()
            await settle(200)
            #expect(window.activeTab === second, "⌘ keypad 1 leaves the tabs alone")
            try await fixture.press("1", keyCode: KeyCode.one, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘1 on the number row selects the first tab") { window.activeTab === first }
        }

        /// TAB-002: after ⌘T the new tab's item list is first responder.
        @Test func aNewTabFocusesItsItemList() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, _) = try await fixture.openKeyWindow(at: try fixture.folder("Documents"))
            try await fixture.press("t", keyCode: KeyCode.t, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "a second tab") { window.tabs.count == 2 }
            let added = try #require(window.activeTab)
            try await fixture.waitUntilLoaded(added)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            try await eventuallyOnMain(timeout: .seconds(5), "the new tab's item list takes the focus (\(String(describing: nsWindow.firstResponder)))") {
                guard let browser = added.browserView as? BrowserViewController, let responder = nsWindow.firstResponder as? NSView else { return false }
                return responder.isDescendant(of: browser.view)
            }
        }

        /// TAB-070: the windows, their tabs, the active tab and the tab histories come back after
        /// a quit.
        @Test func aSessionRestoresTabsHistoriesAndTheActiveTab() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerTabsSession")
            let home = directory.url.appending(components: "Users", "alex", directoryHint: .isDirectory)
            for name in ["Desktop", "Documents/Projects", "Downloads", "Music"] {
                try FileManager.default.createDirectory(at: home.appending(path: name, directoryHint: .isDirectory), withIntermediateDirectories: true)
            }
            let pasteboard = TestPasteboard()
            func configuration() -> AppConfiguration {
                AppConfiguration.testing(root: directory.url, home: home, pasteboard: pasteboard.pasteboard,
                                         accessibility: AccessibilityEnvironmentFactory.fixed(), menuPopper: RecordingMenuPopper())
            }
            let first = await AppEnvironment.make(configuration())
            first.windowFactory.activateApplication = {}
            _ = first.app.stores.settings.set(true, for: AppSettings.Keys.generalRestoreTabHistory)
            try await eventuallyOnMain(timeout: .seconds(5), "history restore on") { first.app.settings[AppSettings.Keys.generalRestoreTabHistory] }
            let window = await first.app.openWindow(at: .appFolder(home.appending(component: "Documents", directoryHint: .isDirectory)))
            let documents = try #require(window.activeTab)
            _ = await documents.navigate(to: .appFolder(home.appending(path: "Documents/Projects", directoryHint: .isDirectory)))
            let music = window.openTab(at: .appFolder(home.appending(component: "Music", directoryHint: .isDirectory)))
            window.select(documents)
            _ = music
            first.app.applicationWillTerminate()
            let closing = first.windowFactory.assemblies.values.compactMap(\.window)
            first.app.tearDown()
            for nsWindow in closing { nsWindow.close() }

            let second = await AppEnvironment.make(configuration())
            second.windowFactory.activateApplication = {}
            defer {
                let windows = second.windowFactory.assemblies.values.compactMap(\.window)
                second.tearDown()
                for nsWindow in windows { nsWindow.close() }
            }
            _ = await second.app.restoreSession(launch: .normal, shiftHeld: false, appVersion: "1")
            let restored = try #require(second.app.windows.first)
            #expect(restored.tabs.compactMap { $0.location.folderURL?.lastPathComponent } == ["Projects", "Music"])
            #expect(restored.activeTab?.location.folderURL?.lastPathComponent == "Projects", "the active tab comes back active")
            #expect(restored.activeTab?.canGoBack == true, "with its history")
        }
    }
}
