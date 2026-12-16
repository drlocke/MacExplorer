import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Minimum target sizes (A11Y-G066, A11Y-G136): every icon-only button (tab close, breadcrumb
    /// chevron, eject, Home card action, status-bar layout button, command-bar button) has a hit
    /// area and an accessibility frame of at least 20 × 20 pt in every reachable window state; a
    /// click beside the tab-close glyph but inside its 20-pt hit area closes the tab; Details rows
    /// are at least 20 pt high at 100 % text size.
    @Suite(.timeLimit(.minutes(5))) struct TargetSizeE2ETests {
        /// The icon-only controls of a window whose accessibility frame is smaller than 20 × 20 pt
        /// (reported in the format of the audits, so their known issues apply).
        static func smallIconOnlyControls(_ window: NSWindow) -> [String] {
            let visible = window.frame
            return AccessibilityWalker.elements(of: window).compactMap { element in
                guard element.isActionable, element.visibleText.isEmpty, !element.isLabelledToggle,
                      element.frame.intersects(visible), element.frame.width > 0, element.frame.height > 0 else { return nil }
                guard element.frame.width < 20 || element.frame.height < 20 else { return nil }
                return "hitRegion: \(element.summary) is \(Int(element.frame.width))×\(Int(element.frame.height)) pt"
            }
        }

        @Test(arguments: AuditState.parts)
        func everyIconOnlyControlIsAtLeast20Points(part: Int) async throws {
            let found = try await AccessibilityAuditE2ETests.issues(language: "en", states: AuditState.part(part)) { Self.smallIconOnlyControls($0) }
            AccessibilityAuditE2ETests.expectNoUnknownIssues(found, kind: "icon-only controls under 20 × 20 pt")
        }

        /// A11Y-G066 in the dialogs and windows of A11Y-G130.
        @Test func everyIconOnlyControlOfTheDialogsIsAtLeast20Points() async throws {
            let found = try await AccessibilityAuditE2ETests.dialogIssues(language: "en") { Self.smallIconOnlyControls($0) }
            AccessibilityAuditE2ETests.expectNoUnknownIssues(found, kind: "icon-only dialog controls under 20 × 20 pt")
        }

        /// The walk measures icon-only controls (the check is not vacuous).
        @Test func theWalkFindsIconOnlyControls() async throws {
            let audit = try await AuditFixture.make()
            defer { audit.tearDown() }
            let window = try await audit.enter(.manyTabs)
            let iconOnly = AccessibilityWalker.elements(of: window).filter { $0.isActionable && $0.visibleText.isEmpty && !$0.isLabelledToggle }
            #expect(iconOnly.count > 10, "\(iconOnly.count) icon-only controls")
        }

        @Test func aClickBesideTheCloseGlyphClosesTheTab() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let (window, _) = try await fixture.openKeyWindow(at: fixture.home)
            let second = window.openTab(at: .appFolder(fixture.home.appending(component: "Documents", directoryHint: .isDirectory)), activate: true)
            try await fixture.waitUntilLoaded(second)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            nsWindow.layoutIfNeeded()
            await settle(200)
            let frameView = try #require(nsWindow.contentView?.superview ?? nsWindow.contentView)
            let close = try #require(descendants(of: frameView, ofType: NSButton.self).first { button in
                (button.accessibilityIdentifier().hasSuffix(".close")) && button.accessibilityIdentifier().contains(second.id.uuidString) && !button.isHiddenOrHasHiddenAncestor
            }, "the active tab shows its close button")
            let frame = close.accessibilityFrame()
            #expect(frame.width >= 20 && frame.height >= 20, "the close button's accessibility frame is \(frame.size)")
            // 2 pt to the right of the glyph, inside the 20-pt hit area.
            let glyphHalfWidth = (close.image?.size.width ?? 9) / 2
            let inButton = NSPoint(x: close.bounds.midX + glyphHalfWidth + 2, y: close.bounds.midY)
            let parent = try #require(close.superview)
            #expect(close.hitTest(parent.convert(inButton, from: close)) === close, "the close button's hit area reaches 2 pt beyond the glyph")
            #expect(close.hitTest(parent.convert(NSPoint(x: close.bounds.midX + 11, y: close.bounds.midY), from: close)) == nil,
                    "and ends at 20 pt")
            // The button's action closes the tab (a synthesized click cannot reach an inactive
            // hosted test window; the hit test above is AppKit's routing of a real click).
            close.performClick(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the tab closes") { window.tabs.count == 1 }
        }

        @Test func detailsRowsAreAtLeast20PointsHigh() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Rows")
            for index in 0..<5 { try fixture.file("Documents/Rows/Row \(index).txt") }
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await ScrollPerformanceE2ETests.show(tab, as: .details)
            #expect(fixture.app.settings[AppSettings.Keys.accessibilityTextSize] == nil, "100 % text size")
            let browser = try #require(tab.browserView as? BrowserViewController)
            let outline = try #require(descendants(of: browser.view, ofType: NSOutlineView.self).first { $0.window != nil && $0.numberOfRows > 0 })
            let height = outline.rect(ofRow: 0).height
            #expect(height >= 20, "a Details row is \(height) pt high")
        }
    }
}
