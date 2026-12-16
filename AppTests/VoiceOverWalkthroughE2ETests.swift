import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The automatable steps of the scripted VoiceOver walkthroughs (A11Y-G132), in English and
    /// German: the actions run through key presses and commands in a real window, and the
    /// announcement log of A11Y-G020 (what VoiceOver is asked to speak) must contain the
    /// catalog's phrase of each step, in the run's language, with nothing announced twice in a
    /// row. Scripts 1 (navigate by path), 2 (copy and paste with a conflict), 3 (cut and paste),
    /// 4 (rename with an invalid character), 5 (delete and restore), 6 (search), 7 (tabs),
    /// 8 (groups), 9 (navigation-pane pins), 10 (Properties), 11 (preview) and 12 (custom
    /// actions) are automated; the spoken output of VoiceOver itself stays manual.
    @Suite(.timeLimit(.minutes(3))) struct VoiceOverWalkthroughE2ETests {
        /// The fixture with announcements on (as for VoiceOver) and the app's strings in a language.
        @MainActor final class Walkthrough {
            let fixture: AppTestFixture
            let window: WindowModel
            let tab: TabModel
            private let previousLanguage: String?
            private var mark = 0

            init(language: String, at relativePath: String = "Documents", prepare: (AppTestFixture) throws -> Void = { _ in },
                 configure: (inout AppConfiguration) -> Void = { _ in }) async throws {
                previousLanguage = LocalizationOverride.globalLanguage
                LocalizationOverride.globalLanguage = language
                fixture = try await AppTestFixture.make(configure: configure)
                try prepare(fixture)
                try fixture.prepareKeyboard()
                try await fixture.set(AppSettings.Keys.accessibilityAnnounceForOtherScreenReaders, true)
                (window, tab) = try await fixture.openKeyWindow(at: fixture.home.appending(path: relativePath, directoryHint: .isDirectory))
                await settle(600)
                mark = fixture.app.announcements.log.count
            }

            func tearDown() {
                fixture.tearDown()
                LocalizationOverride.globalLanguage = previousLanguage
            }

            /// The texts announced since the last step.
            var announced: [String] { fixture.app.announcements.log.dropFirst(mark).map(\.text) }

            /// Waits until `phrase` is announced after the previous step, checks that nothing of
            /// the step was announced twice in a row, and starts the next step.
            func expectAnnounced(_ phrase: String, _ step: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
                await MemoryBudgetE2ETests.poll(seconds: 10) { self.announced.contains { $0.contains(phrase) } }
                let texts = announced
                #expect(texts.contains { $0.contains(phrase) }, "\(step): “\(phrase)” is announced; announced: \(texts)", sourceLocation: sourceLocation)
                let repeated = zip(texts, texts.dropFirst()).filter { $0 == $1 }.map(\.0)
                #expect(repeated.isEmpty, "\(step): nothing is announced twice: \(repeated)", sourceLocation: sourceLocation)
                await settle(600)
                mark = fixture.app.announcements.log.count
            }

            /// Waits until something is announced after the previous step (texts without a public
            /// catalog builder are checked for the item name they must contain).
            func expectAnnouncement(containing parts: [String], _ step: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
                await MemoryBudgetE2ETests.poll(seconds: 10) { self.announced.contains { text in parts.allSatisfy(text.contains) } }
                let texts = announced
                #expect(texts.contains { text in parts.allSatisfy(text.contains) }, "\(step): an announcement names \(parts); announced: \(texts)",
                        sourceLocation: sourceLocation)
                await settle(600)
                mark = fixture.app.announcements.log.count
            }

            func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = []) async throws {
                try await fixture.press(characters, keyCode: keyCode, modifiers: modifiers, in: window)
            }
        }

        /// Script 1: ⌘L, a path, Return → "Downloads, 3 items".
        @Test(arguments: ["en", "de"])
        func navigateByPath(language: String) async throws {
            let walk = try await Walkthrough(language: language) { fixture in
                for name in ["a.txt", "b.txt", "c.txt"] { try fixture.file("Downloads/\(name)") }
            }
            defer { walk.tearDown() }
            try await AppE2E.AddressBarE2ETests.type(walk.fixture.home.appending(component: "Downloads").path, in: walk.window, fixture: walk.fixture)
            try await eventuallyOnMain(timeout: .seconds(10), "Downloads opens") { walk.tab.location.folderURL?.lastPathComponent == "Downloads" }
            let name = walk.tab.titleInfo.baseTitle
            try await walk.expectAnnounced(NavigationAnnouncements.navigationText(name: name, total: 3, shown: 3, isFiltered: false), "script 1")
        }

        /// Script 2: ⌘C on report.docx, ⌘V into a folder with the same name → the "Replace or Skip
        /// Files" dialog is announced with its instruction ("Replace or Skip Files, The destination
        /// already has a file named “report.docx”"); Skip → "No items copied. 1 item was skipped.".
        /// The real dialog of ExplorerDialogsUI is built over a recording host and answered like a
        /// user.
        @Test(arguments: ["en", "de"])
        func copyAndPasteWithAConflict(language: String) async throws {
            let host = RecordingDialogHost()
            let presenter = RecordingWindowPresenter()
            let walk = try await Walkthrough(language: language, at: "Documents/Source", prepare: { fixture in
                try fixture.file("Documents/Source/report.docx", contents: "new")
                try fixture.file("Documents/Target/report.docx", contents: "old")
            }, configure: { configuration in
                configuration.makeDialogs = { environment in
                    DialogPresenterFactory.make(for: environment, host: host, windowPresenter: presenter, settingsSystem: RecordingSettingsSystemServices())
                }
            })
            defer {
                for presentation in host.visible { presentation.window.close() }
                walk.tearDown()
            }
            let fixture = walk.fixture
            let coordinator = try #require(fixture.app.dialogs as? DialogCoordinator)
            try await fixture.select([fixture.home.appending(path: "Documents/Source/report.docx")], in: walk.tab)
            try await walk.press("c", keyCode: KeyCode.c, modifiers: .command)
            try await walk.expectAnnouncement(containing: ["report.docx"], "script 2: copied")
            _ = await walk.tab.navigate(to: .appFolder(fixture.home.appending(path: "Documents/Target", directoryHint: .isDirectory)))
            try await fixture.waitUntilLoaded(walk.tab)
            await settle(600)
            try await walk.expectAnnouncement(containing: [walk.tab.titleInfo.baseTitle], "script 2: the destination")
            let presented = host.presentations.count
            try await walk.press("v", keyCode: KeyCode.v, modifiers: .command)
            try await eventuallyOnMain(timeout: .seconds(15), "the conflict dialog appears") { host.presentations.count > presented }
            let dialog = try #require(coordinator.fileOperations.openConflictFlows.values.first?.replaceOrSkipDialog, "Replace or Skip Files is shown")
            let announcement = dialog.announcement
            #expect(announcement.contains("report.docx"), "the instruction names the file: \(announcement)")
            if language == "en" {
                #expect(announcement == "Replace or Skip Files, The destination already has a file named “report.docx”")
            } else {
                #expect(announcement == "Dateien ersetzen oder überspringen, Das Ziel enthält bereits eine Datei namens „report.docx“")
            }
            try await walk.expectAnnounced(announcement, "script 2: the conflict dialog")
            dialog.choose(.skip)
            try await fixture.waitForOperations()
            let expected = try #require(OperationAnnouncements.partialText(verb: .copy, done: 0, total: 1, skipped: 1, destination: "Target"))
            try await walk.expectAnnounced(expected, "script 2: skipped")
            #expect(try String(contentsOf: fixture.home.appending(path: "Documents/Target/report.docx"), encoding: .utf8) == "old", "Skip keeps the destination file")
        }

        /// Script 3: three files cut, pasted into Archive → "Moved 3 items to Archive".
        @Test(arguments: ["en", "de"])
        func cutAndPasteMove(language: String) async throws {
            let walk = try await Walkthrough(language: language, at: "Documents/Inbox") { fixture in
                for name in ["one.txt", "two.txt", "three.txt"] { try fixture.file("Documents/Inbox/\(name)") }
                _ = try fixture.folder("Documents/Archive")
            }
            defer { walk.tearDown() }
            let fixture = walk.fixture
            let inbox = fixture.home.appending(path: "Documents/Inbox", directoryHint: .isDirectory)
            try await fixture.select(["one.txt", "two.txt", "three.txt"].map { inbox.appending(component: $0) }, in: walk.tab)
            try await walk.press("x", keyCode: KeyCode.x, modifiers: .command)
            try await walk.expectAnnouncement(containing: ["3"], "script 3: cut")
            _ = await walk.tab.navigate(to: .appFolder(fixture.home.appending(path: "Documents/Archive", directoryHint: .isDirectory)))
            try await fixture.waitUntilLoaded(walk.tab)
            await settle(600)
            try await walk.expectAnnouncement(containing: [walk.tab.titleInfo.baseTitle], "script 3: the destination")
            try await walk.press("v", keyCode: KeyCode.v, modifiers: .command)
            try await fixture.waitForOperations()
            let expected = try #require(OperationAnnouncements.finishedText(verb: .move, count: 3, destination: "Archive", source: "Inbox"))
            try await walk.expectAnnounced(expected, "script 3: moved")
        }

        /// Script 5: ⌘⌫ → "Moved 1 item to the Trash"; ⌘Z → the undo is announced and the item
        /// is back.
        @Test(arguments: ["en", "de"])
        func deleteAndRestore(language: String) async throws {
            let walk = try await Walkthrough(language: language, at: "Documents/Old") { fixture in
                try fixture.file("Documents/Old/draft.txt")
            }
            defer { walk.tearDown() }
            let fixture = walk.fixture
            let draft = fixture.home.appending(path: "Documents/Old/draft.txt")
            try await fixture.select([draft], in: walk.tab)
            try await walk.press(KeyCharacters.delete, keyCode: KeyCode.delete, modifiers: .command)
            try await fixture.waitForOperations()
            let expected = try #require(OperationAnnouncements.finishedText(verb: .trash, count: 1, destination: "", source: "Old"))
            try await walk.expectAnnounced(expected, "script 5: moved to the Trash")
            try await eventuallyOnMain(timeout: .seconds(5), "undo is offered") { fixture.app.undo.canUndo }
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(10), "the item is back") { FileManager.default.fileExists(atPath: draft.path) }
            await MemoryBudgetE2ETests.poll(seconds: 5) { !walk.announced.isEmpty }
            #expect(!walk.announced.isEmpty, "script 5: the undo is announced")
            // The restored item is listed again and has the focus (VoiceOver lands on it).
            await MemoryBudgetE2ETests.poll(seconds: 5) { walk.tab.selection.focusedItem?.name == "draft.txt" }
            #expect(walk.tab.selection.focusedItem?.name == "draft.txt", "script 5: the restored item has the focus (\(walk.tab.selection.focusedItem?.name ?? "none"))")
        }

        /// Script 4: F2 on report.txt; a colon typed into the name → the invalid-character
        /// message (high priority, it interrupts); the name fixed and Return → "Renamed to
        /// report-final.txt".
        @Test(arguments: ["en", "de"])
        func renameWithAnInvalidCharacter(language: String) async throws {
            let walk = try await Walkthrough(language: language, at: "Documents/Edit") { fixture in
                try fixture.file("Documents/Edit/report.txt")
            }
            defer { walk.tearDown() }
            let fixture = walk.fixture
            let report = fixture.home.appending(path: "Documents/Edit/report.txt")
            try await fixture.select([report], in: walk.tab)
            try await fixture.focusItemList(of: walk.tab)
            // The folder's late row updates first (one re-inserting the row would end the editor).
            await settle(1_000)
            try fixture.sendPhysicalKey(120, modifiers: .function, to: walk.window)
            try await eventuallyOnMain(timeout: .seconds(10), "F2 opens the editor") {
                walk.tab.rename.isEditing && (try? fixture.assembly(of: walk.window).window?.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            let rules = try #require(walk.tab.rename.session?.rules)
            let editor = try fixture.fieldEditor(of: walk.window)
            editor.setSelectedRange(NSRange(location: 6, length: 0))
            editor.insertText(":", replacementRange: editor.selectedRange())
            #expect(!editor.string.contains(":"), "the colon is refused")
            try await walk.expectAnnounced(NameValidator.rejectionMessage(for: rules), "script 4: the invalid-character message")
            #expect(fixture.app.announcements.log.last { $0.text == NameValidator.rejectionMessage(for: rules) }?.priority == .high)
            editor.selectAll(nil)
            editor.insertText("report-final.txt", replacementRange: editor.selectedRange())
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await fixture.waitForNames(["report-final.txt"], in: report.deletingLastPathComponent())
            try await walk.expectAnnouncement(containing: ["report-final.txt"], "script 4: renamed")
        }

        /// Script 6: ⌘F, "invoice" and Return → "2 results".
        @Test(arguments: ["en", "de"])
        func search(language: String) async throws {
            let walk = try await Walkthrough(language: language, at: "Documents/Bills") { fixture in
                for name in ["invoice 1001.txt", "invoice 1002.txt", "receipt.txt"] { try fixture.file("Documents/Bills/\(name)") }
            }
            defer { walk.tearDown() }
            try await walk.press("f", keyCode: KeyCode.f, modifiers: .command)
            let editor = try await SearchE2ETests.searchFieldEditor(of: walk.window, fixture: walk.fixture)
            editor.insertText("invoice", replacementRange: editor.selectedRange())
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            try await eventuallyOnMain(timeout: .seconds(20), "the search finds both invoices") {
                if case .search = walk.tab.location { return walk.tab.contents.snapshot.count == 2 && !walk.tab.contents.isStreaming }
                return false
            }
            try await walk.expectAnnounced(SearchAnnouncements.resultsText(count: 2), "script 6: results")
        }

        /// Script 9: the pinned Downloads moved down in Quick access → "Downloads moved to
        /// position 3 of 3" (the fixture pins Desktop, Downloads and Documents).
        @Test(arguments: ["en", "de"])
        func navigationPanePins(language: String) async throws {
            let walk = try await Walkthrough(language: language, at: "Downloads")
            defer { walk.tearDown() }
            let store = walk.fixture.app.stores.quickAccess
            let pin = try #require(store.pin(for: walk.fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)), "Downloads is pinned")
            let index = try #require(store.index(of: pin.id))
            let count = store.pins.count
            #expect(index < count - 1)
            _ = await walk.fixture.environment.menuTarget.perform(.navMovePinDown)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "the pin moved down") { store.index(of: pin.id) == index + 1 }
            try await walk.expectAnnouncement(containing: [walk.tab.titleInfo.baseTitle, "\(index + 2)", "\(count)"], "script 9: moved")
        }

        /// Script 10: ⌘I on report.docx opens "report.docx Properties" with the size in General;
        /// ⌃⇥ in the window → the next tab is announced.
        @Test(arguments: ["en", "de"])
        func properties(language: String) async throws {
            let host = RecordingDialogHost()
            let presenter = RecordingWindowPresenter()
            let walk = try await Walkthrough(language: language, prepare: { fixture in
                try fixture.file("Documents/report.docx", contents: String(repeating: "x", count: 14_336))
            }, configure: { configuration in
                configuration.makeDialogs = { environment in DialogPresenterFactory.make(for: environment, host: host, windowPresenter: presenter) }
            })
            defer { walk.tearDown() }
            let fixture = walk.fixture
            let coordinator = try #require(fixture.app.dialogs as? DialogCoordinator)
            try await fixture.select([fixture.home.appending(path: "Documents/report.docx")], in: walk.tab)
            try await walk.press("i", keyCode: KeyCode.i, modifiers: .command)
            try await eventuallyOnMain(timeout: .seconds(10), "Properties opens") { coordinator.properties.controllers.last?.tabIDs.isEmpty == false }
            let controller = try #require(coordinator.properties.controllers.last)
            defer { controller.cancel() }
            let window = try #require(controller.window)
            #expect(window.title.contains("report.docx"), "script 10: the window is named after the item: \(window.title)")
            try await eventuallyOnMain(timeout: .seconds(10), "General shows the size in bytes") {
                AccessibilityWalker.elements(of: window).contains { element in
                    [element.label, element.title, (element.object as? any NSAccessibilityProtocol)?.accessibilityValue() as? String ?? ""]
                        .contains { $0.contains("14") && $0.localizedCaseInsensitiveContains("byte") }
                }
            }
            let next = try #require(controller.tabTitles.dropFirst().first, "Properties has a second tab")
            let event = try fixture.physicalKeyEvent(.keyDown, keyCode: 48, modifiers: .control)
            window.sendEvent(event)
            try await walk.expectAnnounced(next, "script 10: the next tab")
        }

        /// Script 7: ⌘T → "New tab, …"; ⌃⇥ → "… tab selected"; Move Tab Right → "Tab moved to
        /// position 2 of 2"; ⌘W → "Tab closed. … tab selected".
        @Test(arguments: ["en", "de"])
        func tabs(language: String) async throws {
            let walk = try await Walkthrough(language: language)
            defer { walk.tearDown() }
            let window = walk.window
            let documents = walk.tab
            try await walk.press("t", keyCode: KeyCode.t, modifiers: .command)
            try await eventuallyOnMain(timeout: .seconds(5), "a tab opens") { window.tabs.count == 2 }
            let newTab = try #require(window.activeTab)
            try await walk.fixture.waitUntilLoaded(newTab)
            try await walk.expectAnnounced(NavigationAnnouncements.newTabText(name: newTab.titleInfo.baseTitle), "script 7: new tab")
            try await walk.press("\t", keyCode: 48, modifiers: .control)
            try await eventuallyOnMain(timeout: .seconds(5), "⌃⇥ selects the other tab") { window.activeTab === documents }
            try await walk.expectAnnounced(NavigationAnnouncements.tabSelectedText(name: documents.titleInfo.baseTitle), "script 7: tab selected")
            _ = await walk.fixture.environment.menuTarget.perform(.tabMoveRight)?.value
            try await eventuallyOnMain(timeout: .seconds(5), "the tab moved") { window.tabs.last === documents }
            try await walk.expectAnnounced(NavigationAnnouncements.tabMovedText(position: 2, count: 2), "script 7: tab moved")
            try await walk.press("w", keyCode: KeyCode.w, modifiers: .command)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab closed") { window.tabs.count == 1 }
            try await walk.expectAnnounced(NavigationAnnouncements.tabClosedText(selectedName: newTab.titleInfo.baseTitle), "script 7: tab closed")
        }

        /// Script 8: View ▸ Group By ▸ Date Modified → "Grouped by Date modified".
        @Test(arguments: ["en", "de"])
        func groups(language: String) async throws {
            let walk = try await Walkthrough(language: language) { fixture in
                for name in ["one.txt", "two.txt"] { try fixture.file("Documents/\(name)") }
            }
            defer { walk.tearDown() }
            _ = await walk.fixture.environment.menuTarget.perform(.groupByDateModified)?.value
            try await walk.expectAnnounced(NavigationAnnouncements.groupText(.dateModified), "script 8: grouped")
        }

        /// Script 11: ⇧⌘P → "Preview pane shown".
        @Test(arguments: ["en", "de"])
        func previewPane(language: String) async throws {
            let walk = try await Walkthrough(language: language)
            defer { walk.tearDown() }
            let wasShown = RightPaneMode(settings: walk.fixture.app.settings).showsPreview
            _ = await walk.fixture.environment.menuTarget.perform(.viewPreviewPane)?.value
            try await walk.expectAnnounced(NavigationAnnouncements.paneText(.preview, shown: !wasShown), "script 11: preview pane")
        }

        /// Script 12: an item's custom actions (VO-⌘-Space) list Open, Quick Look, Rename, Copy,
        /// Cut, Copy as Path, Move to Trash, Properties and Show Context Menu (Open in New Tab
        /// for folders), in the run's language.
        @Test(arguments: ["en", "de"])
        func customActions(language: String) async throws {
            let walk = try await Walkthrough(language: language) { fixture in
                try fixture.file("Documents/report.txt")
                _ = try fixture.folder("Documents/Projects")
            }
            defer { walk.tearDown() }
            let fixture = walk.fixture
            let browser = try #require(walk.tab.browserView as? BrowserViewController)
            for (name, isFolder) in [("report.txt", false), ("Projects", true)] {
                let id = ItemID(url: fixture.home.appending(path: "Documents/\(name)"))
                try await eventuallyOnMain(timeout: .seconds(5), "\(name) has an element") { browser.accessibilityElement(for: id) != nil }
                let element = try #require(browser.accessibilityElement(for: id) as? NSObject)
                let actions = ((element as? any NSAccessibilityProtocol)?.accessibilityCustomActions() ?? []).map(\.name)
                // A11Y-G008: Quick Look is offered for an item VoiceOver acts on without selecting
                // it (the item is previewed itself).
                var expected: [CommandID] = [.fileOpen, .fileQuickLook, .fileRename, .editCopy, .editCut, .editCopyAsPath, .fileMoveToTrash, .fileProperties,
                                             .windowShowContextMenu]
                if isFolder { expected.append(.fileOpenInNewTab) }
                func offers(_ command: CommandID) -> Bool {
                    let title = AccessibilityWalker.normalized(CommandCatalog.title(of: command))
                    return actions.contains { AccessibilityWalker.normalized($0).hasPrefix(title) || title.hasPrefix(AccessibilityWalker.normalized($0)) }
                }
                for command in expected {
                    #expect(offers(command), "script 12 (\(name)): “\(CommandCatalog.title(of: command))” is a custom action: \(actions)")
                }
                #expect(walk.tab.selection.isEmpty, "script 12 (\(name)): reading the actions selects nothing")
            }
        }
    }
}
