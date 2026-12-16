import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-140: the drop tray. The sharing services are replaced by a recorder (nothing opens Mail).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DropTrayViewTests {
    /// Opens Documents with the tray setting and records shares.
    private func fixture(trayOn: Bool) async throws -> (BrowserFixture, BrowserViewController, Recorder) {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.filesDragDropTray.name: .bool(trayOn)])
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let recorder = Recorder()
        fixture.environment.shareFromDropTray = { [recorder] target, urls in
            recorder.shares.append((target, urls))
            return true
        }
        return (fixture, controller, recorder)
    }

    @MainActor
    final class Recorder {
        var shares: [(DropTrayView.Target, [URL])] = []
    }

    /// A drag at a point of the browser view (flipped, from its top).
    private func drag(_ fixture: BrowserFixture, _ controller: BrowserViewController, y: CGFloat) -> FakeDraggingInfo {
        let point = controller.view.convert(NSPoint(x: controller.view.bounds.midX, y: y), to: nil)
        return FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/photo.jpg")], location: point, window: fixture.hostWindow)
    }

    @Test func draggingNearTheCommandBarShowsTheTrayWithAirDropMailAndMessages() async throws {
        let (fixture, controller, _) = try await fixture(trayOn: true)
        let info = drag(fixture, controller, y: 20)
        defer { info.release() }
        _ = fixture.outline.draggingEntered(info)
        let tray = try #require(controller.dropTray)
        #expect(tray.superview === controller.view)
        #expect(tray.frame.minY < DropTrayView.zoneHeight)
        #expect(tray.accessibilityChildren()?.count == 3)
        LocalizationOverride.$language.withValue("en") {
            #expect(DropTrayView.Target.allCases.map(\.title) == ["AirDrop", "Mail", "Messages"])
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(DropTrayView.Target.allCases.map(\.title) == ["AirDrop", "Mail", "Nachrichten"])
        }
        #expect(tray.accessibilityElement(of: .mail)?.accessibilityRole() == .button)
        // Moving down past the zone hides it.
        info.location = controller.view.convert(NSPoint(x: controller.view.bounds.midX, y: 200), to: nil)
        _ = fixture.outline.draggingUpdated(info)
        _ = fixture.details?.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(controller.dropTray == nil)
    }

    @Test func droppingOnMailSharesTheFilesWithMail() async throws {
        let (fixture, controller, recorder) = try await fixture(trayOn: true)
        let info = drag(fixture, controller, y: 20)
        defer { info.release() }
        _ = fixture.details?.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        let tray = try #require(controller.dropTray)
        let mail = tray.frame(of: .mail)
        info.location = tray.convert(NSPoint(x: mail.midX, y: mail.midY), to: nil)
        // The drag leaves the list for the tray: the tray stays.
        fixture.outline.draggingExited(info)
        #expect(controller.dropTray === tray)
        #expect(tray.draggingEntered(info) == .copy)
        #expect(tray.highlightedTarget == .mail)
        #expect(tray.prepareForDragOperation(info))
        #expect(tray.performDragOperation(info))
        #expect(recorder.shares.count == 1)
        #expect(recorder.shares.first?.0 == .mail)
        #expect(recorder.shares.first?.1.map(\.lastPathComponent) == ["photo.jpg"])
        #expect(controller.dropTray == nil)
    }

    @Test func theTrayGoesWhenTheDragLeavesOrEndsWithoutADrop() async throws {
        let (fixture, controller, recorder) = try await fixture(trayOn: true)
        let info = drag(fixture, controller, y: 20)
        defer { info.release() }
        _ = fixture.details?.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        let tray = try #require(controller.dropTray)
        // Leaving the tray downwards hides it.
        info.location = controller.view.convert(NSPoint(x: 5, y: 300), to: nil)
        tray.draggingExited(info)
        #expect(controller.dropTray == nil)
        // Shown again, then the drag ends elsewhere.
        info.location = controller.view.convert(NSPoint(x: controller.view.bounds.midX, y: 20), to: nil)
        _ = fixture.details?.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(controller.dropTray != nil)
        fixture.outline.draggingEnded(info)
        #expect(controller.dropTray == nil)
        #expect(recorder.shares.isEmpty)
    }

    @Test func withTheSettingOffNoTrayAppears() async throws {
        let (fixture, controller, _) = try await fixture(trayOn: false)
        let info = drag(fixture, controller, y: 20)
        defer { info.release() }
        _ = fixture.details?.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(controller.dropTray == nil)
    }

    @Test func theIconLayoutsShowTheTrayToo() async throws {
        let (fixture, controller, _) = try await fixture(trayOn: true)
        try await fixture.switchLayout(.largeIcons)
        let info = drag(fixture, controller, y: 20)
        defer { info.release() }
        _ = fixture.collection.draggingUpdated(info)
        #expect(controller.dropTray != nil)
        fixture.collection.draggingEnded(info)
        #expect(controller.dropTray == nil)
    }
}
