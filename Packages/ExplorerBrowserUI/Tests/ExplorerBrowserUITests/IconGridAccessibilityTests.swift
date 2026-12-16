import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G005, A11Y-G006, A11Y-G018, A11Y-G041: the list and grid semantics of the collection layouts.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct IconGridAccessibilityTests {
    private func fixture(count: Int = 1_000, layout: ViewLayout = .largeIcons, configure: (inout ViewSettings) -> Void = { _ in }) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...count).map { String(format: "item-%04d.txt", $0) }, in: "Documents")
        try await fixture.openGrid("Documents", layout: layout, configure: configure)
        return fixture
    }

    @Test func theContainerIsACollectionListWithTheFolderCountAndSelection() async throws {
        let fixture = try await fixture(count: 20)
        let collection = fixture.collection
        #expect(collection.isAccessibilityElement())
        #expect(collection.accessibilityRole() == .list)
        #expect(collection.accessibilitySubrole() == GridAccessibilityNames.collectionList)
        fixture.tab.selection.setSelection([fixture.rowID("item-0001.txt"), fixture.rowID("item-0002.txt"), fixture.rowID("item-0003.txt")])
        let value = LocalizationOverride.$language.withValue("en") { fixture.grid?.accessibility.containerValue }
        #expect(value == "\(fixture.tab.titleInfo.baseTitle), 20 items, 3 selected")
        let german = LocalizationOverride.$language.withValue("de") { fixture.grid?.accessibility.containerValue }
        #expect(german == "\(fixture.tab.titleInfo.baseTitle), 20 Objekte, 3 ausgewählt")
        #expect(LocalizationOverride.$language.withValue("de") { fixture.grid?.accessibility.containerLabel } == "Objekte")
    }

    @Test func everyItemIsAChildAndOnlyTheVisibleOnesAreVisibleChildren() async throws {
        let fixture = try await fixture()
        let children = try #require(fixture.collection.accessibilityChildren())
        #expect(children.count == 1_000)
        let visible = try #require(fixture.collection.accessibilityVisibleChildren())
        #expect(!visible.isEmpty)
        #expect(visible.count < 200)
        let first = try #require(children.first as? GridItemElement)
        #expect(first.itemID == fixture.rowID("item-0001.txt"))
        #expect(first.accessibilityRole() == .cell)
        #expect(first.accessibilityIndex() == 0)
        #expect(first.accessibilityRowIndexRange() == NSRange(location: 0, length: 1))
        let perRow = try #require(fixture.grid?.gridLayout.geometry.itemsPerRow)
        let second = try #require(children[perRow] as? GridItemElement)
        #expect(second.accessibilityRowIndexRange() == NSRange(location: 1, length: 1))
        #expect(second.accessibilityColumnIndexRange() == NSRange(location: 0, length: 1))
        #expect(fixture.collection.accessibilityColumnCount() == perRow)
        #expect(fixture.collection.accessibilityRowCount() == (1_000 + perRow - 1) / perRow)
        // The cached array serves later calls; the element identity is stable.
        let again = try #require(fixture.collection.accessibilityChildren())
        let againFirst = again.first as? GridItemElement
        #expect(againFirst === first)
        #expect(fixture.grid?.accessibility.childrenBuildCount == 1)
    }

    @Test func itemsSpeakTheSameLabelAsDetailsAndOffScreenItemsScrollIntoView() async throws {
        let fixture = try await fixture()
        let children = try #require(fixture.collection.accessibilityChildren())
        let element = try #require(children.first as? GridItemElement)
        let label = try #require(element.accessibilityLabel())
        #expect(label.hasPrefix("item-0001.txt"))
        #expect(element.accessibilityIdentifier()?.hasPrefix("fileList.item.") == true)
        // The last item is off screen; asking to scroll to it reveals it fully.
        let last = try #require(children.last as? GridItemElement)
        #expect(fixture.controller?.visibleItemIDs.contains(last.itemID) == false)
        last.scrollToVisible()
        await fixture.settleGrid()
        #expect(fixture.controller?.visibleItemIDs.contains(last.itemID) == true)
        let frame = try #require(fixture.gridFrame("item-1000.txt"))
        #expect(fixture.collection.visibleRect.contains(frame))
        #expect(last.accessibilityFrame().width > 0)
    }

    @Test func accessibilitySelectionAndActionsReachTheModel() async throws {
        let fixture = try await fixture(count: 30)
        let recorder = fixture.record([.fileOpen])
        let children = try #require(fixture.collection.accessibilityChildren())
        let third = try #require(children[2] as? GridItemElement)
        third.setAccessibilitySelected(true)
        #expect(fixture.selectedNames == ["item-0003.txt"])
        #expect(third.isAccessibilitySelected())
        let fifth = try #require(children[4] as? GridItemElement)
        fixture.collection.setAccessibilitySelectedChildren([third, fifth])
        #expect(fixture.selectedNames == ["item-0003.txt", "item-0005.txt"])
        #expect(fixture.collection.accessibilitySelectedChildren()?.count == 2)
        #expect(third.accessibilityPerformPress())
        try await eventuallyOnMain { recorder.commands == [.fileOpen] }
        #expect(third.accessibilityPerformShowMenu())
        #expect(fixture.popper.lastMenu != nil)
        #expect(!(third.accessibilityCustomActions() ?? []).isEmpty)
    }

    @Test func groupsAreSectionListsWhoseFirstChildIsTheHeading() async throws {
        let fixture = try await BrowserFixture.make()
        for index in 1...4 { fixture.fileSystem.addFile(fixture.home + "/Documents/a\(index).txt", typeDescription: "Text Document") }
        for index in 1...2 { fixture.fileSystem.addFile(fixture.home + "/Documents/b\(index).pdf", typeDescription: "PDF document") }
        try await fixture.openGrid("Documents", layout: .mediumIcons) { $0.preset.groupBy = .type }
        try await eventuallyOnMain { fixture.grid?.isGrouped == true }
        await fixture.settleGrid()
        let collection = fixture.collection
        #expect(collection.accessibilitySubrole() == nil)
        let sections = try #require(collection.accessibilityChildren())
        #expect(sections.count == 2)
        let section = try #require(sections.first as? GridSectionElement)
        #expect(section.accessibilityRole() == .list)
        #expect(section.accessibilitySubrole() == GridAccessibilityNames.sectionList)
        let members = try #require(section.accessibilityChildren())
        let heading = try #require(members.first as? GridHeaderElement)
        #expect(heading.accessibilityRole() == GroupHeaderView.headingRole)
        #expect(heading.accessibilityHeadingLevel == 2)
        #expect(heading.isAccessibilityExpanded())
        #expect(heading.accessibilityLabel() == fixture.grid?.group(withID: heading.groupID)?.label)
        #expect((heading.accessibilityCustomActions() ?? []).count == 3)
        #expect(members.count == 1 + (fixture.grid?.displayedCount(ofSection: 0) ?? 0))
        let parent = (members[1] as? GridItemElement)?.accessibilityParent() as? GridSectionElement
        #expect(parent === section)
        // Pressing the heading collapses the group; the value says so.
        #expect(heading.accessibilityPerformPress())
        try await eventuallyOnMain { fixture.tab.contents.collapsedGroups.contains(heading.groupID) }
        await fixture.settleGrid()
        #expect(!heading.isAccessibilityExpanded())
        let value = LocalizationOverride.$language.withValue("en") { heading.accessibilityValue() as? String }
        #expect(value?.contains("collapsed") == true)
        #expect(section.accessibilityChildren()?.count == 1)
    }

    @Test func theEmptyStateIsAChildWithTheStateAsValue() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders([], in: "Empty")
        try await fixture.openGrid("Empty", layout: .largeIcons)
        let grid = try #require(fixture.grid)
        #expect(grid.accessibility.emptyStateLabel != nil)
        let element = try #require(grid.accessibility.emptyStateAccessibilityElement)
        #expect(element.accessibilityRole() == .staticText)
        #expect(fixture.collection.accessibilityValue() as? String == grid.accessibility.emptyStateValue)
        #expect(fixture.controller?.contentState.showsItems == false)
    }

    @Test func listTilesAndContentItemsAreGroups() async throws {
        let fixture = try await fixture(count: 10, layout: .list)
        #expect((fixture.collection.accessibilityChildren()?.first as? GridItemElement)?.accessibilityRole() == .group)
        try await fixture.switchLayout(.tiles)
        #expect((fixture.collection.accessibilityChildren()?.first as? GridItemElement)?.accessibilityRole() == .group)
        let label = (fixture.collection.accessibilityChildren()?.first as? GridItemElement)?.accessibilityLabel()
        try await fixture.switchLayout(.smallIcons)
        let element = fixture.collection.accessibilityChildren()?.first as? GridItemElement
        #expect(element?.accessibilityRole() == .cell)
        // Switching layouts does not change what is heard.
        #expect(element?.accessibilityLabel() == label)
    }
}
