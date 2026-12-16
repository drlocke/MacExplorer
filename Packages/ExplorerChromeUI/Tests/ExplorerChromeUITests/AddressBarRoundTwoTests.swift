import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Address-bar criteria of the second acceptance round: folder-reference drags of the location
/// icon, the segments and tabs (NAV-011, NAV-020, TAB-082), drops whose contents are read inside
/// the drag callback (OPS-007), the ⌘-click path menu, ⌦ on a history row (NAV-064), what
/// records address history (NAV-062), ⌃-click on segments (A11Y-G113), the chevrons' hit areas
/// (A11Y-G130), a refused ⇥ completion (A11Y-G121) and the fields' own undo (OPS-111).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct AddressBarRoundTwoTests {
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

    /// Puts a drag's pasteboard item on the test pasteboard and returns dragging info for it.
    private func draggingInfo(_ item: NSDraggingItem, fixture: ChromeFixture) throws -> FakeDraggingInfo {
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        let writer = try #require(item.item as? NSPasteboardItem)
        pasteboard.writeObjects([writer])
        let info = FakeDraggingInfo(pasteboard: pasteboard)
        // The sources of folder-reference drags offer copy and link only.
        info.draggingSourceOperationMask = TabProxyDragSource.operationMask
        return info
    }

    // MARK: NAV-011, NAV-020, TAB-082 · Folder-reference drags

    @Test func theLocationIconSegmentsAndTabsDragFolderReferences() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar, _) = try await setUp(fixture, at: "Documents/Projects")
        let icon = try #require(bar.locationIcon.draggingItem())
        let iconItem = try #require(icon.item as? NSPasteboardItem)
        #expect(iconItem.types.contains(DragPasteboard.folderReferenceType), "the icon drags a folder reference")
        #expect(iconItem.types.contains(.fileURL))
        #expect(iconItem.string(forType: .string) == fixture.home + "/Documents/Projects/", "text fields get the POSIX path")
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let segment = try #require(documents.draggingItem())
        #expect((segment.item as? NSPasteboardItem)?.types.contains(DragPasteboard.folderReferenceType) == true, "segments drag folder references")
        // A tab's proxy drag is a folder reference that MacExplorer's own targets refuse.
        let tab = try #require(window.activeTab)
        let proxy = TabProxyDrag.pasteboardItem(url: fixture.url("Documents/Projects"), tabID: tab.id)
        #expect(proxy.types.contains(DragPasteboard.tabType))
        #expect(proxy.types.contains(DragPasteboard.folderReferenceType))
        // Virtual locations have nothing to drag.
        let home = try await fixture.openWindow(at: .home)
        let homeBar = AddressBarView(windowModel: home, dependencies: fixture.dependencies)
        fixture.host(homeBar, size: NSSize(width: 700, height: 28))
        homeBar.update()
        #expect(homeBar.locationIcon.draggingItem() == nil)
    }

    @Test func droppingTheLocationIconOnATabCreatesAnAliasAndOptionMakesACopy() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Music"])
        let (window, bar, _) = try await setUp(fixture, at: "Documents/Projects")
        let music = window.openTab(at: fixture.location("Music"), activate: false)
        try await fixture.waitUntilLoaded(music)
        let strip = fixture.makeStrip(window)
        let musicView = try #require(strip.view(for: music.id))
        let info = try draggingInfo(try #require(bar.locationIcon.draggingItem()), fixture: fixture)
        // A plain drop creates an alias (the drop description says so), never a move.
        #expect(strip.tabViewDraggingEntered(musicView, info: info) == .link)
        #expect(LocalizationOverride.withLanguage("en") { fixture.dependencies.dropDescription.text } == "Create Alias in “Music”")
        for flags: NSEvent.ModifierFlags in [.command, .shift] {
            fixture.events.modifierFlags = flags
            #expect(strip.tabViewDraggingUpdated(musicView, info: info) == .link, "\(flags) never moves the folder")
        }
        // ⌥ copies.
        fixture.events.modifierFlags = .option
        #expect(strip.tabViewDraggingUpdated(musicView, info: info) == .copy)
        fixture.events.modifierFlags = []
        #expect(strip.tabViewDraggingUpdated(musicView, info: info) == .link)
        #expect(strip.tabViewPerformDrop(musicView, info: info))
        _ = await strip.drops.pendingDrop?.value
        try await eventuallyOnMain("the alias job starts") {
            guard case .createAliases(let targets, let folder, _)? = fixture.fakes.jobs.intents.last else { return false }
            return targets.map(\.chromePath) == [fixture.home + "/Documents/Projects"] && folder?.chromePath == fixture.home + "/Music"
        }
        // A segment dropped on a segment of its own folder's ancestors makes an alias there too.
        let segmentInfo = try draggingInfo(try #require(bar.breadcrumb.segmentViews.last?.draggingItem()), fixture: fixture)
        let users = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Users" })
        #expect(bar.breadcrumb.dragEntered(users, info: segmentInfo) == .link)
        bar.breadcrumb.dragExited(users)
    }

    @Test func aDraggedTabIsRefusedByEveryChromeTarget() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Other"])
        let (window, bar, _) = try await setUp(fixture, at: "Documents/Inner")
        let other = window.openTab(at: fixture.location("Other"), activate: false)
        try await fixture.waitUntilLoaded(other)
        let strip = fixture.makeStrip(window)
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([TabProxyDrag.pasteboardItem(url: fixture.url("Documents/Inner"), tabID: try #require(window.activeTab?.id))])
        let info = FakeDraggingInfo(pasteboard: pasteboard)
        info.draggingSourceOperationMask = TabProxyDragSource.operationMask
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        #expect(bar.breadcrumb.dragEntered(documents, info: info) == [])
        #expect(strip.tabViewDraggingEntered(try #require(strip.view(for: other.id)), info: info) == [])
        #expect(!bar.breadcrumb.performDrop(documents, info: info))
    }

    // MARK: OPS-007 · Drops read their contents inside the drag callback

    @Test func aDropReadsItsContentsBeforePerformDragOperationReturns() async throws {
        let fixture = try await ChromeFixture.make()
        let file = fixture.fileSystem.addFile(fixture.home + "/Documents/Inner/drop.txt")
        let (_, bar, _) = try await setUp(fixture, at: "Documents/Inner")
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let info = FakeDraggingInfo.files([file.url], pasteboard: fixture.testPasteboard.pasteboard)
        #expect(bar.breadcrumb.dragEntered(documents, info: info) == .move)
        #expect(bar.breadcrumb.performDrop(documents, info: info))
        // The drag is over: AppKit no longer lets the pasteboard's promises be received, and the
        // pasteboard may be reused. The drop already holds its contents.
        fixture.testPasteboard.pasteboard.clearContents()
        _ = await bar.breadcrumb.drops.pendingDrop?.value
        try await eventuallyOnMain("the move runs with the dragged file") {
            fixture.fakes.jobs.intents.contains { intent in
                if case .move(let items, let folder) = intent {
                    return items.map(\.chromePath) == [file.url.chromePath] && folder.chromePath == fixture.home + "/Documents"
                }
                return false
            }
        }
    }

    // MARK: NAV-011, NAV-113 · The ⌘-click path menu

    @Test func choosingAnEntryOfThePathMenuNavigatesAndCommandOpensATab() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar, _) = try await setUp(fixture, at: "Documents/Deep")
        let tab = try #require(window.activeTab)
        let menu = try #require(bar.showPathMenu())
        let documents = try #require(menu.items.first { $0.title == "Documents" })
        let target = try #require(documents.target as? BreadcrumbMenuTarget)
        target.choose(documents)
        try await eventuallyOnMain("the tab shows the chosen folder") { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
        #expect(window.tabs.count == 1)
        let menuAgain = try #require(bar.showPathMenu())
        let users = try #require(menuAgain.items.first { $0.title == "Users" })
        let choice = try #require(users.representedObject as? BreadcrumbMenuTarget.Choice)
        try #require(users.target as? BreadcrumbMenuTarget).onChoose?(choice.location, [.command])
        try await eventuallyOnMain("⌘ opens the folder in a new tab") { window.tabs.count == 2 }
    }

    // MARK: NAV-064 · ⌦ on a history row

    @Test func forwardDeleteOnAHighlightedHistoryRowRemovesOnlyThatEntry() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Music", "Pictures"])
        let (_, bar, _) = try await setUp(fixture, at: "Documents")
        let store = fixture.app.stores.addressHistory
        _ = store.record("~/Music", resolvedTarget: fixture.home + "/Music")
        _ = store.record("~/Pictures", resolvedTarget: fixture.home + "/Pictures")
        try await eventuallyOnMain("both entries are stored") { store.entries.count == 2 }
        bar.toggleHistory()
        try await eventuallyOnMain("the history list opens") { bar.suggestions.isVisible && bar.showsHistoryDropdown }
        let musicRow = try #require(bar.rows.firstIndex { $0.historyText == "~/Music" })
        let rowCount = bar.rows.count
        while bar.suggestions.selectedIndex != musicRow {
            bar.suggestions.moveSelection(down: true)
            if bar.suggestions.selectedIndex == nil { break }
        }
        #expect(bar.suggestions.selectedIndex == musicRow)
        let editor = (bar.field.currentEditor() as? NSTextView) ?? NSTextView()
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.deleteForward(_:))))
        try await eventuallyOnMain("only that entry is removed") { store.entries.map(\.text) == ["~/Pictures"] }
        #expect(bar.rows.count == rowCount - 1)
        #expect(!bar.rows.contains { $0.historyText == "~/Music" })
        #expect(bar.suggestions.isVisible, "the list stays open")
    }

    // MARK: NAV-062 · What records address history

    @Test func onlySuccessfulTypedCommitsRecordAddressHistory() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Deep", "Music", "Pictures"])
        let window = try await fixture.openWindow(at: "Documents/Deep")
        let tab = try #require(window.activeTab)
        let navigationBar = NavigationBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(navigationBar, size: NSSize(width: 1_000, height: 36))
        let bar = navigationBar.addressBar
        bar.update()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        let store = fixture.app.stores.addressHistory
        #expect(store.entries.isEmpty)
        // A click on a segment.
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        #expect(documents.accessibilityPerformPress())
        try await eventuallyOnMain("the segment navigates") { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
        // Back, Forward and Up.
        navigationBar.buttons.back.primaryAction?()
        try await eventuallyOnMain("Back") { tab.location.folderURL?.chromePath == fixture.home + "/Documents/Deep" }
        navigationBar.buttons.forward.primaryAction?()
        try await eventuallyOnMain("Forward") { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
        navigationBar.buttons.up.primaryAction?()
        try await eventuallyOnMain("Up") { tab.location.folderURL?.chromePath == fixture.home }
        // A navigation-pane click and a Go menu destination navigate the tab directly.
        let pane = NavigationPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(pane.view, size: NSSize(width: 260, height: 600))
        pane.setActive(true)
        await pane.tree.waitUntilReady()
        try await eventuallyOnMain("tree rows") { !pane.tree.rootNodes.isEmpty }
        if let node = pane.tree.rootNodes.first(where: { $0.location != nil && $0.isSelectable }) {
            pane.navigate(to: node)
            try await eventuallyOnMain("the tree navigates") { tab.location.isSameLocation(as: try #require(node.location)) }
        }
        _ = await tab.navigate(to: fixture.location("Pictures"), origin: .user)
        await fixture.settle()
        #expect(store.entries.isEmpty, "clicks, buttons, the tree and the Go menu record no address history")
        // A commit that fails (can't find) records nothing either.
        await bar.commit(text: fixture.home + "/Nowhere/Missing", modifiers: [], reveal: false)
        await fixture.settle()
        #expect(store.entries.isEmpty, "a failed commit records nothing")
        // A successful typed commit records its text.
        await bar.commit(text: fixture.home + "/Music", modifiers: [], reveal: false)
        try await eventuallyOnMain("the typed commit is recorded") { store.entries.map(\.text) == [fixture.home + "/Music"] }
    }

    // MARK: A11Y-G113 · ⌃-click on a segment

    @Test func controlClickOnASegmentOpensItsMenuAndDoesNotNavigate() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, bar, host) = try await setUp(fixture, at: "Documents/Ctrl")
        let tab = try #require(window.activeTab)
        let documents = try #require(bar.breadcrumb.segmentViews.first { $0.segment.title == "Documents" })
        let event = Events.mouse(.leftMouseDown, at: Events.center(of: documents), in: host, modifiers: .control)
        #expect(documents.menu(for: event) == nil, "no AppKit menu: the ⌃-click arrives as a mouse-down")
        let menus = fixture.popper.menus.count
        documents.mouseDown(with: event)
        #expect(fixture.popper.menus.count == menus + 1, "the segment's menu opens")
        await fixture.settle()
        #expect(tab.location.folderURL?.chromePath == fixture.home + "/Documents/Ctrl", "⌃-click does not navigate")
    }

    // MARK: A11Y-G019 · Localized segment names

    @Test func aLocalizedSegmentNameCarriesTheUILanguage() async throws {
        let fixture = try await ChromeFixture.make()
        var context = fixture.app.breadcrumbContext
        context.folderDisplayNames[fixture.home + "/Desktop"] = "Schreibtisch"
        let model = BreadcrumbModel(location: fixture.location("Desktop"), context: context)
        let localized = try #require(model.segments.last)
        #expect(localized.title == "Schreibtisch")
        let view = BreadcrumbSegmentView(segment: localized, index: model.segments.count - 1, count: model.segments.count, font: .systemFont(ofSize: 13)) // lint:allow test font
        let language = LocalizationOverride.withLanguage("de") { view.titleLanguage }
        #expect(language == "de")
        let spoken = LocalizationOverride.withLanguage("de") { view.attributedTitle }
        #expect(spoken.attribute(.accessibilityLanguage, at: 0, effectiveRange: nil) as? String == "de")
        // A plain file name has no language of its own.
        let plain = try #require(BreadcrumbModel(location: fixture.location("Documents"), context: fixture.app.breadcrumbContext).segments.last)
        let plainView = BreadcrumbSegmentView(segment: plain, index: 0, count: 1, font: .systemFont(ofSize: 13)) // lint:allow test font
        #expect(plainView.titleLanguage == nil)
        #expect(plainView.attributedTitle.attribute(.accessibilityLanguage, at: 0, effectiveRange: nil) == nil)
    }

    // MARK: A11Y-G130 · Chevron hit areas

    @Test func chevronHitAreasAreAtLeastTwentyPointsAtFractionalPositions() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, bar, _) = try await setUp(fixture, at: "Documents/Chevrons")
        let chevrons = bar.breadcrumb.chevronViews.filter { !$0.isHidden && $0.isInteractive }
        #expect(!chevrons.isEmpty)
        for chevron in chevrons {
            // A fractional origin (text measuring, window width) must not shrink the target.
            var frame = chevron.frame
            frame.origin.x += 0.37
            frame.size.width = 19.7
            chevron.frame = frame
            let reported = chevron.accessibilityFrame()
            #expect(Int(reported.width) >= 20 && Int(reported.height) >= 20, "\(reported)")
        }
    }

    // MARK: A11Y-G121 · A refused ⇥ completion

    @Test func tabCompletionWithoutCandidatesShowsAndAnnouncesAMessage() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.navigationAddressBarTabCompletion.name: .bool(true)])
        let (window, bar, _) = try await setUp(fixture, at: "Documents")
        fixture.app.keyWindowID = window.id
        bar.beginEditing(text: fixture.home + "/Documents/zzz-nothing")
        let editor = (bar.field.currentEditor() as? NSTextView) ?? NSTextView()
        #expect(bar.control(bar.field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:))))
        try await eventuallyOnMain("the status message appears") { fixture.app.feedback.message(for: window.id) != nil }
        let message = try #require(fixture.app.feedback.message(for: window.id))
        #expect(message.kind == .error)
        #expect(message.text == loc("address.completion.none"))
        #expect(LocalizationOverride.withLanguage("en") { loc("address.completion.none") } == "No matching items")
        #expect(LocalizationOverride.withLanguage("de") { loc("address.completion.none") } == "Keine passenden Objekte")
        // The status bar shows it.
        let status = StatusBarView(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(status, size: NSSize(width: 900, height: 24))
        status.update()
        #expect(status.selectionLabel.stringValue == message.text)
    }

    // MARK: OPS-111 · Typing never touches the file undo history

    @Test func typingInTheAddressAndSearchFieldsLeavesTheFileUndoHistoryAlone() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Typing"])
        let window = try await fixture.openWindow(at: "Typing")
        let controller = fixture.makeController(window)
        let nsWindow = try #require(controller.window)
        let fileUndo = nsWindow.undoManager
        let before = (fileUndo?.canUndo ?? false, fileUndo?.undoActionName ?? "")
        let address = controller.navigationBar.addressBar
        address.beginEditing(text: "abc")
        if let editor = address.field.currentEditor() as? NSTextView {
            editor.insertText("def", replacementRange: editor.selectedRange())
            #expect(editor.undoManager !== fileUndo, "the field editor keeps its own text undo")
        }
        address.endEditing()
        let search = controller.navigationBar.search
        search.focus(query: "query")
        if let editor = search.field.currentEditor() as? NSTextView {
            editor.insertText("more", replacementRange: editor.selectedRange())
            #expect(editor.undoManager !== fileUndo)
        }
        let after = (fileUndo?.canUndo ?? false, fileUndo?.undoActionName ?? "")
        #expect(after.0 == before.0 && after.1 == before.1, "typing added nothing to the window's file undo history")
        #expect(fixture.app.undo.canUndo == false)
    }
}
