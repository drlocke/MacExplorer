import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// A11Y-G001 in a browser window: the accessibility tree reads the regions in the visual order
/// of §5.2 (tab strip → navigation bar → command bar → navigation pane → content →
/// details/preview pane → status bar), although the views are stacked for drawing with the body
/// first, and the command-bar buttons carry their stable `commandBar.<commandID>` identifiers
/// where the tree exposes them.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct AccessibilityReadingOrderTests {
    /// The regions in reading order, by accessibility identifier.
    static let readingOrder = ["tabStrip", "navigationBar", "commandBar", "navigationPane", AccessibilityIdentifier.fileList, "rightPane", "statusBar"]

    /// Every element `accessibilityChildren()` reaches below `root`, depth first (views that are
    /// not accessibility elements are passed through, like assistive technology does).
    static func elements(of root: Any, limit: Int = 5_000) -> [NSObject] {
        var result: [NSObject] = []
        var seen = Set<ObjectIdentifier>()
        func visit(_ element: Any, depth: Int) {
            guard result.count < limit, depth < 40, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? NSView, view.isHiddenOrHasHiddenAncestor { return }
            guard let accessible = object as? any NSAccessibilityProtocol else { return }
            if (object as? NSView).map({ $0.isAccessibilityElement() }) ?? true { result.append(object) }
            for child in accessible.accessibilityChildren() ?? [] { visit(child, depth: depth + 1) }
        }
        visit(root, depth: 0)
        return result
    }

    /// A window with two tabs, the details pane, the status bar and a content stand-in that
    /// carries the item list's identifier.
    private func window(_ fixture: ChromeFixture) async throws -> (WindowModel, ExplorerWindowController, NSWindow) {
        fixture.installPaneHandlers()
        if !fixture.app.settings[AppSettings.Keys.viewShowStatusBar] { try await fixture.set(true, for: AppSettings.Keys.viewShowStatusBar) }
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        let (window, controller) = try await fixture.paneWindow(at: "Documents", tabs: ["Music"])
        let list = ListStandInViewController()
        controller.contentProvider = { _ in list }
        list.view.setAccessibilityElement(true)
        list.view.setAccessibilityRole(.list)
        list.view.setAccessibilityLabel("Items")
        list.view.setAccessibilityIdentifier(AccessibilityIdentifier.fileList)
        controller.panes.visibilityChanged()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.layoutChrome()
        return (window, controller, try #require(controller.window))
    }

    @Test func theTreeFollowsTheVisualReadingOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture)
        // Drawing order: the body is a subview before the glass chrome.
        let subviews = controller.rootView.subviews
        let bodyIndex = try #require(subviews.firstIndex { $0 === controller.bodySplitViewController.view })
        let chromeIndex = try #require(subviews.firstIndex { $0 === controller.chromeSurface })
        #expect(bodyIndex < chromeIndex)
        var firstIndex: [String: Int] = [:]
        for (index, element) in Self.elements(of: nsWindow).enumerated() {
            guard let view = ExplorerWindowController.view(of: element) else { continue }
            var current: NSView? = view
            while let candidate = current {
                let identifier = candidate.accessibilityIdentifier()
                if Self.readingOrder.contains(identifier), firstIndex[identifier] == nil { firstIndex[identifier] = index }
                current = candidate.superview
            }
        }
        let reached = Self.readingOrder.filter { firstIndex[$0] != nil }
        #expect(reached == Self.readingOrder, "every region is reached (missing \(Self.readingOrder.filter { firstIndex[$0] == nil }))")
        let order = reached.sorted { (firstIndex[$0] ?? 0) < (firstIndex[$1] ?? 0) }
        #expect(order == Self.readingOrder, "the tree follows the reading order of §5.2: \(order)")
        // The root view itself lists the regions in that order.
        let rootChildren = controller.rootView.accessibilityChildren() ?? []
        #expect(controller.inReadingOrder(rootChildren).count == rootChildren.count)
    }

    @Test func commandBarButtonsCarryTheirStableIdentifiersWhereverTheTreeExposesThem() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller, nsWindow) = try await window(fixture)
        let identifiers = Self.elements(of: nsWindow).compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityIdentifier() }
        let buttons = identifiers.filter { $0.hasPrefix("commandBar.") }
        #expect(!buttons.isEmpty, "the command bar's buttons are reachable with their identifiers: \(identifiers.prefix(40))")
        for identifier in buttons {
            let command = CommandID(rawValue: String(identifier.dropFirst("commandBar.".count)))
            #expect(CommandCatalog.descriptor(for: command) != nil, "\(identifier) names a catalogued command")
        }
        // The button and its cell carry the same identifier.
        let cut = try #require(controller.panes.commandBar.buttons[.editCut])
        #expect(cut.accessibilityIdentifier() == AccessibilityIdentifier.commandBarButton(CommandID.editCut.rawValue))
        #expect(cut.cell?.accessibilityIdentifier() == cut.accessibilityIdentifier())
        // Tabs keep theirs.
        for tab in controller.windowModel.tabs {
            #expect(identifiers.contains(AccessibilityIdentifier.tab(tab.id.uuidString)))
        }
    }
}
