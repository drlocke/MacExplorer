import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The Gallery in a real window (PANE-058, PANE-059): Manage Collection… of the Gallery opens
    /// ExplorerDialogsUI's Manage Collection sheet on the window, not a Settings pane, and its
    /// [OK] stores the folders the Gallery shows.
    @Suite(.timeLimit(.minutes(2))) struct GalleryE2ETests {
        @Test func manageCollectionOpensTheSheetOnTheWindow() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            try fixture.prepareKeyboard()
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home)
            _ = await tab.navigate(to: .gallery)
            try await eventuallyOnMain(timeout: .seconds(5), "the Gallery is shown") { tab.location == .gallery }
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .viewManageCollection, in: context).isEnabled)

            let before = harness.host.presentations.count
            _ = await fixture.environment.menuTarget.perform(.viewManageCollection)?.value
            let presented = try await harness.waitForPresentation(after: before, "the Manage Collection sheet")
            let coordinator = try harness.coordinator
            let sheet = try #require(coordinator.gallery.currentSheet)
            #expect(sheet.window === presented)
            let placement = try #require(harness.host.presentations.last).placement
            let browserWindow = try fixture.assembly(of: window).window
            #expect(placement.parent === browserWindow, "a sheet on the Gallery's window")
            #expect(coordinator.settingsWindow == nil, "Manage Collection… no longer opens Settings ▸ Navigation")
            sheet.cancelButton.performClick(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "[Cancel] closes the sheet") { harness.host.visible.allSatisfy { $0.window !== presented } }
        }

        /// The command bar's Collection ▾ ends with Manage Collection…, which runs the same command.
        @Test func theCollectionMenuEndsWithManageCollection() {
            let elements = CommandBarLayout.menu(for: .viewGalleryCollection) ?? []
            #expect(elements.last == .command(.viewManageCollection))
        }
    }
}
