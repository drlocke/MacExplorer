import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Acceptance criteria of the address bar that need the real views: package segments (NAV-006),
/// colon names (NAV-G004), the splitter (NAV-010), chevron choices (NAV-012), drops on segments
/// (NAV-019, NAV-G022), clicks (NAV-020), the text style (NAV-036), AutoSuggest rows (NAV-042,
/// NAV-043, NAV-051, NAV-060, NAV-061, NAV-063, NAV-G024), keyboard access (NAV-095,
/// A11Y-G011) and privacy-protected folders (NAV-151).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct AddressBarAcceptanceTests {
    private func setUp(_ fixture: ChromeFixture, at path: String, width: CGFloat = 900) async throws -> (WindowModel, AddressBarView, NSWindow) {
        fixture.fileSystem.addFolder(fixture.home + "/" + path)
        let window = try await fixture.openWindow(at: path)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(bar, size: NSSize(width: width, height: 28))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        return (window, bar, host)
    }

    private func typed(_ text: String, into bar: AddressBarView) {
        bar.field.stringValue = text
        bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: bar.field))
    }

    // MARK: NAV-006 · Packages

    @Test func insideAPackageTheBreadcrumbShowsThePackageSegmentWithItsIcon() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Apps/Test.app", kind: .package)
        fixture.fileSystem.addFolder(fixture.home + "/Apps/Test.app/Contents")
        let (_, bar, _) = try await setUp(fixture, at: "Apps/Test.app/Contents")
        let breadcrumb = bar.breadcrumb
        let package = try #require(breadcrumb.segmentViews.first { $0.segment.title == "Test.app" })
        #expect(package.showsIcon)
        #expect(breadcrumb.segmentViews.filter(\.showsIcon).count == 1, "only the package segment has an icon")
        await breadcrumb.waitForSegmentIcons()
        #expect(package.icon === FakeLocationIcons.folderImage, "the package's own icon (IconService)")
        #expect(breadcrumb.segmentWidth(package.segment) > breadcrumb.segmentWidth(try #require(breadcrumb.segmentViews.last).segment) - 1,
                "the icon takes room in the segment")
        #expect(package.accessibilityLabel() == "Test.app")
        let rtfd = try #require(BreadcrumbModel(location: fixture.location("Doc.rtfd"), context: fixture.app.breadcrumbContext).currentSegment)
        #expect(BreadcrumbBarView.isPackage(rtfd))
        let plain = try #require(BreadcrumbModel(location: fixture.location("Plain"), context: fixture.app.breadcrumbContext).currentSegment)
        #expect(!BreadcrumbBarView.isPackage(plain))
    }

    // MARK: NAV-G004 · Colon names

    @Test func autoSuggestShowsColonNamesWithASlashAndInsertsTheColonForm() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Colon/Q1:Q2 Folder")
        let (window, _, _) = try await setUp(fixture, at: "Colon")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let rows = await engine.suggestions(for: fixture.home + "/Colon/Q1")
        let row = try #require(rows.first { $0.kind == .folder })
        #expect(row.title == "Q1/Q2 Folder", "the display form")
        #expect(row.insertionText == fixture.home + "/Colon/Q1:Q2 Folder/", "the POSIX form")
    }

    @Test func withDriveLettersOffCColonIsARelativeName() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Drives/C:")
        let (window, bar, _) = try await setUp(fixture, at: "Drives")
        #expect(fixture.app.settings[AppSettings.Keys.advancedInterpretDriveLetters] == false)
        await bar.commit(text: "C:", modifiers: [], reveal: false)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/Drives/C:")
    }

    // MARK: NAV-010 · The address/search splitter

    @Test func draggingTheSplitterStoresTheSearchFieldWidth() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["SplitterHome"])
        let window = try await fixture.openWindow(at: "SplitterHome")
        let bar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(bar, size: NSSize(width: 1100, height: 36))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == 240)
        let splitter = bar.splitter
        let start = splitter.convert(NSPoint(x: splitter.bounds.midX, y: splitter.bounds.midY), to: nil)
        // Dragging 50 pt towards the leading edge widens the search field by 50 pt.
        NSApp.postEvent(Events.mouse(.leftMouseDragged, at: NSPoint(x: start.x - 50, y: start.y), in: host), atStart: false)
        NSApp.postEvent(Events.mouse(.leftMouseUp, at: NSPoint(x: start.x - 50, y: start.y), in: host), atStart: false)
        splitter.mouseDown(with: Events.mouse(.leftMouseDown, at: start, in: host))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.displayedSearchWidth == 290)
        try await eventuallyOnMain("ui.searchField.width is stored") { fixture.app.settings[AppSettings.Keys.uiSearchFieldWidth] == 290 }
        #expect(window.searchFieldWidth == 290)
        // The stored width is clamped like the displayed one (140–600 pt).
        NSApp.postEvent(Events.mouse(.leftMouseDragged, at: NSPoint(x: start.x - 900, y: start.y), in: host), atStart: false)
        NSApp.postEvent(Events.mouse(.leftMouseUp, at: NSPoint(x: start.x - 900, y: start.y), in: host), atStart: false)
        splitter.mouseDown(with: Events.mouse(.leftMouseDown, at: start, in: host))
        try await eventuallyOnMain("the maximum is stored") { fixture.app.settings[AppSettings.Keys.uiSearchFieldWidth] == 600 }
        #expect(bar.addressBar.frame.width >= 200)
    }

    // MARK: NAV-012 · Chevron choices

    @Test func choosingAChevronItemPushesAndCommandChoosingOpensATab() async throws {
        let fixture = try await ChromeFixture.make()
        for name in ["Current", "Other"] { fixture.fileSystem.addFolder(fixture.home + "/Choose/" + name) }
        let (window, bar, _) = try await setUp(fixture, at: "Choose/Current")
        let tab = try #require(window.activeTab)
        let backCount = tab.history.back.count
        let index = try #require(bar.breadcrumb.segmentViews.firstIndex { $0.segment.title == "Choose" })
        bar.breadcrumb.openChevronMenu(after: index)
        try await eventuallyOnMain { bar.breadcrumb.lastMenu?.items.isEmpty == false }
        let menu = try #require(bar.breadcrumb.lastMenu)
        let other = try #require(menu.items.first { $0.title == "Other" })
        let target = try #require(other.target as? BreadcrumbMenuTarget)
        target.choose(other)
        try await eventuallyOnMain("a plain choice navigates the tab") { tab.location.folderURL?.chromePath == fixture.home + "/Choose/Other" }
        #expect(tab.history.back.count == backCount + 1, "one history entry is pushed")
        #expect(window.tabs.count == 1)
        let choice = try #require(other.representedObject as? BreadcrumbMenuTarget.Choice)
        target.onChoose?(choice.location, [.command])
        try await eventuallyOnMain("⌘-choosing opens a new tab") { window.tabs.count == 2 }
    }

    // MARK: NAV-019 · Drop descriptions and the Trash segment

    @Test func hoveringASegmentShowsTheDropDescriptionInBothLanguages() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/note.txt")
        let (window, bar, _) = try await setUp(fixture, at: "Documents")
        let users = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Users" })
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(bar.breadcrumb.dragEntered(users, info: info) == .move)
        #expect(LocalizationOverride.withLanguage("en") { fixture.dependencies.dropDescription.text } == "Move to “Users”")
        // The German wording is ExplorerDesign's OPS-024 caption, shared by every drop target
        // (the HUD and the status bar show the same text).
        let german = LocalizationOverride.withLanguage("de") { fixture.dependencies.dropDescription.text }
        #expect(german == LocalizationOverride.withLanguage("de") { DropDescription(operation: .move, destinationName: "Users").text })
        // D-74: the German caption puts the verb last, exactly like ExplorerDesign's OPS-024 text.
        #expect(german == "Nach „Users“ verschieben")
        #expect(fixture.dependencies.dropStatus.text(forWindow: window.id) != nil, "the status bar gets the same text")
        bar.breadcrumb.dragExited(users)
        #expect(fixture.dependencies.dropDescription.text == nil)
        #expect(fixture.dependencies.dropStatus.text(forWindow: window.id) == nil)
    }

    @Test func droppingOnTheTrashSegmentMovesTheItemToTheTrash() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/old.txt")
        let window = try await fixture.openWindow(at: .trash)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 900, height: 28))
        bar.update()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        let trash = try #require(bar.breadcrumb.segmentViews.first { $0.segment.location == .trash })
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(bar.breadcrumb.dragEntered(trash, info: info) != [])
        #expect(trash.isDropTarget)
        #expect(bar.breadcrumb.performDrop(trash, info: info))
        _ = await bar.breadcrumb.drops.pendingDrop?.value
        try await eventuallyOnMain("the item goes to the (fake) Trash") {
            fixture.fakes.jobs.deleteRequests.contains { $0.items.map(\.chromePath) == [file.url.chromePath] && !$0.permanently }
        }
    }

    // MARK: NAV-G022 · Drops into a drop box

    @Test func droppingOnAWriteOnlySegmentWarnsAndCancelLetsTheDropFail() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/report.pdf")
        fixture.fileSystem.addFolder(fixture.home + "/Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        let (window, bar, _) = try await setUp(fixture, at: "Inbox")
        try await eventuallyOnMain("the folder is known to be write-only") { window.activeTab?.directory?.accessClass == .writeOnly }
        let inbox = try #require(bar.breadcrumb.segmentViews.last)
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(bar.breadcrumb.dragEntered(inbox, info: info) != [])
        fixture.dialogs.dropBoxConfirmed = false
        #expect(!bar.breadcrumb.performDrop(inbox, info: info), "the drop fails at once, so the drag image slides back")
        _ = await bar.breadcrumb.drops.pendingDrop?.value
        guard case .confirmDropBox(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the drop-box warning, got \(fixture.dialogs.callNames)")
            return
        }
        #expect(request.itemCount == 1)
        #expect(fixture.fakes.jobs.intents.isEmpty, "Cancel puts nothing into the folder")
        // OK puts the item in after the warning.
        fixture.dialogs.dropBoxConfirmed = true
        _ = bar.breadcrumb.dragEntered(inbox, info: info)
        #expect(!bar.breadcrumb.performDrop(inbox, info: info))
        _ = await bar.breadcrumb.drops.pendingDrop?.value
        try await eventuallyOnMain("OK starts the job") { !fixture.fakes.jobs.intents.isEmpty }
        // Without the warning setting the drop is accepted at once.
        try await fixture.set(false, for: AppSettings.Keys.filesWarnBeforeDropBox)
        _ = bar.breadcrumb.dragEntered(inbox, info: info)
        #expect(bar.breadcrumb.performDrop(inbox, info: info))
    }

    // MARK: NAV-020 · Clicks without a drag

    @Test func aMouseDownWithLessThanThreePointsOfMovementNavigates() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar, host) = try await setUp(fixture, at: "Documents/Deeper")
        let tab = try #require(window.activeTab)
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let start = documents.convert(NSPoint(x: documents.bounds.midX, y: documents.bounds.midY), to: nil)
        NSApp.postEvent(Events.mouse(.leftMouseDragged, at: NSPoint(x: start.x + 2, y: start.y), in: host), atStart: false)
        NSApp.postEvent(Events.mouse(.leftMouseUp, at: NSPoint(x: start.x + 2, y: start.y), in: host), atStart: false)
        documents.mouseDown(with: Events.mouse(.leftMouseDown, at: start, in: host))
        try await eventuallyOnMain("the click navigates (no drag started)") { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
    }

    // MARK: NAV-036 · The text style

    @Test func theTextStyleFollowsNavigationAndEscapeRestoresTheText() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarStyle.name: .string("text")])
        fixture.folders(["Elsewhere"])
        let (window, bar, _) = try await setUp(fixture, at: "Documents")
        let tab = try #require(window.activeTab)
        #expect(bar.isTextMode)
        await tab.navigate(to: fixture.location("Elsewhere"))
        try await fixture.waitUntilLoaded(tab)
        bar.update()
        #expect(bar.field.stringValue == fixture.home + "/Elsewhere", "navigating updates the text")
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        bar.window?.makeFirstResponder(bar.field)
        bar.field.stringValue = "/typed/but/not/committed"
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(bar.field.stringValue == fixture.home + "/Elsewhere", "⎋ restores the current location's text")
        #expect(browser.calls.contains("focusItemList"))
    }

    // MARK: NAV-042 · Variables

    @Test func autoSuggestShowsTheExpansionOfAVariable() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Library/Application Support")
        let (window, _, _) = try await setUp(fixture, at: "Documents")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let rows = await engine.suggestions(for: "%APPDATA%")
        let action = try #require(rows.first)
        #expect(action.kind == .action)
        #expect(action.detail == "→ " + fixture.home + "/Library/Application Support")
        let partial = await engine.suggestions(for: "%APPD")
        let variable = try #require(partial.first { $0.kind == .variable && $0.title == "%APPDATA%" })
        #expect(variable.detail == "→ " + fixture.home + "/Library/Application Support")
        #expect(engine.expansionLine(for: "plain text") == nil)
        #expect(await engine.suggestions(for: "%APPDATA%").contains { $0.kind == .variable } == false, "a closed variable is not completed again")
    }

    // MARK: NAV-043 · shell:

    @Test func typingShellListsTheKnownNames() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _, _) = try await setUp(fixture, at: "Documents")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let rows = await engine.suggestions(for: "shell:").filter { $0.kind == .shellName }
        #expect(rows.count == min(AddressSuggestionEngine.rowLimit, KnownFolderTable.shellNames.count))
        #expect(rows.allSatisfy { $0.title.hasPrefix("shell:") && $0.insertionText == $0.title })
        let downloads = await engine.suggestions(for: "shell:dow").filter { $0.kind == .shellName }
        #expect(!downloads.isEmpty)
        #expect(downloads.allSatisfy { $0.title.lowercased().hasPrefix("shell:dow") })
    }

    // MARK: NAV-051 · The action row

    @Test func theFirstRowNamesTheActionAndReturnDoesTheSame() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Target"])
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/notes.txt")
        fixture.fakes.applications.schemeHandlers = ["https": .init(url: URL(filePath: "/Applications/Safari.app", directoryHint: .isDirectory),
                                                                    bundleIdentifier: "com.apple.Safari", name: "Safari")]
        var pending: [AddressResolution] = []
        fixture.dependencies.addressResolutionHandler = { resolution, _, _ in
            pending.append(resolution)
            return true
        }
        let (window, bar, _) = try await setUp(fixture, at: "Documents")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        func badge(_ text: String) async -> String? {
            let rows = await engine.suggestions(for: text)
            return rows.first { $0.kind == .action }?.badge
        }
        await withLanguage("en") {
            #expect(await badge(fixture.home + "/Target") == "Open Folder")
            #expect(await badge(file.url.path(percentEncoded: false)) == "Open with TextEdit")
            #expect(await badge("cmd") == "Run in Terminal")
            #expect(await badge("bash -c ls") == "Run “bash” in Terminal")
            #expect(await badge("https://example.com") == "Open in Safari")
        }
        // ↩ does what the row said.
        await bar.commit(text: fixture.home + "/Target", modifiers: [], reveal: false)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/Target")
        await bar.commit(text: file.url.path(percentEncoded: false), modifiers: [], reveal: false)
        try await eventuallyOnMain("the file opens with its app") { fixture.fakes.applications.opened.contains { $0.chromePath == file.url.chromePath } }
        await bar.commit(text: "https://example.com", modifiers: [], reveal: false)
        guard case .openURL(let address)? = pending.last else {
            Issue.record("expected the address to open, got \(pending)")
            return
        }
        #expect(address.host() == "example.com")
        await bar.commit(text: "cmd", modifiers: [], reveal: false)
        guard case .openTerminal? = pending.last else {
            Issue.record("expected the Terminal, got \(pending)")
            return
        }
    }

    // MARK: NAV-060 · Committing a highlighted row

    @Test func returnGoesToTheHighlightedRowAndCommandReturnOpensItInATab() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Alpha")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Beta")
        let (window, bar, _) = try await setUp(fixture, at: "Documents")
        let tab = try #require(window.activeTab)
        bar.beginEditing(text: fixture.home + "/Documents/Al")
        typed(fixture.home + "/Documents/Al", into: bar)
        try await fixture.advance(until: "the list opens") { bar.suggestions.isVisible }
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        while bar.suggestions.selectedIndex == nil || bar.rows[bar.suggestions.selectedIndex ?? 0].kind != .folder {
            #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        }
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(!bar.suggestions.isVisible, "the list closes")
        try await eventuallyOnMain("↩ goes to the row") { tab.location.folderURL?.chromePath == fixture.home + "/Documents/Alpha" }
        try await fixture.waitUntilLoaded(tab)
        // ⌘↩ on a highlighted row opens it in a new tab.
        bar.beginEditing(text: fixture.home + "/Documents/Be")
        typed(fixture.home + "/Documents/Be", into: bar)
        try await fixture.advance(until: "the list opens again") { bar.suggestions.isVisible }
        let secondEditor = try #require(bar.field.currentEditor() as? NSTextView)
        while bar.suggestions.selectedIndex == nil || bar.rows[bar.suggestions.selectedIndex ?? 0].kind != .folder {
            #expect(bar.control(bar.field, textView: secondEditor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        }
        bar.commit(modifiers: [.command], reveal: false)
        #expect(!bar.suggestions.isVisible)
        try await eventuallyOnMain("⌘↩ opens a tab") { window.tabs.count == 2 }
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/Documents/Beta")
    }

    // MARK: NAV-061 · Inline completion

    @Test func rightArrowAcceptsTheCompletionAndTypingReplacesIt() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarInlineCompletion.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/folder")
        let (_, bar, _) = try await setUp(fixture, at: "Documents")
        let base = fixture.home + "/Documents/"
        bar.beginEditing(text: base + "fo")
        typed(base + "fol", into: bar)
        try await fixture.advance(until: "the rest is appended") { bar.field.stringValue == base + "folder/" }
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        // → accepts: the caret goes to the end, the completed text stays.
        editor.moveRight(nil)
        #expect(bar.field.stringValue == base + "folder/")
        #expect(editor.selectedRange == NSRange(location: (base + "folder/" as NSString).length, length: 0))
        // Typing on replaces the selected completion.
        typed(base + "fo", into: bar)
        typed(base + "fol", into: bar)
        try await fixture.advance(until: "appended again") { bar.field.stringValue == base + "folder/" }
        editor.insertText("x", replacementRange: editor.selectedRange())
        #expect(bar.field.stringValue == base + "folx")
    }

    @Test func backspaceAndTheDefaultSettingAppendNothing() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarInlineCompletion.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/folder")
        let (_, bar, _) = try await setUp(fixture, at: "Documents")
        let base = fixture.home + "/Documents/"
        bar.beginEditing(text: base + "fol")
        typed(base + "fold", into: bar)
        try await fixture.advance(until: "the rest is appended") { bar.field.stringValue == base + "folder/" }
        // ⌫ (the text gets shorter) appends nothing.
        typed(base + "fol", into: bar)
        fixture.scheduler.advance(by: 0.2)
        await fixture.settle()
        #expect(bar.field.stringValue == base + "fol")
        // With the setting off (the default) nothing is ever appended.
        let plain = try await ChromeFixture.make()
        plain.fileSystem.addFolder(plain.home + "/Documents/folder")
        #expect(plain.app.settings[AppSettings.Keys.navigationAddressBarInlineCompletion] == false)
        let (_, plainBar, _) = try await setUp(plain, at: "Documents")
        let plainBase = plain.home + "/Documents/"
        plainBar.beginEditing(text: plainBase + "fo")
        typed(plainBase + "fol", into: plainBar)
        try await plain.advance(until: "the suggestions arrive") { plainBar.suggestions.isVisible }
        #expect(plainBar.field.stringValue == plainBase + "fol")
    }

    // MARK: NAV-063 · The history dropdown

    @Test func theHistoryDropdownHasRecentFoldersAndChoosingNavigates() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar, _) = try await setUp(fixture, at: "Music")
        let tab = try #require(window.activeTab)
        _ = fixture.app.stores.addressHistory.record("~/Music", resolvedTarget: fixture.home + "/Music")
        _ = await fixture.app.stores.recentItems.recordNavigation(to: fixture.url("Downloads"), origin: .user)
        let engine = AddressSuggestionEngine(app: fixture.app, tab: tab)
        let rows = await withLanguage("en") { await engine.historyDropdownRows() }
        #expect(rows.first?.kind == .history)
        let header = try #require(rows.first { $0.kind == .header })
        #expect(header.title == "Recent Folders")
        let german = await withLanguage("de") { await engine.historyDropdownRows() }
        #expect(german.first { $0.kind == .header }?.title == "Benutzte Ordner")
        let headerIndex = try #require(rows.firstIndex { $0.kind == .header })
        #expect(rows[(headerIndex + 1)...].contains { $0.kind == .recentFolder && $0.url?.chromePath == fixture.url("Downloads").chromePath })
        // The trailing ▾ opens the same list.
        bar.historyButton.performClick(nil)
        try await eventuallyOnMain("the ▾ button opens the history") { bar.suggestions.isVisible && bar.showsHistoryDropdown }
        let index = try #require(bar.rows.firstIndex { $0.kind == .recentFolder && $0.url?.chromePath == fixture.url("Downloads").chromePath })
        bar.suggestions.onChoose?(index, [])
        try await eventuallyOnMain("choosing an entry navigates") { tab.location.folderURL?.chromePath == fixture.url("Downloads").chromePath }
        #expect(!bar.suggestions.isVisible)
    }

    // MARK: NAV-G024 · Traverse-only folders

    @Test func autoSuggestInATraverseOnlyFolderShowsOnlyAnExactChild() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/t/known/file.txt")
        fixture.fileSystem.setAccessClass(.traverseOnly, for: fixture.home + "/t")
        let (window, _, _) = try await setUp(fixture, at: "Documents")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let partial = await engine.suggestions(for: fixture.home + "/t/kno").filter { $0.kind != .history }
        #expect(partial.isEmpty, "the folder cannot be listed")
        // The exact child is the single row (the action row that opens it; the child row has the same target).
        let exact = await engine.suggestions(for: fixture.home + "/t/known").filter { $0.kind != .history }
        #expect(exact.count == 1)
        #expect(exact.first?.location?.folderURL?.chromePath == fixture.home + "/t/known")
        let child = await engine.completionCandidates(for: fixture.home + "/t/known")
        #expect(child.map(\.title) == ["known"])
    }

    // MARK: NAV-095, A11Y-G011 · The breadcrumb from the keyboard

    @Test func withFullKeyboardAccessArrowsMoveReturnNavigatesAndDownOpensTheMenu() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = true }
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Inner/Sub")
        let (window, bar, host) = try await setUp(fixture, at: "Documents/Inner")
        let tab = try #require(window.activeTab)
        let breadcrumb = bar.breadcrumb
        #expect(breadcrumb.usesSegmentFocus)
        let documents = try #require(breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let inner = try #require(breadcrumb.segmentViews.last)
        #expect(host.makeFirstResponder(documents))
        documents.keyDown(with: Events.key(ChromeKeyCode.rightArrow, window: host))
        #expect(host.firstResponder === inner, "→ moves to the next segment")
        inner.keyDown(with: Events.key(ChromeKeyCode.leftArrow, window: host))
        #expect(host.firstResponder === documents, "← moves back")
        documents.keyDown(with: Events.key(ChromeKeyCode.downArrow, window: host))
        try await eventuallyOnMain("↓ opens the segment's subfolder menu") { breadcrumb.lastMenu?.items.contains { $0.title == "Inner" } == true }
        documents.keyDown(with: Events.key(ChromeKeyCode.returnKey, characters: "\r", window: host))
        try await eventuallyOnMain("↩ navigates to the segment") { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
        #expect(LocalizationOverride.withLanguage("en") { AccessibleControlLabel.hiddenPathComponents.label } == "Show hidden path components")
        #expect(breadcrumb.overflowButton.accessibilityLabel() == AccessibleControlLabel.hiddenPathComponents.label)
    }

    // MARK: NAV-151 · Privacy-protected folders

    @Test func autoSuggestNeverListsAProtectedFolderNoTabShows() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Desktop/Project")
        let (window, _, _) = try await setUp(fixture, at: "Music")
        #expect(fixture.app.fullDiskAccess != .granted)
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        fixture.fileSystem.resetCounters()
        let rows = await engine.suggestions(for: fixture.home + "/Desktop/Pro")
        #expect(!rows.contains { $0.kind == .folder })
        #expect(!fixture.fileSystem.listedFolderPaths.contains(fixture.home + "/Desktop"), "no listing of Desktop")
        #expect(fixture.fileSystem.callCount("accessClass") == 0, "no access check either")
        #expect(!engine.mayList(fixture.home + "/Desktop"))
        #expect(!AddressSuggestionEngine.mayList(fixture.home + "/Desktop/Project", app: fixture.app))
        #expect(AddressSuggestionEngine.mayList(fixture.home + "/Music", app: fixture.app))
        // Once a tab shows the folder (its access was granted) it may be listed.
        window.openTab(at: fixture.location("Desktop"), activate: false)
        #expect(engine.mayList(fixture.home + "/Desktop"))
    }

    @Test func chevronMenusAndDropPanelsNeverLookIntoProtectedFolders() async throws {
        let fixture = try await ChromeFixture.make()
        for path in ["Desktop/Project", "Documents/Work", "Downloads/Setup"] { fixture.fileSystem.addFolder(fixture.home + "/" + path) }
        let window = try await fixture.openWindow(at: "")
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 900, height: 28))
        bar.update()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        #expect(fixture.app.fullDiskAccess != .granted)
        let breadcrumb = bar.breadcrumb
        let home = try #require(breadcrumb.segmentViews.indices.last)
        fixture.fileSystem.resetCounters()
        // The chevron after the home folder lists home's subfolders, the protected ones among them.
        breadcrumb.openChevronMenu(after: home)
        try await eventuallyOnMain("the chevron menu") { breadcrumb.lastMenu?.items.contains { $0.title == "Desktop" } == true }
        #expect(Set(fixture.fileSystem.listedFolderPaths).isSubset(of: [fixture.home]), "only home is listed, never Desktop, Documents or Downloads")
        // Hovering a drag over the same chevron shows the same entries without listing anything more.
        let entries = await breadcrumb.dropEntries(for: .separator(home))
        #expect(entries.map(\.title).contains("Documents"))
        #expect(Set(fixture.fileSystem.listedFolderPaths).isSubset(of: [fixture.home]))
        // A protected folder no tab shows is never listed in the background.
        #expect(!AddressSuggestionEngine.mayList(fixture.home + "/Documents", app: fixture.app))
        #expect(!AddressSuggestionEngine.mayList(fixture.home + "/Downloads/Setup", app: fixture.app))
        #expect(!fixture.fileSystem.listedFolderPaths.contains { $0.hasPrefix(fixture.home + "/Desktop") || $0.hasPrefix(fixture.home + "/Documents") })
    }
}
