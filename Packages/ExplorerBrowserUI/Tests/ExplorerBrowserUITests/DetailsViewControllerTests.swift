import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-007, VIEW-020 … VIEW-025, VIEWS-G251, VIEW-012: the Details table.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DetailsViewControllerTests {
    @Test func columnsFollowTheViewSettingsWithNameFirst() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let settingsKeys = fixture.tab.viewSettings.columns.map(\.key)
        let tableKeys = fixture.outline.tableColumns.map { PropertyKey(rawValue: $0.identifier.rawValue) }
        #expect(tableKeys == settingsKeys)
        #expect(tableKeys.first == .name)
        for (column, setting) in zip(fixture.outline.tableColumns, fixture.tab.viewSettings.columns) {
            // Name fills the empty space (VIEW-025).
            #expect(setting.key == .name ? column.width >= setting.width : abs(column.width - setting.width) < 1)
            #expect(column.minWidth == 20)
            #expect(column.maxWidth == 2000)
            #expect(column.resizingMask.contains(.userResizingMask))
            #expect(column.headerCell is DetailsHeaderCell)
        }
        let sizeColumn = try #require(fixture.outline.tableColumns.first { $0.identifier.rawValue == PropertyKey.size.rawValue })
        #expect((sizeColumn.headerCell as? DetailsHeaderCell)?.alignment == .right)
    }

    /// The listing reports no tags; they are read with the details of the visible rows, also
    /// without a Tags column.
    @Test func theNamesShowTheirTagDotsWithoutATagsColumn() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        var details = ItemDetails()
        details.tags = [FinderTag(name: "Work", color: .blue)]
        fixture.fileSystem.setDetails(details, for: fixture.home + "/Documents/a.txt")
        try await fixture.open("Documents")
        #expect(!fixture.tab.viewSettings.columns.contains { $0.key == .tags })
        func cell() -> NameCellView? { fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView }
        try await eventuallyOnMain("the dot appears") { cell()?.tagDots.isHidden == false && cell()?.tagDots.tags.map(\.color) == [.blue] }
        try await fixture.set(false, for: AppSettings.Keys.viewIconsTagDots)
        #expect(cell()?.tagDots.isHidden == true)
    }

    @Test func checkingAColumnAddsItAtTheEndAndRemovingItDropsIt() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        ColumnHeaderMenu.toggleColumn(.dateCreated, in: fixture.tab)
        await fixture.settle()
        #expect(fixture.outline.tableColumns.last?.identifier.rawValue == PropertyKey.dateCreated.rawValue)
        #expect(fixture.tab.viewSettings.columns.last?.key == .dateCreated)
        ColumnHeaderMenu.toggleColumn(.dateCreated, in: fixture.tab)
        ColumnHeaderMenu.toggleColumn(.name, in: fixture.tab)
        await fixture.settle()
        #expect(!fixture.outline.tableColumns.contains { $0.identifier.rawValue == PropertyKey.dateCreated.rawValue })
        #expect(fixture.outline.tableColumns.first?.identifier.rawValue == PropertyKey.name.rawValue)
    }

    @Test func nameCannotBeMovedAndNothingCanBeDroppedBeforeIt() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        #expect(!details.outlineView(fixture.outline, shouldReorderColumn: 0, toColumn: 2))
        #expect(!details.outlineView(fixture.outline, shouldReorderColumn: 2, toColumn: 0))
        #expect(details.outlineView(fixture.outline, shouldReorderColumn: 2, toColumn: 1))
    }

    @Test func movingAColumnIsStoredPerFolder() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let before = fixture.tab.viewSettings.columns.map(\.key)
        let moved = before[2]
        #expect(ColumnHeaderMenu.moveColumn(moved, by: -1, in: fixture.tab, context: fixture.context))
        await fixture.settle()
        #expect(fixture.tab.viewSettings.columns.map(\.key)[1] == moved)
        #expect(fixture.outline.tableColumns[1].identifier.rawValue == moved.rawValue)
        #expect(!ColumnHeaderMenu.moveColumn(before[1], by: -5, in: fixture.tab, context: fixture.context) || fixture.tab.viewSettings.columns.first?.key == .name)
        #expect(!ColumnHeaderMenu.moveColumn(.name, by: 1, in: fixture.tab, context: fixture.context))
    }

    @Test func userResizedWidthsAreStoredAndRestored() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let column = fixture.outline.tableColumns[1]
        column.width = 333
        details.persistColumnWidths(fixture.context)
        await fixture.settle()
        let key = PropertyKey(rawValue: column.identifier.rawValue)
        #expect(fixture.tab.viewSettings.columns.first { $0.key == key }?.width == 333)
        column.width = 5_000
        #expect(column.width <= 2_000)
    }

    @Test func alternatingRowsFollowTheSetting() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        #expect(!fixture.outline.usesAlternatingRowBackgroundColors)
        try await fixture.set(true, for: AppSettings.Keys.viewDetailsAlternatingRows)
        #expect(fixture.outline.usesAlternatingRowBackgroundColors)
    }

    @Test func fitColumnsToWindowSwitchesToUniformAutoresizing() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        #expect(fixture.outline.columnAutoresizingStyle == .noColumnAutoresizing)
        try await fixture.set(true, for: AppSettings.Keys.viewDetailsFitColumnsToWindow)
        #expect(fixture.outline.columnAutoresizingStyle == .uniformColumnAutoresizingStyle)
    }

    @Test func rowHeightsFollowCompactViewAndTheDetailsIconSize() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let normal = fixture.outline.rowHeight
        #expect(normal >= 24)
        try await fixture.set(true, for: AppSettings.Keys.viewCompactView)
        #expect(fixture.outline.rowHeight < normal)
        try await fixture.set(false, for: AppSettings.Keys.viewCompactView)
        fixture.tab.updateView { $0.detailsIconSize = 32 }
        await fixture.settle()
        #expect(fixture.outline.rowHeight >= 36)
        let cell = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        #expect(cell.iconFrame.width == 32)
    }

    @Test func typeSelectAndCellExpansionAreConfigured() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        #expect(!fixture.outline.allowsTypeSelect)
        #expect(fixture.outline.allowsColumnReordering)
        #expect(fixture.outline.style == .fullWidth)
        let details = try #require(fixture.details)
        #expect(details.outlineView(fixture.outline, shouldShowCellExpansionFor: nil, item: details.tree.rows[0]))
        #expect(fixture.outline.accessibilityRole() == .outline)
    }

    @Test func externalAdditionsInsertRowsWithoutAFullReload() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "c.txt"], in: "Documents")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let reloads = details.reloadCount
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let added = fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { fixture.rowNames == ["a.txt", "b.txt", "c.txt"] }
        #expect(details.reloadCount == reloads)
        #expect(details.incrementalUpdateCount >= 1)
        #expect(fixture.outline.numberOfRows == 3)
    }

    @Test func groupsBecomeGroupRowsAndCollapseLikeTheModel() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        fixture.files(["c.pdf"], in: "Documents")
        try await fixture.open("Documents")
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        let details = try #require(fixture.details)
        let header = try #require(details.tree.rows.first)
        #expect(header.groupID != nil)
        #expect(details.outlineView(fixture.outline, isGroupItem: header))
        #expect(!details.outlineView(fixture.outline, shouldSelectItem: header))
        #expect(fixture.outline.numberOfRows == details.tree.rows.count)
        let groupID = try #require(header.groupID)
        fixture.tab.setGroup(groupID, collapsed: true)
        try await eventuallyOnMain { details.tree.collapsedGroups.contains(groupID) }
        await fixture.settle()
        #expect(!fixture.outline.isItemExpanded(header))
        #expect(fixture.outline.numberOfRows == details.tree.rows.count)
        #expect(fixture.outline.frameOfOutlineCell(atRow: 0) == .zero)
    }
}
