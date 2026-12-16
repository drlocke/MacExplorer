import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G020, A11Y-G121: the Quick Look panel of the item views announces "<name>, 2 of 3"
/// through the app's announcement service (global scope, because the panel is the key window
/// while it shows) and reports its failures in the window's status bar with the alert sound.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct QuickLookAnnouncementTests {
    /// Documents with three files, all selected, previewed in the fixture's panel.
    private func openPanel(_ fixture: BrowserFixture) async throws -> BrowserViewController {
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        fixture.focusList()
        let ids = ["a.txt", "b.txt", "c.txt"].map(fixture.rowID)
        fixture.tab.selection.setSelection(ids, focus: ids.first)
        let snapshot = try #require(await fixture.tab.app.quickLook.snapshot(for: fixture.tab))
        #expect(controller.toggleQuickLook(snapshot))
        controller.quickLook.begin(fixture.panel)
        controller.quickLookControlDidBegin()
        await fixture.settle()
        return controller
    }

    /// The posted announcements of a category, after the throttle has drained.
    private func posted(_ fixture: BrowserFixture, matching text: String) async throws -> AnnouncementCenter.Posted {
        var found: AnnouncementCenter.Posted?
        try await eventuallyOnMain("“\(text)” is announced") {
            fixture.fakes.scheduler.advance(by: AnnouncementCenter.minimumInterval)
            found = fixture.app.announcements.log.last { $0.text == text }
            return found != nil
        }
        return try #require(found)
    }

    @Test func movingToAnotherItemAnnouncesItsNameAndPosition() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture)
        #expect(controller.quickLook.dataSource.snapshot?.items.count == 3)

        // The panel moves to the second item (→ in the panel).
        fixture.panel.currentPreviewItemIndex = 1
        LocalizationOverride.$language.withValue("en") { fixture.panel.onCurrentIndexChange?(false) }
        let title = try #require(controller.quickLook.currentItem?.title)
        let text = try #require(controller.quickLook.lastAnnouncement)
        #expect(text == "\(title), 2 of 3")
        let entry = try await posted(fixture, matching: text)
        #expect(entry.category == .navigation)
        #expect(entry.priority == .medium)
        // German: "<name>, 2 von 3".
        fixture.panel.currentPreviewItemIndex = 0
        LocalizationOverride.$language.withValue("de") { fixture.panel.onCurrentIndexChange?(false) }
        let german = try #require(controller.quickLook.lastAnnouncement)
        let firstTitle = try #require(controller.quickLook.currentItem?.title)
        #expect(german == "\(firstTitle), 1 von 3")
        _ = try await posted(fixture, matching: german)

        // The panel is the key window while it shows: another window being key does not
        // silence it (global scope).
        fixture.app.keyWindowID = UUID()
        fixture.panel.currentPreviewItemIndex = 2
        fixture.panel.onCurrentIndexChange?(false)
        let third = try #require(controller.quickLook.lastAnnouncement)
        _ = try await posted(fixture, matching: third)
    }

    @Test func aFailureOfThePanelIsReportedInTheStatusBarWithTheAlertSound() async throws {
        let fixture = try await BrowserFixture.make()
        let controller = try await openPanel(fixture)
        let message = "The preview could not be shown."
        controller.quickLook.feedback.reportFailure(message)
        #expect(fixture.app.feedback.message(for: fixture.window?.id)?.text == message)
        #expect(fixture.app.feedback.message(for: fixture.window?.id)?.kind == .error)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        let entry = try await posted(fixture, matching: message)
        #expect(entry.priority == .high)
        #expect(entry.category == .feedback)
    }
}
