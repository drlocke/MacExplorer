import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-051, VIEW-052, A11Y-G006, A11Y-G004: group headers and the accessibility of rows.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GroupHeaderAccessibilityTests {
    private func groupedFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        for name in ["a.txt", "b.txt", "c.txt"] {
            fixture.fileSystem.addFile(fixture.home + "/Documents/" + name, typeDescription: "Text Document")
        }
        fixture.fileSystem.addFile(fixture.home + "/Documents/d.pdf", typeDescription: "PDF document")
        try await fixture.open("Documents")
        fixture.tab.updateView { $0.groupBy = .type }
        try await eventuallyOnMain { fixture.details?.tree.isGrouped == true }
        await fixture.settle()
        return fixture
    }

    private func headerCell(_ fixture: BrowserFixture, label: String) throws -> GroupHeaderView {
        let details = try #require(fixture.details)
        let node = try #require(details.tree.roots.first { $0.group?.label == label })
        let row = try #require(node.groupID.flatMap { details.tree.rowByGroup[$0] })
        return try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? GroupHeaderView)
    }

    @Test func headersShowTheLabelTheCountAndALine() async throws {
        let fixture = try await groupedFixture()
        let cell = try headerCell(fixture, label: "Text Document")
        #expect(cell.titleLabel.stringValue == "Text Document (3)")
        #expect(cell.chevron.image != nil)
        #expect(fixture.rowNames.contains("[Text Document]"))
    }

    @Test func headersAreLevelTwoHeadingsWithCountAndExpandedState() async throws {
        let fixture = try await groupedFixture()
        let cell = try headerCell(fixture, label: "Text Document")
        #expect(cell.accessibilityRole() == GroupHeaderView.headingRole)
        #expect(cell.accessibilityLabel() == "Text Document")
        #expect(cell.accessibilityHeadingLevel == 2)
        #expect(GroupHeaderView.headingLevelAttribute == NSAccessibility.Attribute(rawValue: "AXHeadingLevel").rawValue)
        #expect(cell.isAccessibilityExpanded())
        let groupID = try #require(cell.group?.id)
        LocalizationOverride.$language.withValue("en") {
            #expect(loc("group.accessibility.expanded \(3)") == "3 items, expanded")
            #expect(loc("group.accessibility.collapsed \(1)") == "1 item, collapsed")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(loc("group.accessibility.collapsed \(12)") == "12 Objekte, reduziert")
            #expect(loc("group.accessibility.expanded \(1)") == "1 Objekt, erweitert")
        }
        fixture.tab.setGroup(groupID, collapsed: true)
        await fixture.settle()
        let collapsed = try headerCell(fixture, label: "Text Document")
        #expect(!collapsed.isAccessibilityExpanded())
    }

    @Test func headerCustomActionsCollapseAndExpand() async throws {
        let fixture = try await groupedFixture()
        let cell = try headerCell(fixture, label: "Text Document")
        let actions = try #require(cell.accessibilityCustomActions())
        #expect(actions.count == 3)
        #expect(actions.map(\.name) == [
            AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupCollapse)),
            AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupCollapseAll)),
            AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupExpandAll)),
        ])
        #expect(actions[1].handler?() == true)
        #expect(fixture.tab.contents.collapsedGroups.count == 2)
        #expect(actions[2].handler?() == true)
        #expect(fixture.tab.contents.collapsedGroups.isEmpty)
        #expect(cell.accessibilityPerformPress())
        #expect(fixture.tab.contents.collapsedGroups.count == 1)
    }

    @Test func clickingTheLabelSelectsTheGroupAndTheChevronCollapses() async throws {
        let fixture = try await groupedFixture()
        let details = try #require(fixture.details)
        let node = try #require(details.tree.roots.first { $0.group?.label == "Text Document" })
        let row = try #require(node.groupID.flatMap { details.tree.rowByGroup[$0] })
        let cell = try headerCell(fixture, label: "Text Document")
        cell.layoutSubtreeIfNeeded()
        let labelPoint = fixture.outline.convert(NSPoint(x: cell.labelFrame.midX, y: cell.labelFrame.midY), from: cell)
        #expect(details.hit(at: labelPoint) == .groupHeader(node.groupID ?? "", .label))
        fixture.outline.mouseDown(with: fixture.mouse(.leftMouseDown, at: labelPoint))
        #expect(Set(fixture.selectedNames) == ["a.txt", "b.txt", "c.txt"])
        let chevronPoint = fixture.outline.convert(NSPoint(x: cell.chevronFrame.midX, y: cell.chevronFrame.midY), from: cell)
        #expect(details.hit(at: chevronPoint) == .groupHeader(node.groupID ?? "", .chevron))
        fixture.outline.mouseDown(with: fixture.mouse(.leftMouseDown, at: chevronPoint))
        #expect(fixture.tab.contents.collapsedGroups.contains(node.groupID ?? ""))
        await fixture.settle()
        // Items of the collapsed group are skipped by arrows but counted by Select All.
        #expect(!fixture.outline.isItemExpanded(node))
        #expect(fixture.outline.row(forItem: node) == row)
        fixture.tab.selection.selectAll()
        #expect(fixture.tab.selection.count == 4)
    }

    @Test func valueCellsReadSpokenSizesAndDates() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/big.bin", size: 2_202_010, modified: Date(timeIntervalSince1970: 1_790_000_000))
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let sizeIndex = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.size.rawValue })
        let cell = try #require(fixture.outline.view(atColumn: sizeIndex, row: 0, makeIfNecessary: true) as? ValueCellView)
        let spoken = try #require(cell.accessibilityLabel())
        #expect(spoken != cell.label.stringValue)
        #expect(!spoken.contains("MB"))
        let dateIndex = try #require(fixture.outline.tableColumns.firstIndex { $0.identifier.rawValue == PropertyKey.dateModified.rawValue })
        let dateCell = try #require(fixture.outline.view(atColumn: dateIndex, row: 0, makeIfNecessary: true) as? ValueCellView)
        #expect((dateCell.accessibilityLabel() ?? "").count > dateCell.label.stringValue.count)
        _ = fixture.record([.fileOpen, .fileRename, .fileProperties])
        details.refreshVisibleRows()
        let nameCell = try #require(fixture.outline.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NameCellView)
        #expect(nameCell.accessibilityLabel()?.hasPrefix("big.bin") == true)
        #expect(!(nameCell.accessibilityCustomActions() ?? []).isEmpty)
        #expect(details.outlineView.accessibilityRole() == .outline)
    }
}
