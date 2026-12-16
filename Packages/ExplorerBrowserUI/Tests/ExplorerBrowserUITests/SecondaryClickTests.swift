import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// TAB-028 and A11Y-G113 in the content area: middle-click and ⌘-click open folders in new
/// tabs (Details, the icon layouts, Home tiles), ⌘-double-click does the same, files are
/// ignored, and ⌃-click opens the right-click menu on items, the background and the headers.
/// A11Y-G043: the column headers offer Move Column Left/Right as accessibility actions.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SecondaryClickTests {
    private func makeFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
        fixture.folders(["Projects"], in: "Documents")
        fixture.files(["notes.txt"], in: "Documents")
        return fixture
    }

    /// A middle-button release at a point of a view (button number 2).
    private func middleClick(_ fixture: BrowserFixture, at point: NSPoint, in view: NSView, modifiers: NSEvent.ModifierFlags = []) throws {
        let event = fixture.mouse(.otherMouseUp, at: point, in: view, modifiers: modifiers)
        let cgEvent = try #require(event.cgEvent)
        cgEvent.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        let middle = try #require(NSEvent(cgEvent: cgEvent))
        #expect(middle.buttonNumber == 2)
        view.otherMouseUp(with: middle)
    }

    private func waitForTabs(_ fixture: BrowserFixture, count: Int) async throws {
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout, "\(count) tabs") { fixture.window?.tabs.count == count }
    }

    // MARK: TAB-028

    @Test func middleClickingAFolderInDetailsOpensOneActiveTabAndFilesAreIgnored() async throws {
        let fixture = try await makeFixture()
        try await fixture.open("Documents")
        let file = try #require(fixture.namePoint(of: "notes.txt"))
        try middleClick(fixture, at: file, in: fixture.outline)
        await fixture.settle()
        #expect(fixture.window?.tabs.count == 1)
        let folder = try #require(fixture.namePoint(of: "Projects"))
        try middleClick(fixture, at: folder, in: fixture.outline)
        try await waitForTabs(fixture, count: 2)
        #expect(fixture.window?.activeTab?.location == fixture.location("Documents/Projects"))
    }

    @Test func middleClickingAFolderInAnIconLayoutOpensANewTab() async throws {
        let fixture = try await makeFixture()
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let folder = try #require(fixture.gridIconPoint("Projects"))
        try middleClick(fixture, at: folder, in: fixture.collection)
        try await waitForTabs(fixture, count: 2)
        #expect(fixture.window?.activeTab?.location == fixture.location("Documents/Projects"))
    }

    @Test func commandDoubleClickOnAFolderOpensANewTab() async throws {
        let fixture = try await makeFixture()
        try await fixture.open("Documents")
        let folder = try #require(fixture.namePoint(of: "Projects"))
        fixture.click(at: folder, modifiers: .command, clickCount: 2)
        try await waitForTabs(fixture, count: 2)
        #expect(fixture.window?.activeTab?.location == fixture.location("Documents/Projects"))
    }

    @Test func middleAndCommandClicksOnHomeTilesOpenNewTabs() async throws {
        let fixture = try await makeFixture()
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        try await eventuallyOnMain("Home renders") { (fixture.homePage?.sections.count ?? 0) >= 2 }
        await fixture.settle()
        let home = try #require(fixture.homePage)
        let quick = try #require(home.sections.first { $0.id == .quickAccess })
        let desktop = try #require(quick.entries.first { $0.item.name == "Desktop" })
        let frame = try #require(home.iconFrame(of: desktop.id))
        #expect(home.commandClickOpensInNewTab(desktop.id))
        try middleClick(fixture, at: NSPoint(x: frame.midX, y: frame.midY), in: home.documentView)
        try await waitForTabs(fixture, count: 2)
        // Back on Home: ⌘-click opens the next one.
        let first = try #require(fixture.window?.tabs.first)
        fixture.window?.select(first)
        await fixture.settle()
        fixture.click(at: NSPoint(x: frame.midX, y: frame.midY), in: home.documentView, modifiers: .command)
        try await waitForTabs(fixture, count: 3)
        #expect(fixture.window?.activeTab?.location.isSameLocation(as: .folder(URL(filePath: fixture.home + "/Desktop", directoryHint: .isDirectory))) == true)
    }

    // MARK: A11Y-G113

    @Test func controlClickOpensTheMenuOnItemsTheBackgroundAndTheHeaders() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.pdf", typeDescription: "PDF Document")
        try await fixture.open("Documents")
        let before = fixture.popper.menus.count
        // An item.
        let item = try #require(fixture.namePoint(of: "notes.txt"))
        fixture.click(at: item, modifiers: .control)
        #expect(fixture.popper.menus.count == before + 1)
        #expect(fixture.selectedNames == ["notes.txt"])
        // The background.
        let empty = NSPoint(x: 40, y: fixture.outline.rect(ofRow: fixture.outline.numberOfRows - 1).maxY + 60)
        fixture.click(at: empty, modifiers: .control)
        #expect(fixture.popper.menus.count == before + 2)
        #expect(fixture.selectedNames.isEmpty)
        // A column header.
        let header = try #require(fixture.details?.headerView)
        let headerPoint = NSPoint(x: header.headerRect(ofColumn: 1).midX, y: header.bounds.midY)
        fixture.click(at: headerPoint, in: header, modifiers: .control)
        #expect(fixture.popper.menus.count == before + 3)
        #expect(fixture.details?.lastHeaderMenu != nil)
        // A group header.
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let details = try #require(fixture.details)
        let groupRow = try #require(details.tree.rows.firstIndex { $0.groupID != nil })
        let groupRect = fixture.outline.rect(ofRow: groupRow)
        let menus = fixture.popper.menus.count
        fixture.click(at: NSPoint(x: groupRect.midX, y: groupRect.midY), modifiers: .control)
        #expect(fixture.popper.menus.count == menus + 1)
    }

    @Test func controlClickOpensTheMenuInTheIconLayouts() async throws {
        let fixture = try await makeFixture()
        try await fixture.openGrid("Documents", layout: .mediumIcons)
        let before = fixture.popper.menus.count
        let item = try #require(fixture.gridIconPoint("notes.txt"))
        fixture.clickGrid(at: item, modifiers: .control)
        #expect(fixture.popper.menus.count == before + 1)
        let background = NSPoint(x: fixture.collection.bounds.maxX - 10, y: fixture.collection.bounds.maxY - 10)
        fixture.clickGrid(at: background, modifiers: .control)
        #expect(fixture.popper.menus.count == before + 2)
    }

    // MARK: A11Y-G043

    @Test func columnHeadersOfferMoveColumnLeftAndRight() async throws {
        let fixture = try await makeFixture()
        try await fixture.open("Documents")
        let columns = fixture.tab.viewSettings.columns.map(\.key)
        #expect(columns.count >= 3)
        let name = try #require(fixture.outline.tableColumns.first?.headerCell as? DetailsHeaderCell)
        #expect(name.accessibilityCustomActions()?.isEmpty == true)
        let second = try #require(fixture.outline.tableColumns[1].headerCell as? DetailsHeaderCell)
        let titles = (second.accessibilityCustomActions() ?? []).map(\.name)
        let left = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .columnMoveLeft))
        let right = AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .columnMoveRight))
        // Next to Name it cannot move left.
        #expect(titles == [right])
        let last = try #require(fixture.outline.tableColumns.last?.headerCell as? DetailsHeaderCell)
        let lastActions = last.accessibilityCustomActions() ?? []
        #expect(lastActions.map(\.name) == [left])
        // Performing the action moves the column like the header menu and announces it.
        let moved = last.key
        #expect(lastActions.first?.handler?() == true)
        await fixture.settle()
        let order = fixture.tab.viewSettings.columns.map(\.key)
        #expect(order[order.count - 2] == moved)
        #expect(fixture.outline.tableColumns[order.count - 2].identifier.rawValue == moved.rawValue)
    }
}
