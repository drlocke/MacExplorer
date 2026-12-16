import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-201 (with DEV-042): a Local Network denial reported while the Network page was not
/// browsing (a mount or a probe) shows the banner as soon as the Network page opens; it goes
/// once access is granted.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct LocalNetworkBannerTests {
    private func banner(_ fixture: BrowserFixture) -> InfoBarView? {
        fixture.controller?.pageBars.views["network.localNetwork"] as? InfoBarView
    }

    @Test func aDenialReportedWhileNotBrowsingShowsTheBannerOnTheNetworkPage() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        // The mount/probe path reports the denial; nothing browses the network.
        fixture.fakes.networkBrowser.setAccess(.denied)
        try await eventuallyOnMain("the model follows the denial") { fixture.app.network.access == .denied }
        #expect(banner(fixture) == nil, "only the Network page shows it")

        _ = await fixture.tab.navigate(to: .network)
        try await fixture.waitUntilLoaded(fixture.tab)
        try await eventuallyOnMain("the banner appears") { self.banner(fixture) != nil }
        let shown = try #require(banner(fixture))
        #expect(shown.content.text == type(of: fixture.app.network.access).bannerText)
        #expect(shown.content.style == .warning)

        fixture.fakes.networkBrowser.setAccess(.granted)
        try await eventuallyOnMain("the banner goes once access is granted") { self.banner(fixture) == nil }
    }
}
