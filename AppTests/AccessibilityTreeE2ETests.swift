import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// A11Y-G001 in a real browser window: the accessibility tree follows the visual reading
    /// order of §5.2 (tab strip → navigation bar → command bar → navigation pane → content →
    /// details/preview pane → status bar), no child of the window is an unnamed group, and the
    /// stable identifiers `tabStrip.tab.<tabID>` and `commandBar.<commandID>` come from the real
    /// views.
    @Suite(.timeLimit(.minutes(2))) struct AccessibilityTreeE2ETests {
        /// The regions in reading order, by the accessibility identifier of their view.
        static let readingOrder = ["tabStrip", "navigationBar", "commandBar", "navigationPane", AccessibilityIdentifier.fileList, "rightPane", "statusBar"]

        /// The views below `root` whose accessibility identifier names a region (the first one
        /// of each identifier, depth first).
        static func regionViews(in root: NSView) -> [String: NSView] {
            var found: [String: NSView] = [:]
            func visit(_ view: NSView) {
                if !view.isHiddenOrHasHiddenAncestor {
                    let identifier = view.accessibilityIdentifier()
                    if readingOrder.contains(identifier), found[identifier] == nil { found[identifier] = view }
                }
                for subview in view.subviews { visit(subview) }
            }
            visit(root)
            return found
        }

        /// The view an element belongs to (itself, or the view its parents lead to).
        static func view(of element: AuditedElement) -> NSView? {
            var current: AnyObject? = element.object
            for _ in 0..<12 {
                if let view = current as? NSView { return view }
                current = (current as? any NSAccessibilityProtocol)?.accessibilityParent() as AnyObject?
            }
            return nil
        }

        /// A window with two tabs, the details pane, the command bar and the status bar.
        func showWindow(_ fixture: AppTestFixture) async throws -> (window: WindowModel, nsWindow: NSWindow) {
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Reports")
            let report = try fixture.file("Documents/Reports/Report.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            let second = window.openTab(at: .appFolder(try fixture.folder("Music")), activate: false)
            try await fixture.waitUntilLoaded(second)
            let controller = try fixture.assembly(of: window).controller
            if !controller.panes.rightPane.mode.showsDetails { _ = await fixture.environment.menuTarget.perform(.viewDetailsPane)?.value }
            if !fixture.app.settings[AppSettings.Keys.viewShowStatusBar] { _ = await fixture.environment.menuTarget.perform(.viewStatusBar)?.value }
            try await fixture.select([report], in: tab)
            await settle(400)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            nsWindow.layoutIfNeeded()
            nsWindow.displayIfNeeded()
            return (window, nsWindow)
        }

        @Test func theTreeFollowsTheVisualReadingOrder() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, nsWindow) = try await showWindow(fixture)
            let root = try #require(nsWindow.contentView)
            let regions = Self.regionViews(in: root)
            #expect(Set(regions.keys) == Set(Self.readingOrder), "every region is shown; missing \(Set(Self.readingOrder).subtracting(regions.keys).sorted())")
            var firstIndex: [String: Int] = [:]
            for (index, element) in AccessibilityWalker.elements(of: nsWindow).enumerated() {
                guard let view = Self.view(of: element) else { continue }
                for (region, regionView) in regions where firstIndex[region] == nil && (view === regionView || view.isDescendant(of: regionView)) {
                    firstIndex[region] = index
                }
            }
            let reached = Self.readingOrder.filter { firstIndex[$0] != nil }
            #expect(reached == Self.readingOrder, "VoiceOver reaches every region (missing \(Self.readingOrder.filter { firstIndex[$0] == nil }))")
            let order = reached.sorted { (firstIndex[$0] ?? 0) < (firstIndex[$1] ?? 0) }
            #expect(order == reached, "the tree follows the reading order of §5.2: \(order)")
        }

        @Test func noChildOfTheWindowIsAnUnnamedGroup() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (_, nsWindow) = try await showWindow(fixture)
            var unnamed: [String] = []
            func check(_ children: [Any], depth: Int) {
                for child in children {
                    guard let element = child as? any NSAccessibilityProtocol else { continue }
                    if let view = child as? NSView, view.isHiddenOrHasHiddenAncestor { continue }
                    let name = (element.accessibilityLabel() ?? "").isEmpty ? (element.accessibilityTitle() ?? "") : (element.accessibilityLabel() ?? "")
                    if element.accessibilityRole() == .group, name.trimmingCharacters(in: .whitespaces).isEmpty {
                        unnamed.append("\(type(of: child)) “\(element.accessibilityIdentifier() ?? "")”")
                    }
                    // A region's own children: the areas VoiceOver lands in first.
                    if depth == 0, element.accessibilityRole() == .splitGroup { check(element.accessibilityChildren() ?? [], depth: 1) }
                }
            }
            check(nsWindow.accessibilityChildren() ?? [], depth: 0)
            #expect(unnamed.isEmpty, "no unnamed group below the window: \(unnamed)")
        }

        @Test func tabsAndCommandBarButtonsCarryTheirStableIdentifiers() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, nsWindow) = try await showWindow(fixture)
            let identifiers = AccessibilityWalker.elements(of: nsWindow).compactMap { ($0.object as? any NSAccessibilityProtocol)?.accessibilityIdentifier() }
            for tab in window.tabs {
                #expect(identifiers.contains(AccessibilityIdentifier.tab(tab.id.uuidString)), "the tab \(tab.titleInfo.baseTitle) is tabStrip.tab.<id>")
            }
            let buttons = identifiers.filter { $0.hasPrefix("commandBar.") }
            #expect(!buttons.isEmpty, "the command bar's buttons are reachable with their identifiers")
            for identifier in buttons {
                let command = CommandID(rawValue: String(identifier.dropFirst("commandBar.".count)))
                #expect(CommandCatalog.descriptor(for: command) != nil, "\(identifier) names a catalogued command")
            }
        }
    }
}
