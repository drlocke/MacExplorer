import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The navigation pane follows the system "Sidebar icon size" and the app's text scale (A11Y-G082).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneRowSizeTests {
    @Test func rowMetricsFollowTheSidebarIconSizeAndTheTextScale() {
        let small = NavigationRowMetrics.metrics(for: .small)
        let medium = NavigationRowMetrics.metrics(for: .medium)
        let large = NavigationRowMetrics.metrics(for: .large)
        #expect(small.iconSize < medium.iconSize && medium.iconSize < large.iconSize)
        #expect(small.fontSize < large.fontSize)
        let scaled = NavigationRowMetrics.metrics(for: .small, textScale: 1.5)
        #expect(scaled.fontSize == (small.fontSize * 1.5).rounded())
        #expect(NavigationRowMetrics.metrics(for: .medium, textScale: 0.85) == medium)
    }

    @Test func rowHeightsAndIconsFollowTheRowSizeStyle() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane()
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        let index = try pane.visibleRow(of: downloads)
        var heights: [NSTableView.RowSizeStyle: CGFloat] = [:]
        var icons: [NSTableView.RowSizeStyle: CGFloat] = [:]
        for style in [NSTableView.RowSizeStyle.small, .medium, .large] {
            pane.outlineView.rowSizeStyle = style
            pane.rowSizeStyleChanged()
            pane.outlineView.layoutSubtreeIfNeeded()
            heights[style] = pane.outlineView.rect(ofRow: index).height
            let cell = try pane.cell(of: downloads)
            cell.layoutSubtreeIfNeeded()
            icons[style] = cell.iconView.frame.width
            #expect(cell.iconView.frame.width == pane.rowMetrics.iconSize)
        }
        #expect((heights[.small] ?? 0) < (heights[.large] ?? 0))
        #expect((icons[.small] ?? 0) < (icons[.medium] ?? 0) && (icons[.medium] ?? 0) < (icons[.large] ?? 0))
    }

    @Test func largerTextScalesWinOverTheSidebarSize() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 1.5)
        fixture.dependencies.textScale = scale
        let (_, pane) = try await fixture.navigationPane()
        pane.outlineView.rowSizeStyle = .small
        let metrics = pane.rowMetrics
        #expect(metrics == NavigationRowMetrics.metrics(for: .small, textScale: scale.factor))
        #expect(metrics.fontSize > NavigationRowMetrics.metrics(for: .large).fontSize - 3)
        let downloads = try pane.visibleNode(kind: .pin, title: "Downloads")
        #expect(pane.outlineView(pane.outlineView, heightOfRowByItem: try #require(pane.rowObject(downloads.id))) >= ceil(metrics.fontSize * 1.8))
    }
}
