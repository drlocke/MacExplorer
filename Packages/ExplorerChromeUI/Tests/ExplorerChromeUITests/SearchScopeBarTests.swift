import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The search scope bar (SRCH-073), its location segments (SRCH-074, SEARCH-G005), Save Search
/// and Open File Location (SRCH-081), and the search field's text editing and suggestion menus
/// (SRCH-009, SRCH-016, SRCH-088).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct SearchScopeBarTests {
    /// Handlers with the scope rules of ExplorerCommands' search commands: the segments change
    /// the scope of the running search; Open File Location needs a selected result.
    private func installSearchHandlers(_ fixture: ChromeFixture) {
        let scopeCommands: [CommandID] = [.searchScopeThisMac, .searchScopeAllSubfolders, .searchScopeCurrentFolder, .searchScopeShared]
        let others: [CommandID] = [.searchSearchAgainIn, .searchIncludeFileContents, .searchDateModified, .searchKind, .searchSize,
                                   .searchOtherProperties, .searchRecentSearches, .searchAdvancedMenu, .searchOptionsMenu, .searchSave,
                                   .fileOpenFileLocation, .searchSyntaxHelp, .searchClose, .searchCopyLink, .searchClearHistory, .searchIncludeSystemFiles, .searchIncludeZippedFolders,
                                   .searchChangeIndexedLocations]
        let log = fixture.log
        let app = fixture.app
        fixture.app.commands.register(BlockCommandHandler(scopeCommands + others, state: { command, context in
            switch command {
            case .fileOpenFileLocation: return context.items.isEmpty ? .disabled : .enabled
            case .searchIncludeFileContents: return .toggle(app.settings[AppSettings.Keys.searchAlwaysSearchContents])
            default: return .enabled
            }
        }, perform: { command, context in
            log.record(command, context: context)
            guard let tab = context.tab else { return .performed }
            let base = tab.history.back.last?.location ?? tab.location
            switch command {
            case .searchScopeThisMac: await tab.search.changeScope(.thisMac, remember: .thisMac)
            case .searchScopeShared: await tab.search.changeScope(.shared, remember: .shared)
            case .searchScopeAllSubfolders: await tab.search.changeScope(SearchScope(location: base, includesSubfolders: true), remember: .currentFolder)
            case .searchScopeCurrentFolder: await tab.search.changeScope(SearchScope(location: base, includesSubfolders: false), remember: .currentFolderOnly)
            case .searchClose: await tab.search.close()
            default: break
            }
            return .performed
        }))
    }

    private func searchWindow(_ fixture: ChromeFixture, width: CGFloat = 2_200) async throws -> (WindowModel, ExplorerWindowController, TabModel) {
        installSearchHandlers(fixture)
        fixture.files(["report.txt", "notes.txt"])
        let (window, controller) = try await fixture.paneWindow(at: "Documents", size: NSSize(width: width, height: 800))
        let tab = try #require(window.activeTab)
        #expect(!controller.panes.scopeBar.isShown, "no scope bar outside a search")
        #expect(controller.scopeBarView == nil)
        await tab.search.search("report", commit: true)
        try await eventuallyOnMain("the search is shown") {
            if case .search = tab.location { return true }
            return false
        }
        try await eventuallyOnMain("the scope bar appears") { controller.scopeBarView === controller.panes.scopeBar }
        controller.layoutChrome()
        controller.panes.scopeBar.layoutSubtreeIfNeeded()
        return (window, controller, tab)
    }

    // MARK: SRCH-073 · The bar

    @Test func theBarAppearsBelowTheCommandBarDuringASearchAndDisappearsOnClose() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, tab) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let layout = try #require(controller.layout)
        #expect(layout.scopeBar.height == SearchScopeBarView.height)
        #expect(layout.scopeBar.minY == layout.commandBar.maxY, "between the command bar and the content")
        #expect(layout.body.minY >= layout.scopeBar.maxY)
        #expect(bar.accessibilityRole() == .toolbar)
        LocalizationOverride.withLanguage("en") { bar.update() }
        #expect(bar.accessibilityLabel() == "Search options")
        LocalizationOverride.withLanguage("de") { bar.update() }
        #expect(bar.accessibilityLabel() == "Suchoptionen")
        #expect(bar.titleLabel.stringValue == "Durchsuchen:")
        await tab.search.close()
        try await eventuallyOnMain("Close Search hides the bar") { controller.scopeBarView == nil }
        #expect(controller.layout?.scopeBar.height ?? 0 == 0 || controller.layoutInput().scopeBarHeight == 0)
    }

    /// A11Y-G081, A11Y-G083: the scope bar takes the app's text size live: its title, every
    /// segment and item take the scaled body font and symbol, the buttons and the bar grow, and
    /// the window gives the bar its new height.
    @Test func theBarFollowsTheAppTextSizeLive() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 1)
        fixture.dependencies.textScale = scale
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let body = Typography(scale: 1).font(.body).pointSize
        #expect(bar.titleLabel.font?.pointSize == body)
        #expect(controller.layout?.scopeBar.height == SearchScopeBarView.height)
        scale.customFactor = 2.25
        try await eventuallyOnMain("the bar takes 225 %") { bar.textScale == 2.25 }
        controller.layoutChrome()
        bar.layoutSubtreeIfNeeded()
        let scaledFont = Typography(scale: 2.25).font(.body).pointSize
        #expect(scaledFont > body)
        #expect(bar.titleLabel.font?.pointSize == scaledFont, "the title \(bar.titleLabel.font?.pointSize ?? 0) pt")
        let buttonHeight = CommandBarButton.height(forTextScale: 2.25)
        #expect(buttonHeight > CommandBarButton.height)
        #expect(!bar.visibleButtons.isEmpty)
        for button in bar.visibleButtons {
            #expect(button.textScale == 2.25, "\(button.command) follows the text size")
            #expect(button.font?.pointSize == scaledFont, "\(button.command): \(button.font?.pointSize ?? 0) pt")
            #expect(button.frame.height == buttonHeight, "\(button.command) is \(button.frame.height) pt high")
            #expect(button.frame.minY >= 0 && button.frame.maxY <= bar.bounds.height + 0.5, "\(button.command) fits the bar")
        }
        #expect(bar.preferredHeight == SearchScopeBarView.height(forTextScale: 2.25))
        #expect(controller.layout?.scopeBar.height == bar.preferredHeight, "the window grows the bar's row")
        #expect(bar.frame.height == bar.preferredHeight)
        // Back to 100 % without a restart.
        scale.customFactor = 1
        try await eventuallyOnMain("back to 100 %") { bar.textScale == 1 && controller.layoutInput().scopeBarHeight == SearchScopeBarView.height }
        #expect(bar.titleLabel.font?.pointSize == body)
        #expect(bar.visibleButtons.allSatisfy { $0.textScale == 1 })
    }

    @Test func theItemsFollowTheBarOrderAndOverflowIntoTheMorePopUp() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        LocalizationOverride.withLanguage("en") { bar.update() }
        bar.layoutSubtreeIfNeeded()
        #expect(bar.titleLabel.stringValue == "Search:")
        #expect(bar.overflowedItems.isEmpty, "everything fits in a wide window")
        let commands = bar.visibleButtons.map(\.command)
        #expect(Array(commands.prefix(3)) == [.searchScopeThisMac, .searchScopeAllSubfolders, .searchScopeCurrentFolder])
        #expect(Array(commands.dropFirst(3)) == Array(SearchScopeBarView.itemCommands.dropLast()) + [.viewSeeMore, .searchClose],
                "Search Again In, Contents, Date Modified, Kind, Size, Other Properties, Recent Searches, Search Options, Save Search…, Open File Location, …, ×")
        #expect(SearchScopeBarView.itemCommands.contains(.searchOptionsMenu))
        #expect(!SearchScopeBarView.itemCommands.contains(.searchAdvancedMenu), "Advanced Options ▸ is inside Search Options ▾ (SRCH-082)")
        // Every item is an Edit ▸ Find command.
        for command in SearchScopeBarView.itemCommands where SearchScopeBarView.behavior(of: command) == .pullDown {
            #expect(!SearchScopeBarView.menuElements(of: command).isEmpty, "\(command) has an Edit ▸ Find submenu")
        }
        // A narrow window moves the trailing items into "…" in bar order, Copy Search Link last.
        bar.setFrameSize(NSSize(width: 620, height: SearchScopeBarView.height))
        bar.layoutSubtreeIfNeeded()
        let overflowed = bar.overflowedItems
        #expect(!overflowed.isEmpty)
        #expect(overflowed.last == .command(.fileOpenFileLocation))
        #expect(!bar.itemButtons[.searchClose]!.isHidden, "× never overflows")
        #expect(!bar.overflowButton.isHidden)
        let elements = bar.overflowElements()
        guard case .item(let last)? = elements.last else {
            Issue.record("expected Copy Search Link")
            return
        }
        #expect(last.command == .searchCopyLink)
        LocalizationOverride.withLanguage("en") { bar.openOverflowMenu() }
        let menu = try #require(bar.lastMenu)
        #expect(menu.items.last?.title == LocalizationOverride.withLanguage("en") { CommandCatalog.title(of: .searchCopyLink) })
        #expect(menu.items.contains { $0.title == LocalizationOverride.withLanguage("en") { CommandCatalog.title(of: .fileOpenFileLocation) } })
    }

    @Test func popUpsComeFromTheFindMenuWithTheirDynamicEntries() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.dependencies.commandMenuEntries = { source, _, _ in
            source == .datePeriods ? [ChromeMenuEntry(command: .searchDateModified, title: "Today", payload: .string("today"))] : []
        }
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let dateModified = try #require(bar.itemButtons[.searchDateModified])
        #expect(dateModified.behavior == .pullDown)
        bar.openMenu(of: dateModified)
        await bar.waitForMenu()
        let menu = try #require(bar.lastMenu)
        #expect(menu.itemTitles == ["Today"])
        #expect(fixture.popper.lastMenu === menu)
    }

    @Test func theContentsChipFollowsTheSetting() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let chip = try #require(bar.itemButtons[.searchIncludeFileContents])
        #expect(chip.behavior == .toggle)
        #expect(LocalizationOverride.withLanguage("de") { SearchScopeBarView.label(of: .searchIncludeFileContents) } == "Inhalte")
        #expect(LocalizationOverride.withLanguage("en") { SearchScopeBarView.label(of: .searchIncludeFileContents) } == "Contents")
        #expect(!chip.isPressed)
        try await fixture.set(true, for: AppSettings.Keys.searchAlwaysSearchContents)
        bar.update()
        #expect(chip.isPressed, "the chip shows the File Contents state")
        chip.primaryAction?([])
        try await eventuallyOnMain { fixture.log.last(.searchIncludeFileContents) != nil }
    }

    @Test func withReduceMotionTheBarAppearsWithoutAnimation() async throws {
        #expect(Motion.animates(SearchScopeBarView.slide, level: .full))
        #expect(!Motion.animates(SearchScopeBarView.slide, level: .reduced))
        let fixture = try await ChromeFixture.make()
        fixture.accessibility.change { $0.reduceMotion = true }
        let (_, controller, _) = try await searchWindow(fixture)
        #expect(!controller.lastScopeBarTransitionAnimated)
        #expect(controller.scopeBarView != nil)
    }

    @Test func f6ReachesTheBarAfterTheCommandBarAndArrowsMoveBetweenItems() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let window = try #require(controller.window)
        controller.focus(stop: .commandBar)
        #expect(controller.currentFocusStop == .commandBar)
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .scopeBar, "F6 after the command bar")
        let first = try #require(window.firstResponder as? CommandBarButton)
        #expect(first.isPressed, "the selected segment takes focus")
        first.keyDown(with: Events.key(ChromeKeyCode.rightArrow, window: window))
        let next = try #require(window.firstResponder as? CommandBarButton)
        #expect(next !== first, "→ moves to the next item")
        #expect(controller.keyViewOrder.contains { $0 === first }, "the bar's items are in the key-view loop")
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .navigationPane)
        _ = bar
    }

    // MARK: SRCH-074, SEARCH-G005 · The location segments

    @Test func theSegmentsNameTheFolderAndChoosingOneRerunsTheQuery() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, tab) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        LocalizationOverride.withLanguage("en") { bar.update() }
        #expect(bar.segments.map(\.title) == ["This Mac", "“Documents”", "“Documents” only"])
        LocalizationOverride.withLanguage("de") { bar.update() }
        #expect(bar.segments.map(\.title) == ["Diesen Mac", "„Documents“", "Nur „Documents“"])
        #expect(bar.segmentButtons.map(\.isPressed) == [false, true, false], "the running scope is selected")
        #expect(bar.segmentButtons.allSatisfy { $0.accessibilityRole() == .radioButton })
        let started = fixture.fakes.search.startedRequests.count
        bar.chooseSegment(.thisMac)
        try await eventuallyOnMain("the query runs again in This Mac") { tab.search.scope == .thisMac }
        try await eventuallyOnMain { fixture.fakes.search.startedRequests.count > started }
        #expect(fixture.app.settings[AppSettings.Keys.uiSearchPreviousScope] == nil || fixture.app.settings[AppSettings.Keys.uiSearchPreviousScope] == .thisMac)
        bar.update()
        #expect(bar.segmentButtons.map(\.isPressed) == [true, false, false])
        #expect(bar.segments.map(\.kind) == [.thisMac, .currentFolder, .currentFolderOnly], "the segments still refer to the searched folder")
        bar.chooseSegment(.currentFolderOnly)
        try await eventuallyOnMain { tab.search.scope?.includesSubfolders == false }
        bar.update()
        #expect(bar.segmentButtons.map(\.isPressed) == [false, false, true])
    }

    @Test func theSharedSegmentFollowsMountedServerVolumes() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, _) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        #expect(!bar.segments.contains { $0.kind == .shared }, "absent without a server volume")
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: "/Volumes/share", uuid: "NET", kind: .network, fileSystemType: "smbfs")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: fixture.app.volumes.volumes + [share])))
        try await eventuallyOnMain(timeout: .seconds(1), "Shared appears within 1 s") { bar.segments.last?.kind == .shared }
        let segment = try #require(bar.segments.last)
        #expect(LocalizationOverride.withLanguage("en") { SearchScopeResolver.segments(for: .folder(fixture.url("Documents")),
            context: .init(locationName: "Documents", hasSharedVolumes: true)).last?.toolTip } == "Search in connected server volumes")
        #expect(segment.scope == .shared)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: fixture.app.volumes.volumes.filter { $0.name != "share" })))
        try await eventuallyOnMain(timeout: .seconds(1), "Shared disappears after unmounting") { !bar.segments.contains { $0.kind == .shared } }
    }

    // MARK: SRCH-081 · Save Search and Open File Location

    @Test func openFileLocationNeedsASelectedResultAndSaveSearchRunsItsCommand() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, tab) = try await searchWindow(fixture)
        let bar = controller.panes.scopeBar
        let open = try #require(bar.itemButtons[.fileOpenFileLocation])
        bar.update()
        #expect(!open.isEnabled, "disabled without a selected result")
        let item = FileItem(url: fixture.url("Documents/report.txt"), kind: .file)
        tab.selection.setSelection([item.id], focus: item.id, anchor: item.id, cause: .programmatic)
        let selected = tab.selection.selectedItems
        bar.update()
        #expect(open.isEnabled == !selected.isEmpty)
        let save = try #require(bar.itemButtons[.searchSave])
        #expect(save.isEnabled)
        save.primaryAction?([])
        try await eventuallyOnMain { fixture.log.last(.searchSave)?.surface == .commandBar }
        #expect(LocalizationOverride.withLanguage("en") { SearchScopeBarView.label(of: .searchSave) } == "Save Search…")
        #expect(LocalizationOverride.withLanguage("en") { SearchScopeBarView.label(of: .fileOpenFileLocation) } == "Open File Location")
    }

    // MARK: SRCH-016 · Network searches

    @Test func theStatusBarSaysWhenANetworkLocationIsSearched() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, tab) = try await searchWindow(fixture)
        let status = controller.panes.statusBar
        try await eventuallyOnMain { tab.search.isRunning }
        fixture.fakes.search.send(.progress(.init(isSearchingNetwork: true)), query: "report")
        try await eventuallyOnMain("the progress arrives") { tab.directory?.progress != nil }
        status.update()
        #expect(status.activityText == tab.directory?.progress?.text)
        // ExplorerSearch words the line when it reports the progress (in the process language).
        let text = try #require(status.activityText)
        #expect(["Searching network location…", "Netzwerkort wird durchsucht\u{00A0}…"].contains(text), "got \(text)")
        #expect(status.activityButton.title == text, "the status bar shows it")
        // A local search keeps the plain "Searching…".
        fixture.fakes.search.send(.progress(.init(isSearchingNetwork: false)), query: "report")
        try await eventuallyOnMain("the local progress arrives") { tab.directory?.progress?.text != text }
        status.update()
        #expect(status.activityText != text)
        _ = window
    }
}

