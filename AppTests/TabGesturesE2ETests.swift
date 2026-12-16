import AppKit
import ExplorerChromeUI
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// A11Y-G113: a ⌃-click (the secondary click of a one-button mouse) on a tab, a breadcrumb
    /// segment and a navigation-pane row of a real window opens that element's context menu and
    /// neither selects nor navigates. AppKit delivers a ⌃-click by asking the view's
    /// `menu(for:)` first and then sending the ⌃-mouse-down; both are sent here the same way (the
    /// menus land on the fixture's recording menu popper, nothing appears on screen).
    @Suite(.timeLimit(.minutes(2))) struct TabGesturesE2ETests {
        /// The view below `root` with an accessibility identifier.
        static func view(identifiedBy identifier: String, in root: NSView) -> NSView? {
            if root.accessibilityIdentifier() == identifier { return root }
            for subview in root.subviews {
                if let found = view(identifiedBy: identifier, in: subview) { return found }
            }
            return nil
        }

        /// A ⌃-mouse-down at a point of a view (in its own coordinates).
        static func controlClick(at point: NSPoint, in view: NSView) throws -> NSEvent {
            let window = try #require(view.window, "the view is in a window")
            return try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: .control,
                                                   timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                   eventNumber: 1, clickCount: 1, pressure: 1))
        }

        /// Sends a ⌃-click the way AppKit does: `menu(for:)`, then the mouse-down.
        static func sendControlClick(to view: NSView, at point: NSPoint? = nil) throws {
            let event = try controlClick(at: point ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
            if let menu = view.menu(for: event) {
                // AppKit would pop up a menu the view returns; the chrome's views show their own.
                Issue.record("\(type(of: view)) returned an AppKit menu instead of showing its own: \(menu.items.map(\.title))")
            }
            view.mouseDown(with: event)
        }

        @Test func controlClickOnATabOpensItsMenuWithoutActivatingIt() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let (window, active) = try await fixture.openKeyWindow(at: documents)
            let background = window.openTab(at: .appFolder(fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)), activate: false)
            let controller = try fixture.assembly(of: window).controller
            let identifier = AccessibilityIdentifier.tab(background.id.uuidString)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab strip shows the background tab") {
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                return Self.view(identifiedBy: identifier, in: controller.tabStrip) != nil
            }
            let tabView = try #require(Self.view(identifiedBy: identifier, in: controller.tabStrip), "the background tab's view")
            let menus = fixture.popper.menus.count
            try Self.sendControlClick(to: tabView)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab's context menu opens") { fixture.popper.menus.count == menus + 1 }
            let menu = try #require(fixture.popper.menus.last)
            #expect(!menu.items.filter { !$0.isSeparatorItem }.isEmpty, "the menu has the tab's commands")
            await settle(200)
            #expect(window.activeTab === active, "the ⌃-clicked tab is not activated")
            #expect(fixture.popper.menus.count == menus + 1, "one menu, not two")
        }

        @Test func controlClickOnABreadcrumbSegmentOpensItsMenuWithoutNavigating() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let invoices = try fixture.folder("Documents/Invoices")
            let (window, tab) = try await fixture.openKeyWindow(at: invoices)
            let controller = try fixture.assembly(of: window).controller
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            await settle(200)
            let segments = BreadcrumbModel(location: tab.location, context: fixture.app.breadcrumbContext).segments
            // The "Documents" segment (the parent of the shown folder).
            let index = try #require(segments.lastIndex { $0.location.folderURL?.lastPathComponent == "Documents" }, "a Documents segment: \(segments.map(\.title))")
            let segment = try #require(Self.view(identifiedBy: AccessibilityIdentifier.breadcrumbSegment(index), in: controller.navigationBar),
                                       "the segment's view")
            let menus = fixture.popper.menus.count
            let history = tab.history.back.count
            try Self.sendControlClick(to: segment)
            try await eventuallyOnMain(timeout: .seconds(5), "the segment's context menu opens") { fixture.popper.menus.count == menus + 1 }
            await settle(300)
            #expect(tab.location.folderURL?.lastPathComponent == "Invoices", "the ⌃-click does not navigate")
            #expect(tab.history.back.count == history, "and adds no history entry")
        }

        @Test func controlClickOnANavigationPaneRowOpensItsMenuWithoutSelectingIt() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let documents = try fixture.folder("Documents")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            let controller = try fixture.assembly(of: window).controller
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            let root = try #require(controller.window?.contentView)
            let outline = try #require(Self.view(identifiedBy: "navigationPane.outline", in: root) as? NSOutlineView, "the navigation pane's tree")
            try await eventuallyOnMain(timeout: .seconds(5), "the tree has rows") { outline.numberOfRows > 3 }
            let selected = outline.selectedRow
            // A row other than the selected one.
            let row = try #require((0..<outline.numberOfRows).first { $0 != selected && outline.rect(ofRow: $0).height > 0 && outline.view(atColumn: 0, row: $0, makeIfNecessary: true) != nil })
            let rect = outline.rect(ofRow: row)
            let menus = fixture.popper.menus.count
            try Self.sendControlClick(to: outline, at: NSPoint(x: rect.midX, y: rect.midY))
            try await eventuallyOnMain(timeout: .seconds(5), "the row's context menu opens") { fixture.popper.menus.count == menus + 1 }
            await settle(300)
            #expect(fixture.popper.menus.count == menus + 1, "menu(for:) shows the menu once; the ⌃-mouse-down adds none")
            #expect(outline.selectedRow == selected, "the ⌃-clicked row is not selected")
            #expect(tab.location.folderURL?.lastPathComponent == "Documents", "and nothing is opened")
        }
    }
}
