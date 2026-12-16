import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-141, VIEWS-G272, NAV-081, VIEW-145, A11Y-G018: appearance, lazy values, history restore
/// and spring-loading.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ViewStateAccessibilityTests {
    @Test func cutItemsAreGhostedAndReturnWhenTheCutIsCancelled() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        let item = try #require(fixture.tab.contents.item(withID: fixture.rowID("a.txt")))
        #expect(fixture.app.clipboard.cut([item], windowID: fixture.window?.id))
        await fixture.settle()
        let row = try #require(fixture.details?.tree.firstRow(of: item.id))
        let cell = try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView)
        #expect(cell.iconView.content?.isCut == true)
        #expect(cell.iconView.imageAlpha == ItemStyle.ghostedIconAlpha)
        #expect(cell.nameLabel.textColor == Theme.ghostedName)
        _ = fixture.app.clipboard.cancelCut(windowID: fixture.window?.id)
        await fixture.settle()
        #expect(cell.iconView.content?.isCut == false)
        #expect(cell.iconView.imageAlpha == 1)
    }

    @Test func visibleRowsOfExtendedColumnsAreLoadedLazily() async throws {
        let fixture = try await BrowserFixture.make()
        let names = (0..<80).map { String(format: "img-%02d.png", $0) }
        fixture.files(names, in: "Pictures")
        try await fixture.open("Pictures", size: NSSize(width: 800, height: 240))
        // Pictures opens in Large icons (its template); the Dimensions column belongs to Details.
        fixture.tab.updateView { $0.setLayout(.details) }
        try await eventuallyOnMain { fixture.details != nil }
        await fixture.settle()
        if !fixture.tab.viewSettings.columns.contains(where: { $0.key == .dimensions }) {
            ColumnHeaderMenu.toggleColumn(.dimensions, in: fixture.tab)
        }
        try await eventuallyOnMain { !fixture.fakes.metadata.loadCalls.isEmpty }
        await fixture.settle()
        let loaded = Set(fixture.fakes.metadata.loadCalls.map { ($0.path as NSString).lastPathComponent })
        #expect(loaded.contains("img-00.png"))
        #expect(!loaded.contains("img-79.png"))
        #expect(fixture.fakes.metadata.loadCalls.contains { $0.keys.contains(.dimensions) })
    }

    @Test func backAndForwardRestoreTheSelectionAndTheScrollPosition() async throws {
        let fixture = try await BrowserFixture.make()
        let names = (0..<120).map { String(format: "file-%03d.txt", $0) }
        fixture.files(names, in: "Documents")
        fixture.files(["x.txt"], in: "Downloads")
        let controller = try await fixture.open("Documents", size: NSSize(width: 700, height: 260))
        controller.reveal([fixture.rowID("file-100.txt")], selects: true, position: .top)
        await fixture.settle()
        let anchor = try #require(controller.scrollAnchor)
        _ = await fixture.tab.navigate(to: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(fixture.tab)
        await fixture.settle()
        // Downloads is grouped by date (its template): the item follows a group header.
        #expect(fixture.rowNames.last == "x.txt")
        _ = await fixture.tab.goBack()
        try await fixture.waitUntilLoaded(fixture.tab)
        try await eventuallyOnMain { fixture.selectedNames == ["file-100.txt"] }
        await fixture.settle()
        #expect(controller.scrollAnchor?.itemID == anchor.itemID)
    }

    @Test func foldersSpringOpenOnlyWithTheSetting() async throws {
        // Without disclosure triangles a folder row can only open (navigate), which needs the
        // setting; with triangles a collapsed row expands in place instead (VIEWS-G236).
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewDetailsDisclosureTriangles.name: .bool(false)])
        fixture.folders(["Target"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let node = try #require(details.tree.rows.first)
        #expect(node.disclosure == .none)
        fixture.outline.hoveredDropNode = node
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/a.txt")], window: fixture.hostWindow)
        defer { info.release() }
        #expect(fixture.outline.springLoadingEntered(info) == [])
        try await fixture.set(true, for: AppSettings.Keys.filesDragSpringLoadedFolders)
        let options = fixture.outline.springLoadingEntered(info)
        #expect(options.contains(.enabled))
        fixture.outline.springLoadingExited(info)
        fixture.outline.hoveredDropNode = nil
    }

    @Test func collapsedFolderRowsSpringToExpandEvenWithTheSettingOff() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Target"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let node = try #require(details.tree.rows.first)
        #expect(node.disclosure == .collapsed)
        #expect(!fixture.app.settings[AppSettings.Keys.filesDragSpringLoadedFolders])
        fixture.outline.hoveredDropNode = node
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/a.txt")], window: fixture.hostWindow)
        defer { info.release() }
        #expect(fixture.outline.springLoadingEntered(info).contains(.enabled))
        fixture.outline.springLoadingExited(info)
        fixture.outline.hoveredDropNode = nil
    }

    @Test func aSlowFolderExposesABusyIndicatorAnnouncesLoadingOnceAndThenTheCount() async throws {
        let fixture = try await BrowserFixture.make()
        let folder = fixture.home + "/Documents/Slow"
        fixture.fileSystem.addFolder(folder)
        for name in ["a.txt", "b.txt", "c.txt"] { fixture.fileSystem.addFile(folder + "/" + name) }
        let controller = try await fixture.open("Documents")
        fixture.app.keyWindowID = fixture.window?.id
        let gate = fixture.fileSystem.holdListing(of: folder)
        defer { gate.open() }
        let tab = fixture.tab
        Task { await tab.navigate(to: fixture.location("Documents/Slow")) }
        // "Working on it…" after 300 ms: the container's child is a busy indicator.
        try await eventuallyOnMain("the loading state shows") {
            fixture.fakes.scheduler.advance(by: 0.1)
            if case .loading = controller.stateView.state { return true }
            return false
        }
        let layout = try #require(controller.activeLayout)
        let busy: NSAccessibilityElement? = (layout as? DetailsViewController)?.outlineView.emptyStateAccessibilityElement
        #expect(busy?.accessibilityRole() == .busyIndicator)
        // "Loading Slow" once after 1 s.
        let loading = loc("state.loading.announcement \("Slow")")
        let start = fixture.fakes.announcements.texts.count
        try await eventuallyOnMain(timeout: .seconds(4), "loading is announced") {
            fixture.fakes.scheduler.advance(by: 0.1)
            return fixture.fakes.announcements.texts.dropFirst(start).contains(loading)
        }
        try await Task.sleep(for: .milliseconds(1_300))
        fixture.fakes.scheduler.advance(by: 1)
        #expect(fixture.fakes.announcements.texts.filter { $0 == loading }.count == 1)
        // Completion announces the item count.
        gate.open()
        let done = NavigationAnnouncements.navigationText(name: "Slow", total: 3, shown: 3, isFiltered: false)
        try await eventuallyOnMain("the count is announced") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return fixture.fakes.announcements.texts.contains(done)
        }
        #expect(controller.stateView.state == .items)
        #expect((layout as? DetailsViewController)?.outlineView.emptyStateAccessibilityElement == nil)
    }

    @Test func aProblemStateTakesKeyboardFocusAndIsAnnouncedWithHighPriority() async throws {
        let fixture = try await BrowserFixture.make()
        let gone = fixture.home + "/Gone"
        fixture.fileSystem.addFolder(gone)
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: gone)), for: gone)
        let controller = try await fixture.open("Documents")
        fixture.app.keyWindowID = fixture.window?.id
        fixture.focusList()
        let start = fixture.fakes.announcements.posts.count
        _ = await fixture.tab.navigate(to: fixture.location("Gone"))
        try await eventuallyOnMain("the problem state shows") { controller.stateView.state.isProblem }
        let button = try #require(controller.stateView.firstButton)
        try await eventuallyOnMain("its button takes the keyboard focus") { fixture.hostWindow?.firstResponder === button }
        let title = controller.stateView.state.content.title
        try await eventuallyOnMain("the state is announced") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return fixture.fakes.announcements.posts.dropFirst(start).contains { $0.text.hasPrefix(title) && $0.priority == .high }
        }
    }

    @Test func aValueStillLoadingReadsCalculatingToVoiceOver() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/photo.png", size: 2_048, typeDescription: "PNG image")
        fixture.fakes.metadata.setValues([.dimensions: .dimensions(width: 640, height: 480)], for: fixture.home + "/Documents/photo.png")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        // A Dimensions column is added; its value is read by the metadata scheduler later.
        fixture.tab.updateView { $0.columns.append(ColumnSetting(.dimensions, width: 120)) }
        details.viewSettingsDidChange()
        let column = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.dimensions.rawValue })
        let row = try #require(details.tree.firstRow(of: fixture.rowID("photo.png")))
        let cell = try #require(fixture.outline.view(atColumn: column, row: row, makeIfNecessary: true) as? ValueCellView)
        #expect(cell.label.stringValue.isEmpty)
        #expect(cell.accessibilityLabel() == AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText))
        LocalizationOverride.$language.withValue("en") {
            #expect(AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText) == "Calculating")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText) == "Wird berechnet")
        }
        // Once loaded the cell reads the value.
        try await eventuallyOnMain("the value arrives") {
            let current = fixture.outline.view(atColumn: column, row: row, makeIfNecessary: true) as? ValueCellView
            return current?.label.stringValue.contains("640") == true
        }
        let loaded = try #require(fixture.outline.view(atColumn: column, row: row, makeIfNecessary: true) as? ValueCellView)
        #expect(loaded.accessibilityLabel() != AccessibleControlLabel.removingEllipsis(SizeFormatter.calculatingText))
    }

    @Test func theLoadingStateIsABusyIndicatorWithItsAnnouncementText() {
        let state = BrowserContentState.loading("Working on it…")
        #expect(state.content.showsProgress)
        #expect(state.isTopAligned)
        LocalizationOverride.$language.withValue("de") {
            #expect(state.accessibilityValue == "Wird geladen")
            #expect(loc("state.loading.announcement \("Downloads")") == "„Downloads“ wird geladen")
        }
        let view = BrowserStateView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        view.show(state, typography: Typography(), palette: Theme.Palette())
        #expect(view.emptyStateView?.accessibilityRole() == .busyIndicator)
        #expect(!view.isHidden)
        view.show(.items, typography: Typography(), palette: Theme.Palette())
        #expect(view.isHidden)
        #expect(view.emptyStateView == nil)
    }
}