/// The search field's text editing (SRCH-009) and its suggestions' menus (SRCH-088).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SearchFieldEditingTests {
    private func field(_ fixture: ChromeFixture) async throws -> (WindowModel, SearchFieldController, NSWindow) {
        fixture.folders(["Docs"])
        let window = try await fixture.openWindow(at: "Docs")
        let controller = SearchFieldController(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(controller.field, size: NSSize(width: 300, height: 28))
        host.delegate = FieldEditorWindowDelegate.shared
        return (window, controller, host)
    }

    @Test func commandZUndoesTypingAndOptionDeleteRemovesAWord() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, host) = try await field(fixture)
        controller.focus()
        let editor = try #require(controller.field.currentEditor() as? SearchFieldEditor)
        #expect(editor.allowsUndo, "⌘Z undoes edits in the field")
        #expect(editor.isVerbatim)
        editor.insertText("quarterly report", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        // Each keystroke is its own event (the undo manager groups by run-loop turn).
        await fixture.settle()
        editor.deleteWordBackward(nil)
        await fixture.settle()
        #expect(editor.string == "quarterly ", "⌥⌫ deletes the previous word")
        let undo = try #require(editor.undoManager)
        #expect(undo === editor.textUndoManager, "the field's own undo stack, not the file operations'")
        #expect(undo.canUndo)
        undo.undo()
        #expect(editor.string == "quarterly report", "⌘Z restores the deleted word")
        undo.undo()
        #expect(editor.string == "", "and then removes the typing")
        #expect(undo.canRedo)
        #expect(host.undoManager !== undo)
        #expect(fixture.app.undo.undoManager.canUndo == false, "typing never lands on the file undo stack")
    }

    /// Counts the undos of a stand-in file operation.
    private final class UndoCounter {
        var count = 0
    }

    @Test func editUndoUndoesTheTypingAndNotTheWindowsFileOperation() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, host) = try await field(fixture)
        controller.focus()
        let editor = try #require(controller.field.currentEditor() as? SearchFieldEditor)
        // The window's undo stack (the file operations in the app) holds an operation.
        let windowUndo = try #require(host.undoManager)
        let fileOperation = UndoCounter()
        windowUndo.registerUndo(withTarget: fileOperation) { counter in counter.count += 1 }
        let undoItem = NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        #expect(!editor.validateUserInterfaceItem(undoItem), "nothing typed: Undo is dimmed instead of undoing a file operation")
        editor.insertText("draft", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        await fixture.settle()
        #expect(editor.validateUserInterfaceItem(undoItem))
        #expect(!editor.validateUserInterfaceItem(redoItem))
        // Edit ▸ Undo sends a nil-targeted `undo:`, which reaches the first responder first.
        #expect(editor.tryToPerform(NSSelectorFromString("undo:"), with: undoItem))
        #expect(editor.string.isEmpty, "⌘Z undid the typing")
        #expect(fileOperation.count == 0, "the file operation is not undone while the field edits")
        #expect(editor.validateUserInterfaceItem(redoItem))
        #expect(editor.tryToPerform(NSSelectorFromString("redo:"), with: redoItem))
        #expect(editor.string == "draft", "⇧⌘Z redoes it")
    }

    @Test func fileSuggestionsOfferOpenFileLocation() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, _) = try await field(fixture)
        let tab = try #require(window.activeTab)
        let file = fixture.fileSystem.addFile(fixture.home + "/Docs/Sub/report.pdf")
        controller.present([
            SearchSuggestion(id: "file:report", kind: .file(.init(url: file.url, displayName: "report.pdf", parentPath: "Sub", isFolder: false)), title: "report.pdf", detail: "Sub", badge: ""),
            SearchSuggestion(id: "history:q", kind: .history("q"), title: "q", detail: "", badge: ""),
        ])
        let menu = try #require(controller.contextMenu(forRow: 0))
        #expect(menu.itemTitles == [CommandCatalog.title(of: .fileOpenFileLocation)])
        #expect(LocalizationOverride.withLanguage("de") { CommandCatalog.title(of: .fileOpenFileLocation) } == "Dateipfad öffnen")
        #expect(controller.contextMenu(forRow: 1) == nil, "history rows have no menu")
        let item = try #require(menu.items.first)
        _ = (item.target as? NSObject)?.perform(item.action, with: item)
        try await eventuallyOnMain("the folder opens with the file selected") { tab.location.folderURL?.chromePath == fixture.home + "/Docs/Sub" }
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedItems.map(\.name) == ["report.pdf"] }
    }

    @Test func returnOpensAFileSuggestionAndNavigatesToAFolderSuggestion() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, _) = try await field(fixture)
        let tab = try #require(window.activeTab)
        let file = fixture.fileSystem.addFile(fixture.home + "/Docs/plan.txt")
        fixture.fileSystem.addFolder(fixture.home + "/Docs/Plans")
        controller.present([
            SearchSuggestion(id: "file:plan", kind: .file(.init(url: file.url, displayName: "plan.txt", parentPath: "Docs", isFolder: false)), title: "plan.txt", detail: "", badge: ""),
            SearchSuggestion(id: "file:plans", kind: .file(.init(url: fixture.url("Docs/Plans"), displayName: "Plans", parentPath: "Docs", isFolder: true)), title: "Plans", detail: "", badge: ""),
        ])
        controller.choose(at: 0, modifiers: [])
        try await eventuallyOnMain("↩ opens the file in its app") { fixture.fakes.applications.opened.contains { $0.chromePath == file.url.chromePath } }
        controller.present([
            SearchSuggestion(id: "file:plans", kind: .file(.init(url: fixture.url("Docs/Plans"), displayName: "Plans", parentPath: "Docs", isFolder: true)), title: "Plans", detail: "", badge: ""),
        ])
        controller.choose(at: 0, modifiers: [])
        try await eventuallyOnMain("↩ on a folder navigates the tab") { tab.location.folderURL?.chromePath == fixture.home + "/Docs/Plans" }
    }
}

/// Returns the chrome's field editors for hosted fields (like the browser window's delegate).
@MainActor
final class FieldEditorWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = FieldEditorWindowDelegate()

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        ChromeFieldEditors.fieldEditor(for: sender, client: client)
    }
}
