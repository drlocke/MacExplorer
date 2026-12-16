import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-063: with "Always show availability status" off, the available states (downloaded,
/// always available) show their badge only while the pointer is over the item; states that need
/// attention always show. With the setting on (default) every badge shows.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct CloudBadgeVisibilityTests {
    /// Documents with a downloaded file and a cloud-only file.
    private func fixture(alwaysShows: Bool) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus.name: .bool(alwaysShows)])
        var local = FileItem(url: URL(filePath: fixture.home + "/Documents/local.txt"), kind: .file)
        local.cloudStatus = .downloaded
        var remote = FileItem(url: URL(filePath: fixture.home + "/Documents/remote.txt"), kind: .file)
        remote.cloudStatus = .cloudOnly
        fixture.fileSystem.add(local)
        fixture.fileSystem.add(remote)
        return fixture
    }

    private func nameCell(_ fixture: BrowserFixture, _ name: String) throws -> NameCellView {
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.rowID(name)))
        return try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: true) as? NameCellView)
    }

    @Test func detailsShowsAvailableBadgesOnlyOnHoverWhenTheSettingIsOff() async throws {
        let fixture = try await fixture(alwaysShows: false)
        try await fixture.open("Documents")
        // The Status column shows the state as text; without it the icon carries the badge.
        fixture.tab.updateView { settings in settings.columns.removeAll { $0.key == .cloudStatus } }
        await fixture.settle()
        #expect(try nameCell(fixture, "local.txt").iconView.content?.showsCloudBadge == false)
        #expect(try nameCell(fixture, "remote.txt").iconView.content?.showsCloudBadge == true)
        let details = try #require(fixture.details)
        details.setHoveredRow(details.tree.firstRow(of: fixture.rowID("local.txt")))
        #expect(try nameCell(fixture, "local.txt").iconView.content?.showsCloudBadge == true)
        details.setHoveredRow(nil)
        #expect(try nameCell(fixture, "local.txt").iconView.content?.showsCloudBadge == false)
    }

    @Test func iconLayoutsFollowTheSameRule() async throws {
        let fixture = try await fixture(alwaysShows: false)
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        #expect(fixture.gridView("local.txt")?.iconView.content?.showsCloudBadge == false)
        #expect(fixture.gridView("remote.txt")?.iconView.content?.showsCloudBadge == true)
        grid.setHoveredItem(fixture.rowID("local.txt"))
        #expect(fixture.gridView("local.txt")?.iconView.content?.showsCloudBadge == true)
        grid.setHoveredItem(nil)
        #expect(fixture.gridView("local.txt")?.iconView.content?.showsCloudBadge == false)
    }

    @Test func withTheDefaultEveryBadgeShows() async throws {
        let fixture = try await fixture(alwaysShows: true)
        try await fixture.openGrid("Documents", layout: .largeIcons)
        #expect(fixture.gridView("local.txt")?.iconView.content?.showsCloudBadge == true)
        #expect(fixture.gridView("remote.txt")?.iconView.content?.showsCloudBadge == true)
        #expect(fixture.context.showsCloudBadge(for: FileItem(url: URL(filePath: fixture.home + "/x.txt"), kind: .file), isHovered: false))
    }
}
