import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G133 (help rows K13, K15), A11Y-G047: the window chains its areas explicitly; the content
/// area joins the chain with its own key views, so with Keyboard navigation on ⇧Tab from the
/// rows reaches the Details column headers, Tab from the headers returns to the rows and the
/// chain then continues with the next area; with Keyboard navigation off the headers are no stop.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ContentKeyViewLoopTests {
    /// Documents in Details inside a window whose chain is explicit, like the chrome's:
    /// `before` → content area → `after`.
    private func makeWindow(keyboardNavigation: Bool) async throws -> (BrowserFixture, before: NSButton, after: NSButton) {
        let fixture = try await BrowserFixture.make()
        fixture.accessibilitySource.change { $0.fullKeyboardAccessEnabled = keyboardNavigation }
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let window = try #require(fixture.hostWindow)
        // Two other areas of the window (a pane before and one after the content area).
        let before = AlwaysKeyButton(title: "Before", target: nil, action: nil)
        let after = AlwaysKeyButton(title: "After", target: nil, action: nil)
        before.frame = NSRect(x: 0, y: 0, width: 60, height: 24)
        after.frame = NSRect(x: 70, y: 0, width: 60, height: 24)
        controller.view.addSubview(before)
        controller.view.addSubview(after)
        window.autorecalculatesKeyViewLoop = false
        before.nextKeyView = controller.view
        controller.view.nextKeyView = after
        after.nextKeyView = before
        await fixture.settle()
        return (fixture, before, after)
    }

    @Test func withKeyboardNavigationOnShiftTabFromTheRowsReachesTheColumnHeaders() async throws {
        let (fixture, before, after) = try await makeWindow(keyboardNavigation: true)
        let window = try #require(fixture.hostWindow)
        let details = try #require(fixture.details)
        let outline = fixture.outline
        let recorder = fixture.record([.windowFocusNextArea, .windowFocusPreviousArea])
        #expect(details.headerView.canBecomeKeyView)
        #expect(window.makeFirstResponder(outline))

        // ⇧Tab from the rows: the column headers (the first column gets the focus).
        outline.keyDown(with: fixture.key(0x30, "\u{19}", modifiers: .shift))
        #expect(window.firstResponder === details.headerView)
        #expect(details.headerView.focusedColumn == 0)
        // Tab from the headers returns to the rows.
        details.headerView.keyDown(with: fixture.key(0x30, "\t"))
        #expect(window.firstResponder === outline)
        // ⇧Tab from the headers leaves the content area backwards.
        outline.keyDown(with: fixture.key(0x30, "\u{19}", modifiers: .shift))
        #expect(window.firstResponder === details.headerView)
        details.headerView.keyDown(with: fixture.key(0x30, "\u{19}", modifiers: .shift))
        #expect(window.firstResponder === before)
        // The window's chain enters the content area at the headers, then the rows, then the
        // next area.
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === details.headerView)
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === outline)
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === after)
        // Tab from the rows still cycles the window's areas (F6 order).
        #expect(window.makeFirstResponder(outline))
        outline.keyDown(with: fixture.key(0x30, "\t"))
        try await eventuallyOnMain { recorder.commands == [.windowFocusNextArea] }
    }

    @Test func withKeyboardNavigationOffTheHeadersAreNoTabStop() async throws {
        let (fixture, before, after) = try await makeWindow(keyboardNavigation: false)
        let window = try #require(fixture.hostWindow)
        let details = try #require(fixture.details)
        let outline = fixture.outline
        let recorder = fixture.record([.windowFocusNextArea, .windowFocusPreviousArea])
        #expect(!details.headerView.canBecomeKeyView)
        #expect(window.makeFirstResponder(before))
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === outline, "the rows are the content area's stop")
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === after)
        window.selectPreviousKeyView(nil)
        #expect(window.firstResponder === outline)
        window.selectPreviousKeyView(nil)
        #expect(window.firstResponder === before)
        // ⇧Tab from the rows cycles the areas backwards; the headers are skipped.
        #expect(window.makeFirstResponder(outline))
        outline.keyDown(with: fixture.key(0x30, "\u{19}", modifiers: .shift))
        #expect(window.firstResponder !== details.headerView)
        try await eventuallyOnMain { recorder.commands == [.windowFocusPreviousArea] }
    }

    @Test func aLayoutSwitchKeepsTheContentAreaInTheChain() async throws {
        let (fixture, before, after) = try await makeWindow(keyboardNavigation: false)
        let window = try #require(fixture.hostWindow)
        try await fixture.switchLayout(.largeIcons)
        #expect(window.makeFirstResponder(before))
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === fixture.collection)
        window.selectNextKeyView(nil)
        #expect(window.firstResponder === after)
    }
}

/// A button that is a Tab stop whatever the system's Keyboard navigation setting.
private final class AlwaysKeyButton: NSButton {
    override var canBecomeKeyView: Bool { true }
    override var acceptsFirstResponder: Bool { true }
}
