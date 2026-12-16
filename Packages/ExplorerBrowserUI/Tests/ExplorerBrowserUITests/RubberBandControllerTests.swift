import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-183, VIEW-143, A11Y-G065: rubber band, hover and the timing inventory.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct RubberBandControllerTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...10).map { String(format: "item-%02d.txt", $0) }, in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        return fixture
    }

    private func band(_ fixture: BrowserFixture, modifiers: NSEvent.ModifierFlags) throws -> RubberBandController {
        let details = try #require(fixture.details)
        return RubberBandController(surface: details, selection: fixture.tab.selection, hostView: fixture.outline)
    }

    @Test func aPlainBandSelectsExactlyTheIntersectedRowsLive() async throws {
        let fixture = try await fixture()
        let outline = fixture.outline
        let band = try band(fixture, modifiers: [])
        let start = NSPoint(x: 300, y: outline.rect(ofRow: 1).midY)
        band.begin(at: start, modifiers: [])
        band.update(to: NSPoint(x: 320, y: outline.rect(ofRow: 3).midY))
        #expect(fixture.selectedNames == ["item-02.txt", "item-03.txt", "item-04.txt"])
        band.update(to: NSPoint(x: 320, y: outline.rect(ofRow: 5).midY))
        #expect(fixture.selectedNames.count == 5)
        band.end()
        #expect(RubberBandController.mode(for: []) == .replace)
    }

    @Test func commandTogglesAndShiftAddsRelativeToTheStartSelection() async throws {
        let fixture = try await fixture()
        let outline = fixture.outline
        fixture.tab.selection.setSelection([fixture.rowID("item-02.txt"), fixture.rowID("item-08.txt")])
        let toggle = try band(fixture, modifiers: .command)
        toggle.begin(at: NSPoint(x: 300, y: outline.rect(ofRow: 1).midY), modifiers: .command)
        toggle.update(to: NSPoint(x: 310, y: outline.rect(ofRow: 2).midY))
        #expect(fixture.selectedNames == ["item-03.txt", "item-08.txt"])
        toggle.end()
        fixture.tab.selection.setSelection([fixture.rowID("item-09.txt")])
        let add = try band(fixture, modifiers: .shift)
        add.begin(at: NSPoint(x: 300, y: outline.rect(ofRow: 0).midY), modifiers: .shift)
        add.update(to: NSPoint(x: 310, y: outline.rect(ofRow: 1).midY))
        #expect(fixture.selectedNames == ["item-01.txt", "item-02.txt", "item-09.txt"])
        add.end()
    }

    @Test func aDragFromTheEmptyPartOfARowStartsABandAndFromTheNameADrag() async throws {
        let fixture = try await fixture()
        let details = try #require(fixture.details)
        let empty = try #require(fixture.emptyRowPoint(of: "item-02.txt"))
        let name = try #require(fixture.namePoint(of: "item-02.txt"))
        #expect(details.hit(at: empty) == .item(fixture.rowID("item-02.txt"), .background))
        #expect(details.hit(at: name) == .item(fixture.rowID("item-02.txt"), .name))
        let plan = fixture.context.selection.mouseDown(hit: details.hit(at: empty), modifiers: [], clickCount: 1, timestamp: 1)
        #expect(plan == .rubberBandCandidate)
        let dragPlan = fixture.context.selection.mouseDown(hit: details.hit(at: name), modifiers: [], clickCount: 1, timestamp: 2)
        #expect(dragPlan == .dragCandidate(fixture.rowID("item-02.txt")))
        let below = NSPoint(x: 20, y: fixture.outline.rect(ofRow: 9).maxY + 30)
        #expect(details.hit(at: below) == .background)
    }

    @Test func hoverHighlightsTheRowUnderThePointerAndFollowsTheSetting() async throws {
        let fixture = try await fixture()
        let details = try #require(fixture.details)
        let point = try #require(fixture.emptyRowPoint(of: "item-04.txt"))
        fixture.outline.updateHover(at: point, modifiers: [])
        let row = try #require(details.tree.firstRow(of: fixture.rowID("item-04.txt")))
        #expect(details.hoveredRow == row)
        #expect((fixture.outline.rowView(atRow: row, makeIfNecessary: false) as? DetailsRowView)?.isHovered == true)
        fixture.outline.setLiveScrolling(true)
        #expect(details.hoveredRow == nil)
        fixture.outline.setLiveScrolling(false)
        try await fixture.set(false, for: AppSettings.Keys.viewHighlightOnHover)
        fixture.outline.updateHover(at: point, modifiers: [])
        #expect(details.hoveredRow == nil)
    }

    @Test func theTimingInventoryUsesTheSystemIntervals() {
        let timing = InteractionTiming(doubleClickInterval: { 0.5 }, keyRepeatDelay: { 0.4 }, toolTipDelay: { 1 })
        #expect(!timing.isSlowClick(elapsed: 0.4))
        #expect(timing.isSlowClick(elapsed: 0.5))
        #expect(timing.isSlowClick(elapsed: 2.0))
        #expect(!timing.isSlowClick(elapsed: 2.1))
        #expect(InteractionTiming.hoverSelectionDelay == 0.4)
        #expect(InteractionTiming.accessRecheckInterval == 5)
        #expect(InteractionTiming.keyboardInfoTipDelay == 1)
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        var settings = AppSettings()
        settings[AppSettings.Keys.accessibilityTypeAheadDelay] = 1
        #expect(abs(timing.typeAheadTimeout(settings: settings, environment: environment) - 1.2) < 0.000_1)
        settings[AppSettings.Keys.accessibilityTypeAheadDelay] = 4
        #expect(timing.typeAheadTimeout(settings: settings, environment: environment) == 4)
    }
}
