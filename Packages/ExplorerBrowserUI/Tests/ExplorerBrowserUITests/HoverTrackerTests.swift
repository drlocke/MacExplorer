import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-143, VIEW-092, VIEW-191: hover highlight in the collection layouts.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct HoverTrackerTests {
    @Test func hoverHighlightsTheItemUnderThePointerAndFollowsTheSetting() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        let point = try #require(fixture.gridIconPoint("b.txt"))
        fixture.collection.updateHover(at: point, modifiers: [])
        #expect(grid.hoveredItem == fixture.rowID("b.txt"))
        #expect(fixture.gridView("b.txt")?.configuration?.state.isHovered == true)
        #expect(fixture.gridView("a.txt")?.configuration?.state.isHovered == false)
        // Live scrolling suppresses the hover (and the info tip).
        fixture.collection.setLiveScrolling(true)
        #expect(grid.hoveredItem == nil)
        fixture.collection.updateHover(at: point, modifiers: [])
        #expect(grid.hoveredItem == nil)
        fixture.collection.setLiveScrolling(false)
        try await fixture.set(false, for: AppSettings.Keys.viewHighlightOnHover)
        fixture.collection.updateHover(at: point, modifiers: [])
        #expect(grid.hoveredItem == nil)
    }

    @Test func hoverRevealsTheCheckBoxOfAnUnselectedItem() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewItemCheckBoxes.name: .bool(true)])
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .mediumIcons)
        #expect(fixture.gridView("b.txt")?.iconView.checkbox?.isHidden == true)
        let point = try #require(fixture.gridIconPoint("b.txt"))
        fixture.collection.updateHover(at: point, modifiers: [])
        // The item view applies the hover in its next layout pass; under load that pass comes
        // later than a fixed settle, so the check waits for it (the deadline is only a hang guard).
        try await eventuallyOnMain(timeout: .seconds(30), "the hovered item shows its check box") {
            fixture.collection.layoutSubtreeIfNeeded()
            return fixture.gridView("b.txt")?.iconView.checkbox?.isHidden == false
        }
        #expect(fixture.gridView("a.txt")?.iconView.checkbox?.isHidden == true)
    }

    @Test func singleClickModeUnderlinesTheHoveredName() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.generalClickItems.name: .string("singleClick")])
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let point = try #require(fixture.gridIconPoint("a.txt"))
        fixture.collection.updateHover(at: point, modifiers: [])
        #expect(fixture.gridView("a.txt")?.nameLabel.underlines == true)
        #expect(fixture.gridView("b.txt")?.nameLabel.underlines == false)
    }
}
