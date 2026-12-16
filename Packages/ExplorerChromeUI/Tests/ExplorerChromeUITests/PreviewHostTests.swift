import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The chrome as the host of ExplorerPreview's views and of name fields: the preview pane's and
/// the navigation pane's Quick Look feedback reach the app's AnnouncementCenter and UserFeedback
/// (A11Y-G020, A11Y-G121), the preview pane follows the app's text size live (A11Y-G081) and
/// shows another app's progress on the previewed file with working buttons (MAC-G051), Space on
/// a navigation-pane row without a folder beeps with a message (MAC-G008), and the tree's rename
/// balloon announces through the AnnouncementCenter (A11Y-G020).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct PreviewHostTests {
    /// A preview-pane host for a window at Downloads with two files, hosted off-screen.
    private func previewHost(_ fixture: ChromeFixture) async throws -> (WindowModel, TabModel, RightPaneViewController) {
        fixture.files(["movie.mp4.crdownload", "notes.txt"], in: "Downloads")
        fixture.dependencies.previewPaneFactory = { PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [RecordingPreviewProvider()])) }
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("listed") { tab.contents.snapshot.count == 2 }
        let host = RightPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(host.view, size: NSSize(width: 320, height: 500))
        host.setMode(.preview)
        fixture.app.keyWindowID = window.id
        return (window, tab, host)
    }

    // MARK: A11Y-G020, A11Y-G121 · Preview feedback

    @Test func previewFailuresAndAnnouncementsReachTheAppsFeedback() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, _, host) = try await previewHost(fixture)
        let preview = try #require(host.preview)
        // A failure inside a preview (the content's showFailure reports through the pane's
        // feedback): the window's status-bar message, a high-priority announcement, the beep.
        preview.feedback.reportFailure("The password is incorrect.")
        let message = try #require(fixture.app.feedback.message(for: window.id))
        #expect(message.text == "The password is incorrect.")
        #expect(message.kind == .error)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        #expect(fixture.app.announcements.log.contains { $0.text == "The password is incorrect." && $0.priority == .high })
        #expect(fixture.fakes.announcements.texts.contains("The password is incorrect."), "posted by the sink")
        // An announcement keeps its priority and goes through the center's log.
        preview.feedback.announce("Page 2 of 5", .high)
        #expect(fixture.app.announcements.log.contains { $0.text == "Page 2 of 5" && $0.category == .navigation && $0.priority == .high })
        // Another window's preview stays silent while this one is key (window scope).
        let other = try await fixture.openWindow(at: "Documents")
        let otherHost = RightPaneViewController(windowModel: other, dependencies: fixture.dependencies)
        fixture.host(otherHost.view, size: NSSize(width: 320, height: 500))
        otherHost.setMode(.preview)
        try #require(otherHost.preview).feedback.announce("Other window", .high)
        #expect(!fixture.app.announcements.log.contains { $0.text == "Other window" })
    }

    @Test func theNavigationPanesQuickLookFeedbackReachesTheAppsFeedback() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        fixture.app.keyWindowID = window.id
        pane.quickLook.feedback.announce("Downloads, 1 of 1", .medium)
        fixture.scheduler.advance(by: 1)
        try await eventuallyOnMain("announced") { fixture.app.announcements.log.contains { $0.text == "Downloads, 1 of 1" } }
        pane.quickLook.feedback.reportFailure("The preview could not be shown.")
        #expect(fixture.app.feedback.message(for: window.id)?.text == "The preview could not be shown.")
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
    }

    // MARK: A11Y-G020 · The tree's rename balloon

    @Test func theTreesRenameBalloonAnnouncesThroughTheAnnouncementCenter() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Reports"])
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        fixture.app.keyWindowID = window.id
        let pin = try await pane.waitForVisibleNode(kind: .pin, title: "Downloads")
        pane.beginRename(pin)
        let field = try #require(pane.activeRenameField)
        field.balloon.show("A file name can't contain any of the following characters: :", below: field)
        #expect(fixture.app.announcements.log.contains { $0.text.hasPrefix("A file name can't contain") && $0.category == .feedback && $0.priority == .high })
        #expect(fixture.fakes.announcements.texts.contains { $0.hasPrefix("A file name can't contain") })
        field.balloon.close()
    }

    // MARK: MAC-G008 · Space on a row without a folder

    @Test func spaceOnARowWithoutAFolderBeepsAndSaysWhy() async throws {
        let fixture = try await ChromeFixture.make()
        let panel = FakeQuickLookPanel()
        fixture.dependencies.quickLookPanelProvider = { panel }
        fixture.dependencies.visibleQuickLookPanel = { panel.isVisible ? panel : nil }
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        fixture.app.keyWindowID = window.id
        let thisMac = try await pane.waitForVisibleNode(kind: .thisMac)
        pane.select(nodeID: thisMac.id)
        #expect(pane.press(ChromeKeyCode.space, characters: " "), "the key is handled")
        #expect(!panel.isVisible)
        #expect(fixture.fakes.sounds.sounds.filter { $0 == "beep" }.count == 1, "the alert sound")
        let message = try #require(fixture.app.feedback.message(for: window.id))
        #expect(message.text == QuickLookItemResolver.nothingToPreviewText)
        #expect(LocalizationOverride.withLanguage("en") { QuickLookItemResolver.nothingToPreviewText } == "Nothing to preview")
        #expect(LocalizationOverride.withLanguage("de") { QuickLookItemResolver.nothingToPreviewText } == "Keine Vorschau verfügbar")
        // A folder row opens the panel without a beep.
        let pin = try await pane.waitForVisibleNode(kind: .pin, title: "Downloads")
        pane.select(nodeID: pin.id)
        #expect(pane.press(ChromeKeyCode.space, characters: " "))
        #expect(panel.isVisible)
        #expect(fixture.fakes.sounds.sounds.filter { $0 == "beep" }.count == 1)
    }

    // MARK: A11Y-G081 · Text size

    @Test func thePreviewPaneFollowsTheAppTextSizeLive() async throws {
        let fixture = try await ChromeFixture.make()
        let scale = TextScale(customFactor: 1)
        fixture.dependencies.textScale = scale
        let (_, _, host) = try await previewHost(fixture)
        let preview = try #require(host.preview)
        #expect(preview.textScale == 1)
        func messageSizes() -> [CGFloat] {
            func fields(in view: NSView) -> [NSTextField] {
                view.subviews.flatMap { subview -> [NSTextField] in
                    let own = (subview as? NSTextField).map { $0.isHidden || $0.stringValue.isEmpty ? [] : [$0] } ?? []
                    return own + fields(in: subview)
                }
            }
            return fields(in: preview.view).compactMap { $0.font?.pointSize }
        }
        let before = messageSizes()
        try #require(before.contains(13), "the state message at 100 %: \(before)")
        // 225 %: the state message re-fonts at once, without a new selection.
        scale.customFactor = 2.25
        try await eventuallyOnMain("the pane follows the text size") { preview.textScale == 2.25 }
        try await eventuallyOnMain("the message is 29.25 pt") { messageSizes().contains { abs($0 - 29.25) < 0.01 } }
        scale.customFactor = 1
        try await eventuallyOnMain("back to 100 %") { preview.textScale == 1 && messageSizes().contains(13) }
    }

    // MARK: NAV-G026 · List-only folders

    @Test func previewItemsCarryTheLimitedAccessOfTheirFolder() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Restricted/names.txt")
        fixture.fileSystem.setAccessClass(.listOnly, for: fixture.home + "/Restricted")
        let window = try await fixture.openWindow(at: "Restricted")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("list-only") { StatusBarView.isLimitedAccess(tab) }
        try await eventuallyOnMain("listed") { tab.contents.snapshot.count == 1 }
        let host = RightPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        let item = try #require(tab.contents.snapshot.items.first)
        #expect(host.previewItem(for: item).isLimitedAccess)
        // An ordinary folder's items are not limited.
        fixture.files(["a.txt"])
        let plain = try await fixture.openWindow(at: "Documents")
        let plainTab = try #require(plain.activeTab)
        try await eventuallyOnMain("listed") { plainTab.contents.snapshot.count == 1 }
        let plainHost = RightPaneViewController(windowModel: plain, dependencies: fixture.dependencies)
        #expect(!plainHost.previewItem(for: try #require(plainTab.contents.snapshot.items.first)).isLimitedAccess)
    }
}

