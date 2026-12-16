import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G045, A11Y-G048, A11Y-G029 on the surfaces besides the icon grid: keyboard context menus
/// on the empty background, a focused group header and a focused Home card; the system focus
/// ring shaped like the Gallery thumbnail and the Home header, tile, chip and row; VoiceOver's
/// focus, frames and hit testing of Gallery tiles and Home cards.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct KeyboardFocusSurfacesTests {
    private static let menuKey: (UInt16, String) = (0x6E, "\u{F735}")
    private static let shiftF10: (UInt16, String) = (0x6D, "\u{F70D}")

    /// Home with real standard folders (the stores keep bookmarks to them).
    private func makeFixture() async throws -> BrowserFixture {
        try await BrowserFixture.make { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
    }

    private func openHome(_ fixture: BrowserFixture) async throws -> HomeViewController {
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain("Home renders its sections") { (fixture.homePage?.sections.count ?? 0) >= 2 }
        await fixture.settle()
        return try #require(fixture.homePage)
    }

    private func openGallery(_ fixture: BrowserFixture, count: Int = 8) async throws -> GalleryViewController {
        let items = (0..<count).map { fixture.picture("IMG_\($0).jpg", taken: BrowserFixture.date(2026, 9, 1 + $0)) }
        fixture.serve(.gallery, items: items)
        try await fixture.open(location: .gallery, size: NSSize(width: 900, height: 600))
        try await eventuallyOnMain("the gallery shows the items") { fixture.gallery?.items.count == count }
        await fixture.settle()
        return try #require(fixture.gallery)
    }

    /// Sends every keyboard invocation of the context menu to `view` and checks each opened one
    /// menu at the element's rectangle with the first item highlighted.
    private func expectKeyboardMenus(_ fixture: BrowserFixture, in view: NSView, at rect: NSRect, kind: ContextMenuLayout.TargetKind,
                                     sourceLocation: SourceLocation = #_sourceLocation) {
        let invocations: [(String, () -> Void)] = [
            ("⇧⌘M", { fixture.controller?.showContextMenuForFocusedItem() }),
            ("⇧F10", { view.keyDown(with: fixture.key(Self.shiftF10.0, Self.shiftF10.1, modifiers: [.shift, .function])) }),
            ("Menu key", { view.keyDown(with: fixture.key(Self.menuKey.0, Self.menuKey.1)) }),
            ("⌃↩", { view.keyDown(with: fixture.key(0x24, "\r", modifiers: .control)) }),
            ("AXShowMenu", { _ = view.accessibilityPerformShowMenu() }),
        ]
        let expected = ContextMenuPresenter.keyboardAnchor(for: rect, in: view)
        for (name, invoke) in invocations {
            let before = fixture.popper.keyboardLocations.count
            invoke()
            #expect(fixture.popper.keyboardLocations.count == before + 1, "\(name) opens one menu", sourceLocation: sourceLocation)
            guard fixture.popper.keyboardLocations.count == before + 1 else { continue }
            #expect(fixture.popper.keyboardLocations.last == expected, "\(name) opens at the element", sourceLocation: sourceLocation)
            #expect(fixture.popper.highlightedFirstItem.last == true, "\(name) highlights the first item", sourceLocation: sourceLocation)
            #expect(fixture.popper.keyboardViews.last === view, sourceLocation: sourceLocation)
            #expect(fixture.context.menus.lastTarget?.kind == kind, "\(name) opens the \(kind) menu", sourceLocation: sourceLocation)
        }
    }

    // MARK: A11Y-G045

    @Test func theKeyboardOpensTheBackgroundMenuWithNothingSelected() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        await fixture.settle()
        // Nothing is selected or focused in a folder just opened.
        #expect(fixture.tab.selection.isEmpty)
        #expect(fixture.tab.selection.focusedID == nil)
        let visible = fixture.outline.visibleRect
        let anchor = NSRect(x: visible.minX + 8, y: visible.minY + 8, width: 1, height: 1)
        expectKeyboardMenus(fixture, in: fixture.outline, at: anchor, kind: .folderBackground)
        #expect(fixture.tab.selection.isEmpty, "opening the background menu selects nothing")

        // An empty folder too.
        let empty = await fixture.app.openWindow(at: fixture.location("Music"))
        try await fixture.waitUntilLoaded(try #require(empty.activeTab))
        try await fixture.present(empty)
        fixture.focusList()
        let emptyVisible = fixture.outline.visibleRect
        expectKeyboardMenus(fixture, in: fixture.outline, at: NSRect(x: emptyVisible.minX + 8, y: emptyVisible.minY + 8, width: 1, height: 1),
                            kind: .folderBackground)
    }

    @Test func theKeyboardOpensTheMenuOfAFocusedGroupHeader() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", typeDescription: "Text Document")
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.pdf", typeDescription: "PDF document")
        try await fixture.open("Documents")
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let details = try #require(fixture.details)
        let groupID = try #require(details.tree.roots.first?.groupID)
        fixture.focusList()
        details.focusedGroupID = groupID
        let rect = try #require(details.frame(of: .groupHeader(groupID)))
        expectKeyboardMenus(fixture, in: fixture.outline, at: rect, kind: .groupHeader)
    }

    @Test func theKeyboardOpensTheMenuOfAFocusedHomeCardAndHeader() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        fixture.hostWindow?.makeFirstResponder(home.documentView)
        fixture.press(GridKey.right, in: home.documentView)
        await fixture.settle()
        let focused = try #require(fixture.tab.selection.focusedID)
        let entry = try #require(home.sections.flatMap(\.entries).first { $0.id == focused })
        let rect = try #require(home.frame(of: .item(focused)))
        expectKeyboardMenus(fixture, in: home.documentView, at: rect, kind: fixture.context.menus.targetKind(for: [entry.item]))

        // The focused section header opens the section's menu.
        home.focusedGroupID = "quickAccess"
        let headerRect = try #require(home.frame(of: .groupHeader("quickAccess")))
        expectKeyboardMenus(fixture, in: home.documentView, at: headerRect, kind: .homeQuickAccessHeader)
    }

    // MARK: A11Y-G048

    /// Whether a view's layer tree draws a dashed stroke (the old hand-made focus rings).
    private func drawsDashedStroke(_ view: NSView) -> Bool {
        func dashed(_ layer: CALayer) -> Bool {
            if let shape = layer as? CAShapeLayer, !shape.isHidden, shape.lineDashPattern?.isEmpty == false { return true }
            return (layer.sublayers ?? []).contains(where: dashed)
        }
        return view.layer.map(dashed) ?? false
    }

    @Test func theFocusedGalleryThumbnailGetsTheSystemFocusRingShapedLikeIt() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture)
        let document = gallery.documentView
        fixture.hostWindow?.makeFirstResponder(document)
        #expect(document.focusRingType == .exterior)
        #expect(document.focusRingMaskBounds == .zero, "no ring before keyboard focus")
        fixture.press(GridKey.right, in: document)
        await fixture.settle()
        let focused = try #require(fixture.tab.selection.focusedID)
        let view = try #require(gallery.itemViews[focused])
        #expect(view.showsFocus)
        #expect(!drawsDashedStroke(view), "the thumbnail draws no ring of its own")
        let mask = document.focusRingMaskBounds
        #expect(abs(mask.minX - view.frame.minX) < 0.5 && abs(mask.minY - view.frame.minY) < 0.5)
        #expect(abs(mask.width - view.frame.width) < 0.5 && abs(mask.height - view.frame.height) < 0.5)
        // The mask is the thumbnail's rounded rectangle: its corner stays empty.
        let shape = try #require(gallery.focusRingShape)
        #expect(shape.contains(NSPoint(x: view.frame.midX, y: view.frame.midY)))
        #expect(!shape.contains(NSPoint(x: view.frame.minX + 0.2, y: view.frame.minY + 0.2)))

        // A click hides the ring (keyboard focus only).
        fixture.click(at: NSPoint(x: view.frame.midX, y: view.frame.midY), in: document)
        await fixture.settle()
        #expect(document.focusRingMaskBounds == .zero)
        // Another responder: no ring either.
        fixture.press(GridKey.right, in: document)
        #expect(document.focusRingMaskBounds != .zero)
        fixture.hostWindow?.makeFirstResponder(nil)
        #expect(document.focusRingMaskBounds == .zero)
    }

    @Test func homeHeadersTilesChipsAndRowsGetTheSystemFocusRing() async throws {
        let fixture = try await makeFixture()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        _ = fixture.app.stores.tags.addToFavorites("Red")
        fixture.fakes.tagUsage.set([.init(name: "Red", itemCount: 2)])
        let report = fixture.home + "/Documents/report.pdf"
        FileManager.default.createFile(atPath: report, contents: Data("x".utf8))
        fixture.fileSystem.addFile(report)
        fixture.fakes.recentFiles.set([.init(url: URL(filePath: report), lastUsed: fixture.fakes.scheduler.date)])
        let home = try await openHome(fixture)
        try await eventuallyOnMain("Home lists the tag and the recent file") {
            fixture.fakes.scheduler.advance(by: 0.2)
            let sections = fixture.homePage?.sections ?? []
            return sections.first { $0.id == .tags }?.entries.isEmpty == false && sections.first { $0.id == .recent }?.entries.isEmpty == false
        }
        await fixture.settle()
        let document = home.documentView
        fixture.hostWindow?.makeFirstResponder(document)
        #expect(document.focusRingType == .exterior)

        func expectRing(around rect: NSRect, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let mask = document.focusRingMaskBounds
            #expect(abs(mask.minX - rect.minX) < 1 && abs(mask.minY - rect.minY) < 1, "\(label): \(mask) vs \(rect)", sourceLocation: sourceLocation)
            #expect(abs(mask.width - rect.width) < 1 && abs(mask.height - rect.height) < 1, "\(label): \(mask) vs \(rect)", sourceLocation: sourceLocation)
        }

        // A section header: the pill around its chevron and title.
        home.focusedGroupID = "quickAccess"
        fixture.press(GridKey.down, in: document)
        fixture.press(GridKey.up, in: document)
        home.focusedGroupID = "quickAccess"
        home.refreshStates()
        let header = try #require(home.sectionViews["quickAccess"]?.header)
        #expect(header.drawsFocusRing)
        expectRing(around: header.convert(header.focusRingRect, to: document), "header")

        // A Quick access tile: the item's own shape, and the tile draws no dashed ring.
        home.focusedGroupID = nil
        let tileEntry = try #require(home.sections.first { $0.id == .quickAccess }?.entries.first)
        fixture.tab.selection.moveFocus(to: tileEntry.id, selects: false)
        home.showsKeyboardFocus = true
        home.refreshStates()
        let tile = try #require(home.accessibilityElement(for: tileEntry.id) as? HomeTileView)
        #expect(tile.itemView.usesSystemFocusRing)
        #expect(tile.itemView.configuration?.showsFocusRing == true)
        let ring = try #require(tile.itemView.focusRingShape)
        expectRing(around: tile.itemView.convert(ring.bounds, to: document), "tile")

        // A tag chip: its capsule.
        let chipEntry = try #require(home.sections.first { $0.id == .tags }?.entries.first)
        fixture.tab.selection.moveFocus(to: chipEntry.id, selects: false)
        home.refreshStates()
        let chip = try #require(home.accessibilityElement(for: chipEntry.id) as? HomeChipView)
        #expect(chip.showsFocusRing)
        expectRing(around: chip.convert(chip.focusRingRect, to: document), "chip")

        // A Recent row: its rounded rectangle.
        let rowEntry = try #require(home.sections.first { $0.id == .recent }?.entries.first)
        fixture.tab.selection.moveFocus(to: rowEntry.id, selects: false)
        home.refreshStates()
        let row = try #require(home.accessibilityElement(for: rowEntry.id) as? HomeListRowView)
        #expect(row.showsFocusRing)
        expectRing(around: row.convert(row.focusRingRect, to: document), "row")

        // Without keyboard focus there is no ring.
        home.showsKeyboardFocus = false
        #expect(document.focusRingMaskBounds == .zero)
    }

    // MARK: A11Y-G029

    @Test func galleryTilesPostFocusChangesAndMatchTheirDrawnFrames() async throws {
        let fixture = try await BrowserFixture.make()
        let gallery = try await openGallery(fixture, count: 12)
        let recorder = AccessibilityConsistencyTests.NotificationRecorder()
        fixture.environment.accessibilityNotificationObserver = { [recorder] element, notification in recorder.posted.append((element, notification)) }
        let document = gallery.documentView
        fixture.hostWindow?.makeFirstResponder(document)
        fixture.press(GridKey.right, in: document)
        await fixture.settle()
        fixture.press(GridKey.right, in: document)
        await fixture.settle()
        let focused = try #require(fixture.tab.selection.focusedID)
        let element = try #require(recorder.last(.focusedUIElementChanged) as? GalleryItemElement)
        #expect(element === gallery.accessibility.element(for: focused))
        #expect((document.accessibilityFocusedUIElement as? GalleryItemElement) === element)
        #expect(element.isAccessibilityFocused())
        // ⌥→ moves only the focus, and VoiceOver follows it.
        fixture.press(GridKey.right, modifiers: .option, in: document)
        await fixture.settle()
        let focusOnly = try #require(recorder.last(.focusedUIElementChanged) as? GalleryItemElement)
        #expect(focusOnly !== element)
        #expect((document.accessibilityFocusedUIElement as? GalleryItemElement) === focusOnly)

        // The element's frame is the drawn thumbnail, and hit testing finds it, also scrolled.
        func check(_ id: ItemID) throws {
            let view = try #require(gallery.itemViews[id])
            let element = try #require(gallery.accessibility.element(for: id))
            let drawn = NSAccessibility.screenRect(fromView: view, rect: view.bounds)
            let frame = element.accessibilityFrame()
            #expect(abs(frame.minX - drawn.minX) <= 1 && abs(frame.minY - drawn.minY) <= 1)
            #expect(abs(frame.width - drawn.width) <= 1 && abs(frame.height - drawn.height) <= 1)
            #expect((document.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY)) as? GalleryItemElement) === element)
        }
        try check(focused)
        let last = try #require(gallery.items.last?.id)
        fixture.controller?.reveal([last], selects: false, position: .centered)
        await fixture.settle()
        try check(last)
    }

    @Test func homeCardsPostFocusChangesAndMatchTheirDrawnFrames() async throws {
        let fixture = try await makeFixture()
        let home = try await openHome(fixture)
        let recorder = AccessibilityConsistencyTests.NotificationRecorder()
        fixture.environment.accessibilityNotificationObserver = { [recorder] element, notification in recorder.posted.append((element, notification)) }
        let document = home.documentView
        fixture.hostWindow?.makeFirstResponder(document)
        fixture.press(GridKey.right, in: document)
        await fixture.settle()
        fixture.press(GridKey.right, in: document)
        await fixture.settle()
        let focused = try #require(fixture.tab.selection.focusedID)
        let tile = try #require(home.accessibilityElement(for: focused) as? HomeTileView)
        #expect(recorder.last(.focusedUIElementChanged) === tile)
        #expect((document.accessibilityFocusedUIElement as? HomeTileView) === tile)
        let drawn = NSAccessibility.screenRect(fromView: tile, rect: tile.bounds)
        let frame = tile.accessibilityFrame()
        #expect(abs(frame.minX - drawn.minX) <= 1 && abs(frame.minY - drawn.minY) <= 1)
        #expect(abs(frame.width - drawn.width) <= 1 && abs(frame.height - drawn.height) <= 1)
        let hit = document.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY)) as AnyObject?
        #expect(hit === tile)
        // The focused header is the focused element too.
        home.focusedGroupID = "quickAccess"
        let header = try #require(home.sectionViews["quickAccess"]?.header)
        #expect(recorder.last(.focusedUIElementChanged) === header)
        #expect((document.accessibilityFocusedUIElement as? HomeSectionHeaderView) === header)
    }
}
