import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// A11Y-G048: a keyboard-focused breadcrumb chevron or segment draws the 2-pt Increase Contrast
/// outline and follows the setting live. A11Y-G081: the navigation pane's row titles take the
/// app's text size (AppKit gives a cell's text field the sidebar font of the row size style
/// again when the row is added).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct FocusAndTextSizeTests {
    /// The number of opaque pixels in the outer 2 pt of a view's rendering (the outline's band).
    private static func edgeInk(of view: NSView) throws -> Int {
        let bounds = view.bounds
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: bounds))
        view.cacheDisplay(in: bounds, to: rep)
        let scaleX = CGFloat(rep.pixelsWide) / max(bounds.width, 1)
        let band = Int((2 * scaleX).rounded(.up))
        var count = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh where x < band || y < band || x >= rep.pixelsWide - band || y >= rep.pixelsHigh - band {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.5 { count += 1 }
            }
        }
        return count
    }

    @Test func aKeyboardFocusedChevronDrawsTheContrastOutlineAndFollowsTheSettingLive() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.accessibility.change { $0.fullKeyboardAccessEnabled = true }
        fixture.folders(["Documents/Reports"])
        let window = try await fixture.openWindow(at: "Documents/Reports")
        let bar = AddressBarView(windowModel: window, dependencies: fixture.dependencies)
        let host = fixture.host(bar, size: NSSize(width: 900, height: 28))
        host.appearance = NSAppearance(named: .aqua)
        bar.update()
        bar.layoutSubtreeIfNeeded()
        bar.breadcrumb.layoutSubtreeIfNeeded()
        let breadcrumb = bar.breadcrumb
        let chevron = try #require(breadcrumb.chevronViews.first { !$0.isHidden && $0.isInteractive && $0.bounds.width > 0 })
        let segment = try #require(breadcrumb.segmentViews.first { !$0.isHidden && $0.bounds.width > 0 })
        #expect(!chevron.increasesContrast && !segment.increasesContrast && !breadcrumb.rootChevron.increasesContrast)
        // Focused from the keyboard: the system ring shows; no outline without Increase Contrast.
        #expect(host.makeFirstResponder(chevron))
        chevron.noteKeyboardInteraction()
        #expect(chevron.showsFocusRing)
        let without = try Self.edgeInk(of: chevron)
        // Turning Increase Contrast on applies at once to every chevron and segment.
        fixture.accessibility.change { $0.increaseContrast = true }
        try await eventuallyOnMain("the chevrons follow Increase Contrast") {
            breadcrumb.chevronViews.allSatisfy(\.increasesContrast) && breadcrumb.rootChevron.increasesContrast
                && breadcrumb.overflowButton.increasesContrast && breadcrumb.segmentViews.allSatisfy(\.increasesContrast)
        }
        let with = try Self.edgeInk(of: chevron)
        #expect(with > without + 10, "the 2-pt outline is drawn: \(with) opaque edge pixels vs \(without)")
        // A rebuilt bar (another folder) keeps it, and turning it off removes it.
        fixture.folders(["Music"])
        await window.activeTab?.navigate(to: fixture.location("Music"))
        bar.update()
        #expect(breadcrumb.chevronViews.allSatisfy { $0.increasesContrast })
        fixture.accessibility.change { $0.increaseContrast = false }
        try await eventuallyOnMain("off again") { !breadcrumb.chevronViews.contains(where: \.increasesContrast) && !breadcrumb.rootChevron.increasesContrast }
    }

    @Test func navigationPaneRowTitlesTakeTheAppTextSize() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 2.25)
        fixture.dependencies.textScale = scale
        let (_, pane) = try await fixture.navigationPane(at: "Documents")
        pane.outlineView.layoutSubtreeIfNeeded()
        pane.view.displayIfNeeded()
        let downloads = try await pane.waitForVisibleNode(kind: .pin, title: "Downloads")
        let expected = pane.rowMetrics.fontSize
        let base = NavigationRowMetrics.metrics(for: pane.outlineView.effectiveRowSizeStyle).fontSize
        #expect(expected == (base * 2.25).rounded(), "the sidebar size at 225 %")
        let cell = try pane.cell(of: downloads)
        // The row was added to the table (AppKit sets the row size style then, and with it the
        // sidebar font of that style; `.default` is no valid style for a cell).
        let style = pane.outlineView.effectiveRowSizeStyle
        cell.rowSizeStyle = style == .small ? .large : .small
        cell.rowSizeStyle = style
        #expect(cell.titleField.font?.pointSize == expected, "\(cell.titleField.font?.pointSize ?? 0) pt")
        let attributed = cell.titleField.attributedStringValue
        let font = attributed.length > 0 ? attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        #expect(font?.pointSize == expected)
        // Every visible row, live: back to 100 %.
        scale.customFactor = 1
        try await eventuallyOnMain("the rows follow the text size") {
            pane.rowMetrics.fontSize == base && (try? pane.cell(of: downloads))?.titleField.font?.pointSize == base
        }
        // AppKit's redisplay of the row keeps the row's font.
        pane.outlineView.reloadData(forRowIndexes: IndexSet(integer: try pane.visibleRow(of: downloads)), columnIndexes: IndexSet(integer: 0))
        pane.outlineView.layoutSubtreeIfNeeded()
        pane.view.displayIfNeeded()
        #expect(try pane.cell(of: downloads).titleField.font?.pointSize == base)
    }
    // MARK: Chrome surfaces at the app's text size (A11Y-G081)

    /// The banner of the active tab (NAV-084, TAB-072) follows the text size live: the text, the
    /// buttons (their control size grows, so the bezel never clips the title), the symbols and the
    /// banner's height.
    @Test func theNavigationBannerFollowsTheAppTextSize() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 1)
        fixture.dependencies.textScale = scale
        let window = try await fixture.openWindow(at: "Documents")
        let controller = fixture.makeController(window)
        let banner = controller.bannerView
        banner.show(NavigationBannerView.Content(id: UUID(), text: "The previous session had 2 windows.",
                                                 actions: [.init(id: "reopen", title: "Reopen Windows", isDefault: true), .init(id: "ignore", title: "Ignore")]))
        let small = banner.preferredSize(forAreaWidth: 900)
        #expect(banner.textField.font?.pointSize == Typography(scale: 1).pointSize(.body))
        #expect(banner.actionButtons.allSatisfy { $0.controlSize == .small })
        scale.customFactor = 2.25
        try await eventuallyOnMain("the banner takes 225 %") { banner.textScale == 2.25 }
        #expect(banner.textField.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        let buttonSize = ScaledButtonMetrics.fontSize(base: Typography(scale: 1).pointSize(.secondary), textScale: 2.25)
        for button in banner.actionButtons {
            #expect(button.font?.pointSize == buttonSize)
            #expect(button.controlSize == ScaledButtonMetrics.appKitControlSize(fontSize: buttonSize))
            #expect(button.controlSize != .small, "a 225 % title needs a larger control")
        }
        let large = banner.preferredSize(forAreaWidth: 900)
        #expect(large.height > small.height, "the banner grows: \(small) → \(large)")
        #expect(large.height >= ScaledButtonMetrics.neededHeight(fontSize: banner.textField.font?.pointSize ?? 0))
        scale.customFactor = 1
        try await eventuallyOnMain("back to 100 %") { banner.textScale == 1 }
        #expect(banner.actionButtons.allSatisfy { $0.controlSize == .small })
        #expect(banner.preferredSize(forAreaWidth: 900) == small)
    }

    /// The suggestion lists of the address bar and the search field (NAV-060, SRCH-005) draw their
    /// rows at the app's text size: the fonts and the row heights grow with it.
    @Test func suggestionRowsFollowTheAppTextSize() throws {
        let environment = AccessibilityEnvironment(source: FakeAccessibilitySource())
        let list = SuggestionListPanel(environment: environment)
        var factor = 1.0
        list.textScale = { factor }
        let rows = [SuggestionRow(id: "h", style: .header, title: "Recent searches", highlight: nil, detail: "", badge: "", image: nil, isRemovable: false),
                    SuggestionRow(id: "a", style: .entry, title: "Quarterly report", highlight: NSRange(location: 0, length: 3), detail: "Documents",
                                  badge: "History", image: nil, isRemovable: true)]
        list.setRows(rows)
        #expect(list.tableView(list.table, heightOfRow: 1) == SuggestionListPanel.rowHeight)
        #expect(list.tableView(list.table, heightOfRow: 0) == SuggestionListPanel.headerHeight)
        factor = 2.25
        list.setRows(rows)
        #expect(list.appliedTextScale == 2.25)
        let rowHeight = list.tableView(list.table, heightOfRow: 1)
        #expect(rowHeight == SuggestionListPanel.rowHeight(forTextScale: 2.25))
        #expect(rowHeight > SuggestionListPanel.rowHeight)
        #expect(list.tableView(list.table, heightOfRow: 0) > SuggestionListPanel.headerHeight)
        let cell = try #require(list.tableView(list.table, viewFor: nil, row: 1) as? SuggestionCellView)
        let title = try #require(cell.textField?.attributedStringValue)
        let font = try #require(title.attribute(.font, at: title.length - 1, effectiveRange: nil) as? NSFont)
        #expect(font.pointSize == Typography(scale: 2.25).pointSize(.secondary), "the detail")
        let matched = try #require(title.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(matched.pointSize == Typography(scale: 2.25).pointSize(.body), "the title")
        #expect(rowHeight >= SuggestionCellView.lineHeight(of: matched) + 2, "the title fits its row")
    }

    /// The drop panel of a breadcrumb chevron (NAV-019) and the sync status popover (NAV-021) are
    /// built at the app's text size.
    @Test func theDropPanelAndTheSyncPopoverFollowTheAppTextSize() throws {
        let entries = [BreadcrumbDropPanel.Entry(location: .home, title: "Documents"), BreadcrumbDropPanel.Entry(location: .home, title: "Downloads")]
        let normal = BreadcrumbDropPanel(entries: entries, environment: nil) { _ in nil }
        let large = BreadcrumbDropPanel(entries: entries, environment: nil, textScale: 2.25) { _ in nil }
        defer {
            normal.orderOut(nil)
            large.orderOut(nil)
        }
        let row = try #require(large.rows.first)
        #expect(row.font.pointSize == Typography(scale: 2.25).pointSize(.body))
        #expect(row.frame.height == BreadcrumbDropPanel.rowHeight(forTextScale: 2.25))
        #expect(row.frame.height > BreadcrumbDropPanel.rowHeight)
        #expect(row.iconSize == 36)
        #expect(large.frame.height > normal.frame.height)
        #expect(normal.rows.first?.frame.height == BreadcrumbDropPanel.rowHeight, "unchanged at 100 %")

        let state = FolderSyncState(kind: .uploading, text: "Uploading 3 items", providerName: "iCloud Drive", offersICloudStorage: true)
        let popover = SyncStatusViewController(state: state, textScale: 2.25) {}
        popover.loadView()
        #expect(popover.textField.font?.pointSize == Typography(scale: 2.25).pointSize(.body))
        let button = try #require(popover.storageButton)
        let size = ScaledButtonMetrics.fontSize(base: NSFont.systemFontSize, textScale: 2.25)
        #expect(button.font?.pointSize == size)
        #expect(button.controlSize == ScaledButtonMetrics.appKitControlSize(fontSize: size, atLeast: .regular))
        #expect(SyncStatusViewController(state: state) {}.textScale == 1)

        // The calendar popover of date keywords (SRCH-064): heading, period choices and hint.
        let dates = SearchDatePopover()
        #expect(dates.titleField.font?.pointSize == Typography(scale: 1).pointSize(.headline))
        dates.applyTextScale(2.25)
        #expect(dates.titleField.font?.pointSize == Typography(scale: 2.25).pointSize(.headline))
        #expect(dates.hintField.font?.pointSize == Typography(scale: 2.25).pointSize(.secondary))
        #expect(!dates.choiceButtons.isEmpty)
        #expect(dates.choiceButtons.allSatisfy { $0.font?.pointSize == Typography(scale: 2.25).pointSize(.body) })
    }
}
