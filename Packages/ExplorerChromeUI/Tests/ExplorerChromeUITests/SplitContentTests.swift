import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Two folders side by side in the window (TAB-083).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct SplitContentTests {
    /// A window with Documents and Downloads side by side; every folder has its own view.
    private func split(_ fixture: ChromeFixture) async throws -> (window: WindowModel, controller: ExplorerWindowController, companion: TabModel) {
        let window = try await fixture.openWindow(at: "Documents")
        let controller = fixture.makeController(window)
        var controllers: [UUID: NSViewController] = [:]
        controller.contentProvider = { tab in
            if let known = controllers[tab.id] { return known }
            let made = NSViewController()
            made.view = NSView()
            controllers[tab.id] = made
            return made
        }
        controller.window?.setContentSize(NSSize(width: 1100, height: 700))
        let companion = try #require(window.openSplit(at: fixture.location("Downloads")))
        try await fixture.waitUntilLoaded(companion)
        try await eventuallyOnMain("both sides are shown") { controller.splitContent.sides.count == 2 }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        return (window, controller, companion)
    }

    @Test func bothFoldersHaveAHeaderAContentAndAStatusLine() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, _) = try await split(fixture)
        let sides = controller.splitContent.sides
        #expect(sides.map(\.header.label.stringValue) == ["alex › Documents", "alex › Downloads"])
        #expect(sides.map(\.isActive) == [true, false])
        #expect(sides.allSatisfy { !$0.statusLabel.stringValue.isEmpty && $0.controller?.view.superview === $0.contentView })
        #expect(abs(sides[0].frame.width - sides[1].frame.width) <= 2)
        #expect(sides[0].frame.maxX <= sides[1].frame.minX)
        window.setSplitFraction(0.3)
        try await eventuallyOnMain("the divider follows") { controller.splitContent.divider.fraction == 0.3 }
        controller.splitContent.layoutSides()
        #expect(sides[0].frame.width < sides[1].frame.width)
    }

    @Test func theActiveSideFollowsTheModelAndTheFocus() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, companion) = try await split(fixture)
        window.focusSide(companion)
        try await eventuallyOnMain("the header moves") { controller.splitContent.sides.map(\.isActive) == [false, true] }
        let first = try #require(controller.splitContent.sides.first?.controller?.view)
        controller.explorerWindow?.onFocusEntered?(first)
        #expect(window.activeTab !== companion)
    }

    @Test func anotherSplitTabKeepsItsCountsUpToDate() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/note.txt")
        let (window, controller, _) = try await split(fixture)
        // The window already shows a split tab, so the same content controller takes the new sides.
        let second = window.openTab(at: fixture.location("Downloads"))
        let companion = try #require(window.openSplit(at: fixture.location("Documents")))
        try await eventuallyOnMain("the new sides are shown") { controller.splitContent.sides.map(\.tab.id) == [second.id, companion.id] }
        try await fixture.waitUntilLoaded(second)
        try await fixture.waitUntilLoaded(companion)
        #expect(!companion.contents.snapshot.items.isEmpty)
        try await eventuallyOnMain("the status lines follow the loaded folders") {
            controller.splitContent.sides.allSatisfy { $0.statusLabel.stringValue == SplitSideView.statusText(of: $0.tab) }
        }
    }

    @Test func switchingOffShowsTheActiveFolderAlone() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, companion) = try await split(fixture)
        let shown = try #require(controller.splitContent.sides.last?.controller)
        window.focusSide(companion)
        window.closeSplit()
        try await eventuallyOnMain("one folder") { controller.splitContent.sides.isEmpty }
        #expect(shown.parent !== controller.splitContent)
        #expect(controller.showsContent(shown))
    }

    @Test func neitherSideGetsTooNarrow() {
        #expect(SplitContentViewController.leadingWidth(total: 1001, fraction: 0.5) == 500)
        #expect(SplitContentViewController.leadingWidth(total: 1001, fraction: 0.01) == SplitContentViewController.minimumSideWidth)
        #expect(SplitContentViewController.leadingWidth(total: 1001, fraction: 0.99) == 1000 - SplitContentViewController.minimumSideWidth)
        #expect(SplitContentViewController.leadingWidth(total: 101, fraction: 0.9) == 50)
    }
}
