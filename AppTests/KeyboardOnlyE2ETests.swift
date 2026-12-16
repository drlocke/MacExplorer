import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Keyboard-only smoke test (A11Y-G133, A11Y-G040, A11Y-G047, A11Y-G049, A11Y-G136): only key
    /// events reach the real window. F6/⇧F6 and Tab/⇧Tab cycle through the regions and come back
    /// in exact reverse order without a trap; copy, paste, rename, delete and undo work without a
    /// pointing device; ⌘X and ⌘V move a file; ⇧⌘M opens the context menu of the item list and
    /// the navigation pane, whose Move Down moves a pin; tabs move with ⌃⇧PageDown/⌃⇧PageUp.
    ///
    /// The Keyboard navigation and Full Keyboard Access configurations are system settings the
    /// test cannot switch; this suite runs in the machine's configuration and the K1–K34 table of
    /// the other configurations is a manual check (A11Y-G133 (c)).
    @Suite(.timeLimit(.minutes(3))) struct KeyboardOnlyE2ETests {
        static let f6 = String(UnicodeScalar(UInt32(NSF6FunctionKey)).map(Character.init) ?? " ")
        static let home = String(UnicodeScalar(UInt16(NSHomeFunctionKey)).map(Character.init) ?? " ")
        static let pageDown = String(UnicodeScalar(UInt16(NSPageDownFunctionKey)).map(Character.init) ?? " ")
        static let pageUp = String(UnicodeScalar(UInt16(NSPageUpFunctionKey)).map(Character.init) ?? " ")
        static let down = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey)).map(Character.init) ?? " ")
        static let up = String(UnicodeScalar(UInt16(NSUpArrowFunctionKey)).map(Character.init) ?? " ")

        /// The region of the window that holds the keyboard focus.
        static func region(of window: NSWindow, controller: ExplorerWindowController) -> String {
            guard var view = window.firstResponder as? NSView else { return "window" }
            if let editor = view as? NSTextView, editor.isFieldEditor, let client = editor.delegate as? NSView { view = client }
            if view.isDescendant(of: controller.tabStrip) { return "tab strip" }
            if view.isDescendant(of: controller.navigationBar.addressBar) { return "address bar" }
            if view.isDescendant(of: controller.navigationBar) { return "navigation bar (\(type(of: view)))" }
            if view.isDescendant(of: controller.panes.commandBar) { return "command bar" }
            if view.isDescendant(of: controller.panes.navigationPane.view) { return "navigation pane" }
            if view.isDescendant(of: controller.panes.statusBar) { return "status bar" }
            if view.isDescendant(of: controller.currentContentViewController.view) { return "content" }
            return String(describing: type(of: view))
        }

        /// The ⇥ stop of A11Y-G047 that holds the keyboard focus, named from the accessibility
        /// identifiers of the focused view and its ancestors: "tab", "newTab", "back", "forward",
        /// "up", "refresh", "addressBar", "naturalLanguage", "searchField", "commandBar",
        /// "scopeBar", "navigationPane", "content", "rightPane", "statusBar.<control>".
        static func stop(of window: NSWindow, controller: ExplorerWindowController) -> String {
            guard var view = window.firstResponder as? NSView else { return "window" }
            if let editor = view as? NSTextView, editor.isFieldEditor, let client = editor.delegate as? NSView { view = client }
            if view.isDescendant(of: controller.navigationBar.addressBar) { return "addressBar" }
            if view.isDescendant(of: controller.currentContentViewController.view) { return "content" }
            if view.isDescendant(of: controller.panes.rightPane.view) { return "rightPane" }
            var current: NSView? = view
            while let candidate = current {
                let identifier = candidate.accessibilityIdentifier()
                switch identifier {
                case _ where identifier.hasPrefix("tabStrip.tab.") && !identifier.hasSuffix(".close"): return "tab"
                case "tabStrip.newTab": return "newTab"
                case "navigationBar.back", "navigationBar.forward", "navigationBar.up", "navigationBar.refresh":
                    return String(identifier.dropFirst("navigationBar.".count))
                case "searchField.naturalLanguage": return "naturalLanguage"
                case "searchField": return "searchField"
                case _ where identifier.hasPrefix("commandBar"): return "commandBar"
                case _ where identifier.hasPrefix("searchScopeBar"): return "scopeBar"
                case _ where identifier.hasPrefix("navigationPane") || identifier.hasPrefix("navPane."): return "navigationPane"
                case _ where identifier.hasPrefix("statusBar.") && identifier != "statusBar.activity": return identifier
                default: break
                }
                current = candidate.superview
            }
            return region(of: window, controller: controller)
        }

        /// A window on a folder with the keyboard focus in its item list.
        static func open(_ fixture: AppTestFixture, at folder: URL) async throws -> (WindowModel, TabModel, NSWindow, ExplorerWindowController) {
            try fixture.prepareKeyboard()
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            let assembly = try fixture.assembly(of: window)
            let nsWindow = try #require(assembly.window)
            try await fixture.focusItemList(of: tab)
            return (window, tab, nsWindow, assembly.controller)
        }

        /// Presses a key `count` times (F6 and other menu key equivalents through `NSApp`, other
        /// keys through the window) and records the focused region after each press, until the
        /// focus is back where it started.
        static func cycle(_ fixture: AppTestFixture, window: WindowModel, nsWindow: NSWindow, controller: ExplorerWindowController,
                          key: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags, throughMenu: Bool, limit: Int = 30) async throws -> [String] {
            let start = region(of: nsWindow, controller: controller)
            var visited = [start]
            for _ in 0..<limit {
                if throughMenu {
                    try fixture.sendKey(key, keyCode: keyCode, modifiers: modifiers, to: window)
                    await fixture.waitForDispatch()
                } else {
                    try fixture.pressInWindow(key, keyCode: keyCode, modifiers: modifiers, in: window)
                }
                await settle(40)
                let current = region(of: nsWindow, controller: controller)
                visited.append(current)
                if current == start { break }
            }
            return visited
        }

        @Test func f6CyclesThroughTheRegionsAndShiftF6Reverses() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, _, nsWindow, controller) = try await Self.open(fixture, at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            let forward = try await Self.cycle(fixture, window: window, nsWindow: nsWindow, controller: controller,
                                               key: Self.f6, keyCode: 97, modifiers: .function, throughMenu: true)
            #expect(forward.first == "content")
            #expect(forward.last == forward.first, "F6 comes back to the item list: \(forward)")
            #expect(Set(forward).count >= 3, "F6 visits the regions: \(forward)")
            let backward = try await Self.cycle(fixture, window: window, nsWindow: nsWindow, controller: controller,
                                                key: Self.f6, keyCode: 97, modifiers: [.function, .shift], throughMenu: true)
            #expect(backward == Array(forward.reversed()), "⇧F6 goes back exactly: \(backward) vs \(forward)")
        }

        /// Makes AppKit's current event one that is no click. A control refuses the focus while
        /// the current event is a click (a click never focuses a button); the synthesized key
        /// events reach the window directly and leave `NSApp.currentEvent` at whatever the
        /// hosted process handled last, which can be an earlier test's click.
        static func clearCurrentPointerEvent() async {
            let pointerTypes: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .leftMouseDragged]
            guard let current = NSApp.currentEvent, pointerTypes.contains(current.type),
                  let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) else { return }
            NSApp.postEvent(event, atStart: true)
            for _ in 0..<40 {
                guard let current = NSApp.currentEvent, pointerTypes.contains(current.type) else { return }
                await settle(25)
            }
        }

        /// Presses ⇥ (or ⇧⇥) in the window until the focus is back at the stop it started from
        /// and records the stops (``stop(of:controller:)``) after each press.
        static func tabStops(_ fixture: AppTestFixture, window: WindowModel, nsWindow: NSWindow, controller: ExplorerWindowController,
                             backward: Bool, limit: Int = 40) async throws -> [String] {
            let start = stop(of: nsWindow, controller: controller)
            var visited = [start]
            for _ in 0..<limit {
                try fixture.pressInWindow(backward ? "\u{19}" : "\t", keyCode: 48, modifiers: backward ? .shift : [], in: window)
                await settle(40)
                let current = stop(of: nsWindow, controller: controller)
                visited.append(current)
                if current == start { break }
            }
            return visited
        }

        /// A11Y-G047, A11Y-G133: ⇥ from the item list visits the stops in the order of §5.6 and
        /// comes back without a trap, and ⇧⇥ visits them in exactly the reverse order. With
        /// Keyboard navigation on every control is a stop: the details pane (when shown), the
        /// status bar's controls, the active tab, `+`, the enabled ones of Back, Forward, Up and
        /// Refresh, the address bar, the search field, the command bar, the navigation pane and
        /// the content; with it off only the address field, the search field, the navigation pane
        /// and the content.
        @Test(arguments: [true, false])
        func tabVisitsTheStopsInOrderAndShiftTabReverses(keyboardNavigation: Bool) async throws {
            var values = AccessibilityEnvironment.Snapshot()
            values.fullKeyboardAccessEnabled = keyboardNavigation
            let fixture = try await AppTestFixture.make { $0.accessibility = AccessibilityEnvironment(source: FixedAccessibilitySource(values)) }
            defer { fixture.tearDown() }
            let (window, _, nsWindow, controller) = try await Self.open(fixture, at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            #expect(Self.stop(of: nsWindow, controller: controller) == "content")
            // A new window on Documents: Back and Forward are disabled, Up and Refresh enabled.
            // The search field's natural-language button is a stop of its own while it is shown.
            let search = nsWindow.contentView.map { descendants(of: $0, ofType: NSView.self) } ?? []
            let naturalLanguage = search.contains { $0.accessibilityIdentifier() == "searchField.naturalLanguage" && !$0.isHiddenOrHasHiddenAncestor }
            var expected = ["content"]
            if keyboardNavigation {
                if controller.panes.rightPane.mode.showsDetails || controller.panes.rightPane.mode.showsPreview { expected.append("rightPane") }
                expected += ["statusBar.layout", "tab", "newTab", "up", "refresh", "addressBar"] + (naturalLanguage ? ["naturalLanguage"] : [])
                expected += ["searchField", "commandBar", "navigationPane", "content"]
            } else {
                expected += ["addressBar", "searchField", "navigationPane", "content"]
            }
            await Self.clearCurrentPointerEvent()
            let forward = try await Self.tabStops(fixture, window: window, nsWindow: nsWindow, controller: controller, backward: false)
            #expect(forward == expected, "⇥ visits the stops in order: \(forward)")
            let backward = try await Self.tabStops(fixture, window: window, nsWindow: nsWindow, controller: controller, backward: true)
            #expect(backward == Array(forward.reversed()), "⇧⇥ goes back exactly: \(backward) vs \(forward)")
        }

        @Test func copyPasteRenameDeleteAndUndoWorkWithTheKeyboardAlone() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Keys")
            try fixture.file("Documents/Keys/alpha.txt", contents: "alpha")
            let (window, tab, nsWindow, _) = try await Self.open(fixture, at: folder)
            // Home focuses and selects the first item.
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Home selects the item") { tab.selection.selectedItems.map(\.name) == ["alpha.txt"] }
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌘C copies") { fixture.app.clipboard.canPaste }
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "⌘V pastes a copy next to it") { fixture.namesOnDisk(in: folder).count == 2 }
            try await fixture.waitForOperations()
            // ⌘⌫ moves the selected copy to the Trash, ⌘Z brings it back.
            try await eventuallyOnMain(timeout: .seconds(5), "the copy is listed") { tab.contents.snapshot.count == 2 }
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Home selects the first item") { tab.selection.selectedItems.count == 1 }
            let copy = try #require(tab.selection.selectedItems.first?.name)
            // The Delete key (⌦, the Windows preset's binding in the item list; ⌘⌫ through the
            // menu bar is covered by RenameDeleteE2ETests).
            try fixture.pressInWindow(KeyCharacters.forwardDelete, keyCode: KeyCode.forwardDelete, modifiers: .function, in: window)
            await MemoryBudgetE2ETests.poll(seconds: 10) { !fixture.namesOnDisk(in: folder).contains(copy) }
            try #require(!fixture.namesOnDisk(in: folder).contains(copy),
                         "Delete moves it to the Trash (commands \(fixture.app.dispatcher.recentCommands.suffix(4)), dialogs \(fixture.dialogs.callNames))")
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "undo is offered") { fixture.app.undo.canUndo }
            try await fixture.press("z", keyCode: KeyCode.z, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "⌘Z restores it") { fixture.namesOnDisk(in: folder).contains(copy) }
            try await fixture.waitForOperations()
            // F2, typing and Return rename the first item.
            try await eventuallyOnMain(timeout: .seconds(5), "both items are listed") { tab.contents.snapshot.count == 2 }
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Home selects the first item") { tab.selection.selectedItems.count == 1 }
            try await fixture.press(KeyCharacters.f2, keyCode: KeyCode.f2, modifiers: .function, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "F2 opens the editor") { (nsWindow.firstResponder as? NSTextView)?.isFieldEditor == true }
            try fixture.typeAndCommit("beta.txt", in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "Return renames") { fixture.namesOnDisk(in: folder).contains("beta.txt") }
            #expect(fixture.namesOnDisk(in: folder).count == 2)
        }

        @Test func shiftCommandMOpensTheContextMenusOfTheListAndTheNavigationPane() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Menus")
            try fixture.file("Documents/Menus/report.txt")
            let (window, tab, nsWindow, controller) = try await Self.open(fixture, at: folder)
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Home selects the item") { !tab.selection.isEmpty }
            let before = fixture.popper.menus.count
            try await fixture.press("M", keyCode: 46, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘M opens the item's menu") { fixture.popper.menus.count > before }
            // F6 until the navigation pane has the focus, then ⇧⌘M again.
            for _ in 0..<8 where Self.region(of: nsWindow, controller: controller) != "navigation pane" {
                try fixture.sendKey(Self.f6, keyCode: 97, modifiers: .function, to: window)
                await fixture.waitForDispatch()
                await settle(40)
            }
            try #require(Self.region(of: nsWindow, controller: controller) == "navigation pane", "F6 reaches the navigation pane")
            let paneBefore = fixture.popper.menus.count
            try await fixture.press("M", keyCode: 46, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘M opens the navigation pane's menu") { fixture.popper.menus.count > paneBefore }
        }

        /// ⌘X, then into a folder with the keyboard (↑, ⌘↓) and ⌘V: the file moves (A11Y-G133).
        @Test func cutAndPasteMoveWithTheKeyboardAlone() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Move")
            let archive = try fixture.folder("Documents/Move/Archive")
            try fixture.file("Documents/Move/alpha.txt", contents: "alpha")
            let (window, tab, _, _) = try await Self.open(fixture, at: folder)
            try await eventuallyOnMain(timeout: .seconds(5), "both items are listed") { tab.listedNames == ["Archive", "alpha.txt"] }
            // Home selects the folder (folders first), ↓ the file.
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try fixture.pressInWindow(Self.down, keyCode: 125, modifiers: [.numericPad, .function], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "↓ selects the file") { tab.selection.selectedItems.map(\.name) == ["alpha.txt"] }
            try fixture.sendPhysicalKey(KeyCode.x, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘X cuts") { fixture.app.clipboard.canPaste }
            try fixture.pressInWindow(Self.up, keyCode: 126, modifiers: [.numericPad, .function], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "↑ selects the folder") { tab.selection.selectedItems.map(\.name) == ["Archive"] }
            try fixture.sendPhysicalKey(125, modifiers: [.command, .numericPad, .function], to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘↓ opens the folder") { tab.location.folderURL?.lastPathComponent == "Archive" }
            try await fixture.waitUntilLoaded(tab)
            try await fixture.focusItemList(of: tab)
            try fixture.sendPhysicalKey(KeyCode.v, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await fixture.waitForNames(["alpha.txt"], in: archive)
            try await fixture.waitForOperations()
            #expect(fixture.namesOnDisk(in: folder) == ["Archive"], "the file moved")
        }

        /// F6 into the navigation pane on the pinned Downloads, ⇧⌘M and Move Down from its
        /// context menu (Return on the item): the pin moves one place down (A11Y-G133, PANE-028).
        @Test func aPinMovesDownWithTheKeyboardAlone() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, _, nsWindow, controller) = try await Self.open(fixture, at: fixture.home.appending(component: "Downloads", directoryHint: .isDirectory))
            let store = fixture.app.stores.quickAccess
            let pin = try #require(store.pin(for: fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)))
            let index = try #require(store.index(of: pin.id))
            for _ in 0..<8 where Self.region(of: nsWindow, controller: controller) != "navigation pane" {
                try fixture.sendPhysicalKey(97, modifiers: .function, to: window)
                await fixture.waitForDispatch()
                await settle(40)
            }
            try #require(Self.region(of: nsWindow, controller: controller) == "navigation pane", "F6 reaches the navigation pane")
            let before = fixture.popper.menus.count
            try fixture.sendPhysicalKey(46, modifiers: [.command, .shift], to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘M opens the pin's menu") { fixture.popper.menus.count > before }
            let menu = try #require(fixture.popper.menus.last)
            menu.update()
            let title = CommandCatalog.title(of: .navMovePinDown)
            let item = try #require(menu.items.firstIndex { $0.title == title && !$0.isHidden }, "the menu offers \(title): \(menu.items.map(\.title))")
            #expect(menu.items[item].isEnabled)
            menu.performActionForItem(at: item)
            try await eventuallyOnMain(timeout: .seconds(5), "the pin moved down") { store.index(of: pin.id) == index + 1 }
        }

        /// In Details grouped by type, ↑ from the first item of a group focuses the group header
        /// and ⇧⌘M opens the group header's menu (A11Y-G133, A11Y-G045).
        @Test func shiftCommandMOpensTheMenuOfAFocusedGroupHeader() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Grouped")
            try fixture.file("Documents/Grouped/notes.txt")
            try fixture.file("Documents/Grouped/data.csv")
            let (window, tab, _, _) = try await Self.open(fixture, at: folder)
            tab.updateView { $0.layout = .details; $0.groupBy = .type }
            try await eventuallyOnMain(timeout: .seconds(5), "the view is grouped") { tab.contents.snapshot.groups.count == 2 }
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "Home focuses the first item") { tab.selection.focusedID != nil }
            try fixture.pressInWindow(Self.up, keyCode: 126, modifiers: [.numericPad, .function], in: window)
            await settle(100)
            let before = fixture.popper.menus.count
            try fixture.sendPhysicalKey(46, modifiers: [.command, .shift], to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘M opens a menu") { fixture.popper.menus.count > before }
            let menu = try #require(fixture.popper.menus.last)
            menu.update()
            let titles = menu.items.filter { !$0.isHidden }.map(\.title)
            #expect(titles.contains(CommandCatalog.title(of: .groupCollapse)), "the group header's menu: \(titles)")
            #expect(titles.contains(CommandCatalog.title(of: .groupSelectAll)))
        }

        /// The keyboard focus moves into the Details column headers (⇧Tab from the item list),
        /// → reaches a column, and ⇧⌘M on it offers Move Right, which moves the column (A11Y-G133,
        /// A11Y-G043).
        @Test func aColumnMovesWithTheKeyboardAlone() async throws {
            // Keyboard navigation on: every control is a key view (K13, K15).
            var values = AccessibilityEnvironment.Snapshot()
            values.fullKeyboardAccessEnabled = true
            let fixture = try await AppTestFixture.make { $0.accessibility = AccessibilityEnvironment(source: FixedAccessibilitySource(values)) }
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Columns")
            try fixture.file("Documents/Columns/report.txt")
            let (window, tab, nsWindow, _) = try await Self.open(fixture, at: folder)
            tab.updateView { $0.layout = .details }
            try await eventuallyOnMain(timeout: .seconds(5), "Details") { (tab.browserView as? BrowserViewController)?.layoutFamily == .details }
            try await fixture.focusItemList(of: tab)
            let columns = tab.viewSettings.columns.map(\.key)
            #expect(columns.count >= 3, "\(columns)")
            var reached = false
            for _ in 0..<12 {
                if let responder = nsWindow.firstResponder, String(describing: type(of: responder)) == "DetailsHeaderView" {
                    reached = true
                    break
                }
                try fixture.pressInWindow("\t", keyCode: 48, modifiers: .shift, in: window)
                await settle(40)
            }
            try #require(reached, "⇧Tab reaches the Details column headers (first responder: \(nsWindow.firstResponder.map { String(describing: type(of: $0)) } ?? "none"))")
            // → to the second column (the first movable one), then ⇧⌘M and Move Right.
            let right = String(UnicodeScalar(UInt16(NSRightArrowFunctionKey)).map(Character.init) ?? " ")
            try fixture.pressInWindow(right, keyCode: 124, modifiers: [.numericPad, .function], in: window)
            await settle(40)
            let before = fixture.popper.menus.count
            try fixture.pressInWindow("m", keyCode: 46, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⇧⌘M opens the header menu") { fixture.popper.menus.count > before }
            let menu = try #require(fixture.popper.menus.last)
            menu.update()
            let title = CommandCatalog.title(of: .columnMoveRight)
            let index = try #require(menu.items.firstIndex { $0.title == title && !$0.isHidden && $0.isEnabled }, "the header menu offers \(title): \(menu.items.map(\.title))")
            menu.performActionForItem(at: index)
            try await eventuallyOnMain(timeout: .seconds(5), "the column moved right") {
                let now = tab.viewSettings.columns.map(\.key)
                return now.count == columns.count && now[1] == columns[2] && now[2] == columns[1]
            }
        }

        @Test func tabsMoveWithControlShiftPageDownAndUp() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, first, _, _) = try await Self.open(fixture, at: fixture.home)
            let second = window.openTab(at: .appFolder(fixture.home.appending(component: "Documents", directoryHint: .isDirectory)), activate: false)
            window.select(first)
            try await fixture.press(Self.pageDown, keyCode: 121, modifiers: [.control, .shift, .function], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇧PageDown moves the tab right") { window.tabs.map(\.id) == [second.id, first.id] }
            try await fixture.press(Self.pageUp, keyCode: 116, modifiers: [.control, .shift, .function], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇧PageUp moves it back") { window.tabs.map(\.id) == [first.id, second.id] }
        }
    }
}
