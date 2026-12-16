import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The address bar: breadcrumb (NAV-010 … NAV-020, NAV-095, NAV-160), edit mode (NAV-030 …
/// NAV-036), AutoSuggest and history (NAV-060 … NAV-066) and the location icon (NAV-011, NAV-113).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct AddressBarTests {
    private func setUp(_ fixture: ChromeFixture, at path: String, width: CGFloat = 900) async throws -> (WindowModel, AddressBarView) {
        fixture.fileSystem.addFolder(fixture.home + "/" + path)
        let window = try await fixture.openWindow(at: path)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: width, height: 28))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        return (window, bar)
    }

    // MARK: Breadcrumb (NAV-010, NAV-160)

    @Test func segmentsComeFromTheBreadcrumbModel() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let expected = BreadcrumbModel(location: try #require(window.activeTab?.location), context: fixture.app.breadcrumbContext)
        #expect(bar.breadcrumb.segmentViews.map(\.segment.title) == expected.segments.map(\.title))
        #expect(bar.breadcrumb.segmentViews.last?.segment.title == "Documents")
        #expect(bar.breadcrumb.segmentViews.last?.segment.isCurrent == true)
    }

    @Test func accessibilityOfTheBreadcrumb() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await withLanguage("en") { try await setUp(fixture, at: "Documents") }
        let breadcrumb = bar.breadcrumb
        #expect(breadcrumb.accessibilityRole() == .group)
        let segments = breadcrumb.segmentViews
        let last = try #require(segments.last)
        #expect(last.accessibilityRole() == .button)
        #expect(last.accessibilityLabel() == "Documents")
        #expect(last.accessibilityHelp() == "Path component \(segments.count) of \(segments.count)")
        #expect(last.accessibilityIdentifier() == AccessibilityIdentifier.breadcrumbSegment(segments.count - 1))
        let spoken = breadcrumb.spokenPath()
        #expect(spoken.hasPrefix("Documents, in alex"))
        #expect(!spoken.contains("›"))
        let chevron = breadcrumb.chevronViews[segments.count - 2]
        #expect(chevron.isInteractive)
        #expect(chevron.accessibilityRole() == .menuButton)
        #expect(chevron.accessibilityLabel() == LocalizationOverride.withLanguage("en") { AccessibleControlLabel.subfolders(of: "alex").label })
    }

    @Test func clickingASegmentNavigatesAndTheCurrentSegmentRefreshes() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let tab = try #require(window.activeTab)
        let backCount = tab.history.back.count
        let home = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "alex" })
        bar.breadcrumbBar(bar.breadcrumb, open: home.segment.location, modifiers: [], gesture: .primary)
        try await eventuallyOnMain { tab.location.folderURL?.chromePath == fixture.home }
        #expect(tab.history.back.count == backCount + 1)
        try await fixture.waitUntilLoaded(tab)
        bar.update()
        let current = try #require(bar.breadcrumb.segmentViews.last)
        bar.breadcrumbBar(bar.breadcrumb, open: current.segment.location, modifiers: [], gesture: .primary)
        await fixture.settle()
        #expect(tab.history.back.count == backCount + 1)
    }

    @Test func commandAndMiddleClickOpenNewTabsAndOptionCommandANewWindow() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let home = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "alex" })
        bar.breadcrumbBar(bar.breadcrumb, open: home.segment.location, modifiers: [.command], gesture: .commandClick)
        try await eventuallyOnMain { window.tabs.count == 2 }
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home)
        bar.breadcrumbBar(bar.breadcrumb, open: home.segment.location, modifiers: [], gesture: .middleClick)
        try await eventuallyOnMain { window.tabs.count == 3 }
        bar.breadcrumbBar(bar.breadcrumb, open: home.segment.location, modifiers: [.command, .option], gesture: .openInNewWindow)
        try await eventuallyOnMain { fixture.app.windows.count == 2 }
    }

    @Test func segmentTooltipsShowThePathAndTheCommandClickHint() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await withLanguage("en") { try await setUp(fixture, at: "Documents") }
        let last = try #require(bar.breadcrumb.segmentViews.last)
        #expect(last.toolTip == fixture.home + "/Documents\n⌘-click opens in a new tab")
    }

    // MARK: Overflow and menus (NAV-012 … NAV-014)

    @Test func longPathsCollapseIntoTheOverflowButton() async throws {
        let fixture = try await ChromeFixture.make()
        var path = "Deep"
        for index in 1...12 { path += "/Level \(index) with a long name" }
        var current = fixture.home
        for component in path.split(separator: "/") {
            current += "/" + component
            fixture.fileSystem.addFolder(current)
        }
        let (_, bar) = try await setUp(fixture, at: path, width: 700)
        let overflow = try #require(bar.breadcrumb.overflow)
        #expect(overflow.showsOverflowButton)
        #expect(!bar.breadcrumb.overflowButton.isHidden)
        #expect(bar.breadcrumb.rootChevron.isHidden)
        #expect(bar.breadcrumb.segmentViews.last?.isHidden == false)
        #expect(bar.breadcrumb.segmentViews.first?.isHidden == true)
        let menu = bar.breadcrumb.overflowMenu()
        let collapsedTitles = overflow.collapsed.map(\.title)
        #expect(Array(menu.itemTitles.prefix(collapsedTitles.count)) == collapsedTitles)
        #expect(menu.items[collapsedTitles.count].isSeparatorItem)
        bar.setFrameSize(NSSize(width: 4000, height: 28))
        bar.layoutSubtreeIfNeeded()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        #expect(bar.breadcrumb.overflow?.showsOverflowButton == false)
    }

    @Test func rootMenuListsTheTopLevelLocations() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await setUp(fixture, at: "Documents")
        let expected = BreadcrumbModel.rootMenuItems(context: fixture.app.breadcrumbContext, settings: fixture.app.settings).map(\.title)
        #expect(bar.breadcrumb.rootMenu().itemTitles.filter { $0 != "—" } == expected)
    }

    @Test func chevronMenusListSubfoldersInNaturalOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let base = fixture.home + "/Items"
        for name in ["Folder 10", "Folder 2", "Current"] { fixture.fileSystem.addFolder(base + "/" + name) }
        fixture.fileSystem.addFolder(base + "/.hidden", flags: [.hidden])
        fixture.fileSystem.addFile(base + "/file.txt")
        fixture.fileSystem.addFile(base + "/Tool.app", kind: .package)
        let (_, bar) = try await setUp(fixture, at: "Items/Current")
        let index = try #require(bar.breadcrumb.segmentViews.firstIndex { $0.segment.title == "Items" })
        bar.breadcrumb.openChevronMenu(after: index)
        try await eventuallyOnMain { bar.breadcrumb.lastMenu?.items.isEmpty == false }
        let menu = try #require(bar.breadcrumb.lastMenu)
        #expect(menu.itemTitles == ["Current", "Folder 2", "Folder 10"])
        #expect(menu.items[0].attributedTitle != nil)
        #expect(menu.items[1].attributedTitle == nil)
        #expect(fixture.popper.lastMenu === menu)
    }

    @Test func hiddenFoldersOnlyWithShowHiddenItems() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/H/.secret", flags: [.hidden])
        fixture.fileSystem.addFolder(fixture.home + "/H/Visible")
        let loader = SubfolderMenuLoader(app: fixture.app)
        let url = URL(filePath: fixture.home + "/H", directoryHint: .isDirectory)
        guard case .children(let shown, _) = await loader.load(url, showsHidden: true), case .children(let hidden, _) = await loader.load(url, showsHidden: false) else {
            Issue.record("expected children")
            return
        }
        #expect(shown.map(\.title).contains(".secret"))
        #expect(!hidden.map(\.title).contains(".secret"))
    }

    @Test func largeFoldersListAThousandEntriesAndShowAll() async throws {
        let fixture = try await ChromeFixture.make()
        for index in 0..<1_200 { fixture.fileSystem.addFolder(fixture.home + "/Big/Sub \(index)") }
        let loader = SubfolderMenuLoader(app: fixture.app)
        guard case .children(let children, let truncated) = await loader.load(URL(filePath: fixture.home + "/Big"), showsHidden: false) else {
            Issue.record("expected children")
            return
        }
        #expect(children.count == 1_000)
        #expect(truncated)
        let (_, bar) = try await setUp(fixture, at: "Documents")
        let segment = try #require(bar.breadcrumb.segmentViews.last?.segment)
        let menu = LocalizationOverride.withLanguage("en") {
            bar.breadcrumb.subfolderMenu(.children(children, isTruncated: true), folder: URL(filePath: fixture.home + "/Big"), segment: segment, inPath: nil)
        }
        #expect(menu.items.last?.title == "Show All in “Documents”")
    }

    @Test func writeOnlyFoldersShowContentsNotVisible() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Box")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Box")
        let loader = SubfolderMenuLoader(app: fixture.app)
        #expect(await loader.load(URL(filePath: fixture.home + "/Box"), showsHidden: false) == .contentsNotVisible)
        let (_, bar) = try await setUp(fixture, at: "Documents")
        let segment = try #require(bar.breadcrumb.segmentViews.last?.segment)
        let menu = LocalizationOverride.withLanguage("de") {
            bar.breadcrumb.subfolderMenu(.contentsNotVisible, folder: URL(filePath: fixture.home + "/Box"), segment: segment, inPath: nil)
        }
        #expect(menu.itemTitles == ["Inhalt nicht sichtbar"])
        #expect(menu.items.first?.isEnabled == false)
    }

    // MARK: Edit mode (NAV-015, NAV-030 … NAV-032)

    @Test func clickingTheEmptyAreaEntersEditModeWithThePathSelected() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await setUp(fixture, at: "Documents")
        bar.breadcrumbBarRequestsEditMode(bar.breadcrumb)
        #expect(bar.isEditing)
        #expect(!bar.field.isHidden)
        #expect(bar.breadcrumb.isHidden)
        #expect(bar.field.stringValue == fixture.home + "/Documents")
        let editor = try #require(bar.field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: 0, length: (bar.field.stringValue as NSString).length))
        #expect(editor is AddressFieldEditor)
        #expect(!bar.goButton.isHidden)
    }

    @Test func returnNavigatesAndRecordsTheTypedPath() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Target"])
        let (window, bar) = try await setUp(fixture, at: "Documents")
        bar.beginEditing(text: fixture.home + "/Target")
        await bar.commit(text: fixture.home + "/Target", modifiers: [], reveal: false)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/Target")
        #expect(!bar.isEditing)
        #expect(fixture.app.stores.addressHistory.entries.first?.text == fixture.home + "/Target")
    }

    @Test func commandReturnOpensATabAndOptionCommandReturnAWindow() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["NewTab"])
        let (window, bar) = try await setUp(fixture, at: "Documents")
        await bar.commit(text: fixture.home + "/NewTab", modifiers: [.command], reveal: false)
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/NewTab")
        await bar.commit(text: fixture.home + "/NewTab", modifiers: [.command, .option], reveal: false)
        #expect(fixture.app.windows.count == 2)
    }

    @Test func optionReturnOnAFileRevealsIt() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/report.pdf")
        let (window, bar) = try await setUp(fixture, at: "Pictures")
        await bar.commit(text: file.url.path(percentEncoded: false), modifiers: [], reveal: true)
        #expect(window.activeTab?.location.folderURL?.chromePath == fixture.home + "/Documents")
        #expect(fixture.fakes.applications.opened.isEmpty)
    }

    @Test func notFoundShowsTheSheetAndKeepsEditing() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let before = window.activeTab?.location
        let history = fixture.app.stores.addressHistory.entries
        bar.beginEditing(text: "/nowhere/at/all")
        await withLanguage("en") {
            await bar.commit(text: "/nowhere/at/all", modifiers: [], reveal: false)
        }
        guard case .showCantFind(let notFound)? = fixture.dialogs.calls.last else {
            Issue.record("expected the can't-find sheet, got \(fixture.dialogs.callNames)")
            return
        }
        #expect(notFound.input == "/nowhere/at/all")
        #expect(bar.isEditing)
        #expect(bar.field.stringValue == "/nowhere/at/all")
        #expect(bar.showsError)
        #expect(window.activeTab?.location == before)
        // NAV-062: only typed addresses that lead somewhere are recorded.
        #expect(fixture.app.stores.addressHistory.entries == history, "a typed path that was not found is not recorded")
    }

    /// NAV-062: the address history holds typed addresses only; breadcrumb segments, Back,
    /// Forward and Up and the navigation pane navigate without recording an entry.
    @Test func clicksAndTheNavigationButtonsAddNoAddressHistoryEntry() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        fixture.folders(["Documents/Reports"])
        let (window, controller) = try await fixture.paneWindow(at: "Documents/Reports")
        let tab = try #require(window.activeTab)
        let store = fixture.app.stores.addressHistory
        let before = store.entries
        // A breadcrumb segment (Documents).
        let bar = controller.navigationBar.addressBar
        bar.update()
        let documents = try #require(bar.breadcrumb.model?.segments.first { $0.location == fixture.location("Documents") })
        bar.breadcrumbBar(bar.breadcrumb, open: documents.location, modifiers: [], gesture: .primary)
        try await eventuallyOnMain("the segment navigates") { tab.location == fixture.location("Documents") && !tab.isNavigating }
        // Back, Forward and Up.
        let buttons = controller.navigationBar.buttons
        buttons.back.primaryAction?()
        try await eventuallyOnMain("Back") { tab.location == fixture.location("Documents/Reports") && !tab.isNavigating }
        buttons.forward.primaryAction?()
        try await eventuallyOnMain("Forward") { tab.location == fixture.location("Documents") && !tab.isNavigating }
        buttons.up.primaryAction?()
        try await eventuallyOnMain("Up") { tab.location == fixture.location("") && !tab.isNavigating }
        // A navigation-pane row (the Downloads pin).
        let pane = controller.panes.navigationPane
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        let downloads = try await pane.waitForVisibleNode(kind: .pin, title: "Downloads")
        pane.open(downloads, gesture: .primary, modifiers: [])
        try await eventuallyOnMain("the pane navigates") { tab.location == fixture.location("Downloads") && !tab.isNavigating }
        await fixture.settle()
        #expect(store.entries == before, "no click or button recorded an address: \(store.entries.map(\.text))")
        // A typed address is recorded (the store works in this fixture).
        await bar.commit(text: fixture.home + "/Documents", modifiers: [], reveal: false)
        try await eventuallyOnMain("typed and recorded") { store.entries.first?.text == fixture.home + "/Documents" }
    }

    @Test func goToTheSuggestionOfTheCantFindSheetNavigates() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        fixture.dialogs.cantFindGoesToSuggestion = true
        let target = fixture.location("Downloads")
        let suggestion = AddressResolution.NotFound.Suggestion(displayName: "Downloads", target: target, url: fixture.url("Downloads"))
        bar.beginEditing(text: "Downlods")
        await bar.showNotFound(AddressResolution.NotFound(input: "Downlods", suggestion: suggestion))
        #expect(window.activeTab?.location == target, "[Go to “Downloads”] navigates")
        #expect(!bar.isEditing)
    }

    @Test func escapeAndFocusLossRevert() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let browser = RecordingBrowserViewController()
        window.activeTab?.browserView = browser
        bar.beginEditing(text: "/typed")
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(!bar.isEditing)
        #expect(bar.field.stringValue == fixture.home + "/Documents")
        #expect(browser.calls.contains("focusItemList"))
        bar.beginEditing(text: "/typed again")
        bar.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: bar.field,
                                                  userInfo: ["NSTextMovement": NSTextMovement.other.rawValue]))
        #expect(!bar.isEditing)
    }

    @Test func textStyleKeepsTheFieldVisibleAndRefusesDrops() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarStyle.name: .string("text")])
        let (_, bar) = try await setUp(fixture, at: "Documents")
        #expect(bar.isTextMode)
        #expect(!bar.field.isHidden)
        #expect(bar.breadcrumb.isHidden)
        #expect(bar.field.stringValue == fixture.home + "/Documents")
        #expect(bar.breadcrumb.textModeRefusesDrops)
    }

    // MARK: Location icon (NAV-011, NAV-113)

    @Test func locationIconEditsOnClickAndShowsThePathMenuOnCommandClick() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar) = try await setUp(fixture, at: "Documents")
        bar.locationIcon.onClick?()
        #expect(bar.isEditing)
        bar.endEditing()
        let menu = try #require(bar.showPathMenu())
        let model = BreadcrumbModel(location: try #require(window.activeTab?.location), context: fixture.app.breadcrumbContext)
        #expect(menu.itemTitles == model.segments.reversed().map(\.title))
        #expect(bar.locationIcon.fileURL?.chromePath == fixture.home + "/Documents")
        let item = BreadcrumbSegmentView.pasteboardItem(for: fixture.url("Documents"))
        #expect(item.types.contains(.fileURL) && item.types.contains(.string))
    }

    @Test func virtualLocationsHaveNoDraggableIcon() async throws {
        let fixture = try await ChromeFixture.make()
        let window = try await fixture.openWindow(at: .home)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 700, height: 28))
        bar.update()
        #expect(bar.locationIcon.fileURL == nil)
        #expect(bar.locationIcon.image?.isTemplate == true)
    }

    // MARK: Context menu (NAV-017)

    @Test func segmentMenuFollowsAppendixA() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await setUp(fixture, at: "Documents")
        let current = try #require(bar.breadcrumb.segmentViews.last)
        let parent = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "alex" })
        let currentMenu = LocalizationOverride.withLanguage("en") {
            bar.showContextMenu(for: current.segment, invocation: .keyboard(anchorRect: .zero, modifierFlags: []), in: current)
        }
        #expect(!currentMenu.visibleTitles.contains("Open Folder Location"))
        #expect(currentMenu.visibleTitles.contains("Copy Address"))
        #expect(currentMenu.visibleTitles.last == "Delete Address Bar History")
        let parentMenu = LocalizationOverride.withLanguage("en") {
            bar.showContextMenu(for: parent.segment, invocation: .keyboard(anchorRect: .zero, modifierFlags: []), in: parent)
        }
        #expect(parentMenu.visibleTitles.contains("Open Folder Location"))
        #expect(Array(parentMenu.visibleTitles.prefix(2)) == ["Open in New Tab", "Open in New Window"])
        let source = try #require(bar.menus.lastSource)
        #expect(source.perform(.addressCopyAddress, payload: nil))
        try await eventuallyOnMain { fixture.log.last(.addressCopyAddress) != nil }
        #expect(fixture.log.last(.addressCopyAddress)?.clickedLocation == parent.segment.location)
        let german = LocalizationOverride.withLanguage("de") {
            bar.showContextMenu(for: parent.segment, invocation: .keyboard(anchorRect: .zero, modifierFlags: []), in: parent)
        }
        #expect(german.visibleTitles.contains("Adresse kopieren"))
        #expect(german.visibleTitles.contains("Adressleistenverlauf löschen"))
    }

    // MARK: Drops on segments (NAV-019)

    @Test func dropsOnAncestorSegmentsMoveAndOwnSegmentsRefuse() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/Sub/a.txt")
        let (_, bar) = try await setUp(fixture, at: "Documents/Sub")
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(bar.breadcrumb.dragEntered(documents, info: info) == .move)
        #expect(documents.isDropTarget)
        bar.breadcrumb.dragExited(documents)
        let folder = URL(filePath: fixture.home + "/Documents/Sub", directoryHint: .isDirectory)
        let second = TestPasteboard()
        let folderDrag = FakeDraggingInfo.files([folder], pasteboard: second.pasteboard)
        let own = try #require(bar.breadcrumb.segmentViews.last)
        #expect(bar.breadcrumb.dragUpdated(own, info: folderDrag) == [])
        #expect(!own.isDropTarget)
        #expect(bar.breadcrumb.performDrop(documents, info: info))
        try await eventuallyOnMain { !fixture.fakes.jobs.intents.isEmpty }
        guard case .move(_, let destination) = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move")
            return
        }
        #expect(destination.chromePath == fixture.home + "/Documents")
    }

    @Test func hoveringAChevronDuringADragOpensItsFoldersAsDropTargets() async throws {
        let fixture = try await ChromeFixture.make()
        for name in ["Current", "Invoices", "Reports"] { fixture.fileSystem.addFolder(fixture.home + "/Items/" + name) }
        let file = fixture.fileSystem.addFile(fixture.home + "/Items/Current/a.txt")
        let (_, bar) = try await setUp(fixture, at: "Items/Current")
        let breadcrumb = bar.breadcrumb
        let index = try #require(breadcrumb.segmentViews.firstIndex { $0.segment.title == "Items" })
        let chevron = breadcrumb.chevronViews[index]
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(chevron.draggingEntered(info) == [], "the chevron itself takes no drop")
        fixture.scheduler.advance(by: BreadcrumbDropPanel.hoverDelay - 0.1)
        #expect(breadcrumb.dropPanel == nil, "not before the hover delay")
        fixture.scheduler.advance(by: 0.2)
        await breadcrumb.waitForDropPanel()
        let panel = try #require(breadcrumb.dropPanel)
        #expect(panel.rows.map(\.entry.title) == ["Current", "Invoices", "Reports"])
        #expect(chevron.isOpen)
        let invoices = panel.rows[1]
        chevron.draggingExited(info)
        #expect(invoices.draggingEntered(info) == .move, "AppKit sends the exit from the chevron before the entry into the row")
        #expect(invoices.isDropTarget)
        fixture.scheduler.advance(by: BreadcrumbDropPanel.closeDelay + 0.1)
        #expect(breadcrumb.dropPanel === panel, "the pointer is in the panel")
        #expect(invoices.performDragOperation(info))
        #expect(breadcrumb.dropPanel == nil, "the panel closes with the drop")
        #expect(!chevron.isOpen)
        try await eventuallyOnMain { !fixture.fakes.jobs.intents.isEmpty }
        guard case .move(_, let destination) = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move")
            return
        }
        #expect(destination.chromePath == fixture.home + "/Items/Invoices")
    }

    @Test func theDropPanelClosesWhenTheDragLeavesAndIgnoresTabDrags() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Items/Current")
        let file = fixture.fileSystem.addFile(fixture.home + "/Items/Current/a.txt")
        let (_, bar) = try await setUp(fixture, at: "Items/Current")
        let breadcrumb = bar.breadcrumb
        let index = try #require(breadcrumb.segmentViews.firstIndex { $0.segment.title == "Items" })
        let chevron = breadcrumb.chevronViews[index]
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        _ = chevron.draggingEntered(info)
        chevron.draggingExited(info)
        fixture.scheduler.advance(by: 1)
        await breadcrumb.waitForDropPanel()
        #expect(breadcrumb.dropPanel == nil, "leaving before the delay cancels it")
        _ = chevron.draggingEntered(info)
        fixture.scheduler.advance(by: BreadcrumbDropPanel.hoverDelay + 0.1)
        await breadcrumb.waitForDropPanel()
        #expect(breadcrumb.dropPanel != nil)
        chevron.draggingExited(info)
        fixture.scheduler.advance(by: BreadcrumbDropPanel.closeDelay + 0.1)
        #expect(breadcrumb.dropPanel == nil, "closed shortly after the pointer left")
        let tabPasteboard = TestPasteboard()
        tabPasteboard.pasteboard.setString(UUID().uuidString, forType: DragPasteboard.tabType)
        _ = chevron.draggingEntered(FakeDraggingInfo(pasteboard: tabPasteboard.pasteboard))
        fixture.scheduler.advance(by: 1)
        await breadcrumb.waitForDropPanel()
        #expect(breadcrumb.dropPanel == nil, "tab drags open no folder list")
        let overflowEntries = await breadcrumb.dropEntries(for: .root)
        #expect(overflowEntries.map(\.title) == BreadcrumbModel.rootMenuItems(context: fixture.app.breadcrumbContext, settings: fixture.app.settings).map(\.title))
    }

    // MARK: AutoSuggest (NAV-060 … NAV-066)

    @Test func suggestionsListMatchingChildrenFoldersFirst() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/S/folder")
        fixture.fileSystem.addFile(fixture.home + "/S/food.txt")
        fixture.fileSystem.addFile(fixture.home + "/S/bar")
        fixture.fileSystem.addFile(fixture.home + "/S/.foxy", flags: [.hidden])
        let (window, _) = try await setUp(fixture, at: "S")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let rows = await engine.suggestions(for: fixture.home + "/S/fo")
        let children = rows.filter { $0.kind == .folder || $0.kind == .file }
        #expect(children.map(\.title) == ["folder", "food.txt"])
        #expect(children.first?.insertionText == fixture.home + "/S/folder/")
        #expect(rows.count <= AddressSuggestionEngine.rowLimit)
        let dotted = await engine.suggestions(for: fixture.home + "/S/.fo")
        #expect(dotted.contains { $0.title == ".foxy" })
        let relative = await engine.suggestions(for: "fo")
        #expect(relative.contains { $0.title == "folder" })
    }

    @Test func doubleBackslashListsTheDiscoveredComputers() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await setUp(fixture, at: "Documents")
        fixture.fakes.networkBrowser.setHosts([
            .init(id: "nas", name: "NAS", category: .computer, symbolName: "server.rack", hostNames: ["nas.local"]),
            .init(id: "mini", name: "Alex’s Mac mini", category: .computer, symbolName: "macmini", hostNames: ["mini.local"]),
            .init(id: "printer", name: "Printer", category: .printers, symbolName: "printer", hostNames: ["printer.local"]),
        ])
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        var changes = 0
        engine.onHostsChanged = { changes += 1 }
        engine.beginSession()
        #expect(!engine.isBrowsingNetwork)
        _ = await engine.suggestions(for: "\\\\")
        #expect(engine.isBrowsingNetwork, "typing \\\\ starts the discovery")
        try await eventuallyOnMain("hosts arrive") { fixture.app.network.hosts.count == 3 && changes > 0 }
        let rows = await engine.suggestions(for: "\\\\n")
        let hosts = rows.filter { $0.kind == .host }
        #expect(hosts.map(\.title) == ["NAS"])
        #expect(hosts.first?.insertionText == "\\\\nas")
        #expect(hosts.first?.detail == "\\\\nas")
        #expect(await engine.suggestions(for: "smb://n").filter { $0.kind == .host }.first?.insertionText == "smb://nas", "the typed style is kept")
        #expect(hosts.first?.badge == loc("address.suggestion.badge.computer"))
        guard case .networkHost(let host)? = hosts.first?.location else {
            Issue.record("the row opens the computer")
            return
        }
        #expect(host.name == "NAS" && host.hostName == "nas.local")
        let all = await engine.suggestions(for: "\\\\").filter { $0.kind == .host }.map(\.title)
        #expect(Set(all) == ["NAS", "Alex’s Mac mini"], "devices without file sharing are left out")
        #expect(await engine.suggestions(for: "\\\\nas\\share").allSatisfy { $0.kind != .host }, "a share path is not a computer name")
        #expect(engine.hostRows(for: "/Users") == nil)
        engine.endSession()
        #expect(!engine.isBrowsingNetwork)
        try await eventuallyOnMain("discovery stops") { fixture.fakes.networkBrowser.receivedCalls.last == "stop" }
    }

    @Test func historyAndRecentFoldersFeedTheDropdown() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _) = try await setUp(fixture, at: "Documents")
        _ = fixture.app.stores.addressHistory.record("~/Documents", resolvedTarget: fixture.home + "/Documents")
        let engine = AddressSuggestionEngine(app: fixture.app, tab: window.activeTab)
        let typed = await engine.suggestions(for: "~/Do")
        #expect(typed.contains { $0.kind == .history && $0.title == "~/Documents" })
        let dropdown = await engine.historyDropdownRows()
        #expect(dropdown.first?.kind == .history)
        #expect(dropdown.first?.title == "~/Documents")
    }

    @Test func turningSuggestionsOffStillShowsTheHistory() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarSuggestions.name: .bool(false)])
        let (_, bar) = try await setUp(fixture, at: "Documents")
        _ = fixture.app.stores.addressHistory.record("/tmp", resolvedTarget: "/tmp")
        bar.beginEditing(text: fixture.home + "/Do")
        bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: bar.field))
        fixture.scheduler.advance(by: 0.1)
        await fixture.settle()
        #expect(!bar.suggestions.isVisible)
        bar.toggleHistory()
        try await eventuallyOnMain { bar.suggestions.isVisible }
        #expect(bar.showsHistoryDropdown)
        bar.toggleHistory()
        #expect(!bar.suggestions.isVisible)
    }

    @Test func downArrowPutsTheRowTextIntoTheField() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Alpha")
        let (window, bar) = try await setUp(fixture, at: "Documents")
        fixture.app.keyWindowID = window.id
        bar.beginEditing(text: fixture.home + "/Documents/Al")
        bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: bar.field))
        try await fixture.advance(until: "debounced work") { bar.suggestions.isVisible }
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.moveDown(_:))))
        #expect(bar.field.stringValue == fixture.home + "/Documents/Alpha/")
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        #expect(!bar.suggestions.isVisible)
        #expect(bar.isEditing)
        fixture.scheduler.advance(by: 1)
        #expect(fixture.fakes.announcements.texts.contains { $0.contains("suggestion") || $0.contains("Vorschl") })
    }

    @Test func inlineCompletionAppendsTheRestSelected() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarInlineCompletion.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/folder")
        let (_, bar) = try await setUp(fixture, at: "Documents")
        let typed = fixture.home + "/Documents/fol"
        bar.beginEditing(text: fixture.home + "/Documents/fo")
        bar.field.stringValue = typed
        bar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: bar.field))
        try await fixture.advance(until: "debounced work") { bar.field.stringValue == fixture.home + "/Documents/folder/" }
        let editor = try #require(bar.field.currentEditor())
        #expect(editor.selectedRange == NSRange(location: (typed as NSString).length, length: 4))
    }

    @Test func tabCompletionCompletesTheCommonPrefixThenCycles() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarTabCompletion.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/project-a")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/project-b")
        let (_, bar) = try await setUp(fixture, at: "Documents")
        bar.beginEditing(text: fixture.home + "/Documents/pro")
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        try await eventuallyOnMain { bar.field.stringValue == fixture.home + "/Documents/project-" }
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        #expect(bar.field.stringValue == fixture.home + "/Documents/project-a/")
    }

    @Test func tabLeavesTheFieldWithoutTabCompletion() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar) = try await setUp(fixture, at: "Documents")
        bar.beginEditing()
        let editor = try #require(bar.field.currentEditor() as? NSTextView)
        #expect(!bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
    }

    // MARK: Progress (NAV-022)

    @Test func progressLineAppearsAfter300Milliseconds() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Slow"])
        let (window, bar) = try await setUp(fixture, at: "Documents")
        let gate = fixture.fileSystem.holdListing(of: fixture.home + "/Slow")
        let tab = try #require(window.activeTab)
        let navigation = Task { await tab.navigate(to: fixture.location("Slow")) }
        try await eventuallyOnMain { tab.isNavigating }
        bar.update()
        #expect(!bar.progressLine.isAnimating)
        fixture.scheduler.advance(by: 0.31)
        #expect(bar.progressLine.isAnimating)
        gate.open()
        _ = await navigation.value
        try await eventuallyOnMain { !tab.isNavigating }
        bar.update()
        #expect(!bar.progressLine.isAnimating)
    }

    @Test func trailingChevronOnlyWhenTheCurrentFolderHasSubfolders() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Flat/only.txt")
        let (window, bar) = try await setUp(fixture, at: "Flat")
        await fixture.settle()
        #expect(!bar.breadcrumb.showsChevron(after: bar.breadcrumb.segmentViews.count - 1))
        fixture.fileSystem.addFolder(fixture.home + "/Nested/Child")
        let tab = try #require(window.activeTab)
        await tab.navigate(to: fixture.location("Nested"))
        try await fixture.waitUntilLoaded(tab)
        bar.update()
        try await eventuallyOnMain { bar.breadcrumb.showsChevron(after: bar.breadcrumb.segmentViews.count - 1) }
    }

    @Test func thisMacHasATrailingChevronWithItsFoldersAndVolumes() async throws {
        let fixture = try await ChromeFixture.make()
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: "/Volumes/USB", uuid: "USB", kind: .usbDrive)
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", uuid: "NET", kind: .network, fileSystemType: "smbfs")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [share, usb])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 2 }
        let window = try await fixture.openWindow(at: .thisMac)
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(bar, size: NSSize(width: 900, height: 28))
        bar.update()
        bar.layoutSubtreeIfNeeded()
        let last = bar.breadcrumb.segmentViews.count - 1
        #expect(bar.breadcrumb.segmentViews.last?.segment.location == .thisMac)
        #expect(bar.breadcrumb.showsChevron(after: last), "This Mac always lists its folders and drives (This PC ›)")
        bar.breadcrumb.openChevronMenu(after: last)
        let menu = try #require(bar.breadcrumb.lastMenu)
        let titles = menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
        let context = fixture.app.breadcrumbContext
        let folders = ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"].map { context.displayName(ofFolder: fixture.home + "/" + $0) }
        #expect(titles == folders + ["—", "USB", "share"], "folders, then local volumes before network volumes")
    }

    // MARK: Cloud status (NAV-021)

    @Test func cloudFoldersShowTheirSyncStateAtTheTrailingEnd() async throws {
        let fixture = try await ChromeFixture.make { fakes, root in
            let drive = root + "/Users/alex/Library/CloudStorage/OneDrive-Personal"
            fakes.fileSystem.addFolder(drive + "/Work")
            fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: drive, name: "OneDrive")], iCloudDrive: nil)
            fakes.cloud.setProvider("OneDrive", forFolder: drive)
            fakes.cloud.setSyncState(.init(availability: .syncing, isUploading: true), forFolder: drive + "/Work")
        }
        try await eventuallyOnMain("cloud roots load") { !fixture.app.cloudRoots.isEmpty }
        let (window, bar) = try await setUp(fixture, at: "Library/CloudStorage/OneDrive-Personal/Work")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the sync state arrives") { tab.folderSyncState?.kind == .uploading }
        bar.update()
        bar.layoutSubtreeIfNeeded()
        #expect(!bar.syncButton.isHidden)
        #expect(bar.shownSyncState?.symbolName == "icloud.and.arrow.up")
        #expect(bar.syncButton.frame.maxX <= bar.historyButton.frame.minX + 0.5, "before the history ▾ at the trailing end")
        #expect(bar.breadcrumb.frame.maxX <= bar.syncButton.frame.minX + 0.5)
        let label = try #require(bar.syncButton.accessibilityLabel())
        #expect(label == tab.folderSyncState?.accessibilityLabel, "“Sync status: …” (resolved in the process language)")
        bar.showSyncPopover()
        let content = try #require(bar.syncPopover?.contentViewController as? SyncStatusViewController)
        _ = content.view
        #expect(content.textField.stringValue == tab.folderSyncState?.detailText)
        #expect(content.storageButton == nil, "Manage iCloud Storage… is for iCloud Drive only")
        await tab.navigate(to: fixture.location("Documents"))
        try await eventuallyOnMain("no indicator outside cloud folders") { tab.folderSyncState == nil }
        bar.update()
        #expect(bar.syncButton.isHidden)
    }

    @Test func iCloudDriveOffersManageICloudStorage() async throws {
        let fixture = try await ChromeFixture.make { fakes, root in
            let drive = root + "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs"
            fakes.fileSystem.addFolder(drive + "/Notes")
            fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: drive, name: "iCloud Drive")], iCloudDrive: URL(filePath: drive))
            fakes.cloud.setProvider("iCloud Drive", forFolder: drive)
            fakes.cloud.setSyncState(.init(availability: .available), forFolder: drive + "/Notes")
        }
        try await eventuallyOnMain("cloud roots load") { !fixture.app.cloudRoots.isEmpty }
        let (window, bar) = try await setUp(fixture, at: "Library/Mobile Documents/com~apple~CloudDocs/Notes")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the sync state arrives") { tab.folderSyncState != nil }
        bar.update()
        #expect(bar.shownSyncState?.symbolName == "icloud")
        bar.showSyncPopover()
        let content = try #require(bar.syncPopover?.contentViewController as? SyncStatusViewController)
        _ = content.view
        let button = try #require(content.storageButton)
        #expect(button.title == FolderSyncState.manageICloudStorageTitle)
        button.performClick(button)
        try await eventuallyOnMain("System Settings opens") {
            fixture.fakes.applications.openedAddresses.contains(FolderSyncState.iCloudStorageSettingsURL!)
        }
    }
}