/// MAC-G051 in the preview pane: another app's progress on the previewed file.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct PreviewForeignProgressHostTests {
    private static let download = "movie.mp4.crdownload"

    @Test func thePreviewShowsAnotherAppsProgressAndItsButtonsReachThePublisher() async throws {
        let monitor = FakeForeignProgress()
        let fixture = try await ChromeFixture.make { fakes, _ in fakes.foreignProgress = monitor }
        fixture.files([Self.download, "notes.txt"], in: "Downloads")
        fixture.dependencies.previewPaneFactory = { PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [RecordingPreviewProvider()])) }
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("listed") { tab.contents.snapshot.count == 2 }
        let host = RightPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        fixture.host(host.view, size: NSSize(width: 320, height: 500))
        host.setMode(.preview)
        let preview = try #require(host.preview)
        let file = URL(filePath: fixture.home + "/Downloads/" + Self.download)
        let id = UUID()
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: file, fraction: 0.45, description: "12 MB of 80 MB", isPausable: true))
        try await eventuallyOnMain("the center has the progress") {
            fixture.app.foreignProgress.snapshots.values.contains { $0.id == id }
        }
        // Selecting the file shows the bar above its preview.
        try fixture.select([Self.download], in: tab)
        host.showSelectionNow()
        try await eventuallyOnMain("the bar shows 45 %") { preview.foreignProgress?.fraction == 0.45 }
        #expect(preview.foreignProgress?.activity == .downloading)
        #expect(preview.foreignProgress?.additionalDescription == "12 MB of 80 MB")
        #expect(preview.foreignProgress?.isCancellable == true)
        #expect(preview.foreignProgress?.isPausable == true)
        #expect(LocalizationOverride.withLanguage("en") { preview.foreignProgress?.text } == "Being downloaded by another app (45%)")
        #expect(LocalizationOverride.withLanguage("de") { preview.foreignProgress?.text } == "Wird von einer anderen App geladen (45\u{00A0}%)")
        // Updates follow.
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: file, fraction: 0.8, isPausable: true))
        try await eventuallyOnMain("the bar follows the update") {
            fixture.scheduler.advance(by: ForeignProgressCenter.updateInterval)
            return preview.foreignProgress?.fraction == 0.8
        }
        // The buttons go to the publisher.
        preview.onForeignProgressAction?(.pause)
        preview.onForeignProgressAction?(.resume)
        preview.onForeignProgressAction?(.cancel)
        #expect(monitor.actions == ["pause \(id)", "resume \(id)", "cancel \(id)"])
        // Another item: no bar.
        try fixture.select(["notes.txt"], in: tab)
        host.showSelectionNow()
        #expect(preview.foreignProgress == nil)
        // Back on the file, then the other app finishes: the bar goes.
        try fixture.select([Self.download], in: tab)
        host.showSelectionNow()
        try await eventuallyOnMain("the bar is back") { preview.foreignProgress != nil }
        monitor.publish(ForeignProgressSnapshots.snapshot(id: id, file: file, fraction: 1, isFinished: true))
        try await eventuallyOnMain("the bar goes when the download ends") { preview.foreignProgress == nil }
    }
}
