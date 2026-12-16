import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Layouts in a real window with the app's real thumbnail service (VIEW-203): Refresh drops
    /// the folder's cached thumbnails and the view generates them again.
    @Suite(.timeLimit(.minutes(2))) struct ViewLayoutE2ETests {
        /// VIEW-203: the composition root hands ExplorerPreview's thumbnail service to the model,
        /// so ⌘R regenerates the thumbnails of the refreshed folder (not those of other folders).
        @Test func refreshRegeneratesTheFoldersThumbnails() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let service = fixture.environment.thumbnailService
            #expect(fixture.app.thumbnails === service, "the model invalidates the app's thumbnail service")
            let photo = try fixture.picture("Pictures/Trip/photo.png")
            let elsewhere = try fixture.picture("Pictures/Other/kept.png")
            let otherID = ItemID(url: elsewhere)
            let (window, tab) = try await fixture.openKeyWindow(at: photo.deletingLastPathComponent())
            try await eventuallyOnMain(timeout: .seconds(5), "the view is resolved") { tab.resolvedView.resolution != nil }
            tab.updateView { $0.layout = .extraLargeIcons }
            let photoID = ItemID(url: photo)
            try await eventuallyOnMain(timeout: .seconds(20), "the picture's thumbnail is generated") { service.cache.anyImage(for: photoID) != nil }

            // A thumbnail of another folder, generated through the same service.
            let modified = try elsewhere.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let request = ThumbnailRequest(itemID: otherID, url: elsewhere, modificationDate: modified, pointSize: 64)
            _ = await service.thumbnail(for: request)
            #expect(service.cache.anyImage(for: otherID) != nil)

            let completedBefore = await service.statistics.completed
            try await fixture.press("r", keyCode: KeyCode.r, modifiers: .command, in: window)
            #expect(fixture.app.dispatcher.recentCommands.contains(.viewRefresh), "⌘R performs Refresh")
            // The refresh drops the cached picture, so the view's next request generates it.
            var completedAfter = completedBefore
            let deadline = ContinuousClock.now.advanced(by: .seconds(20))
            while completedAfter <= completedBefore, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
                completedAfter = await service.statistics.completed
            }
            #expect(completedAfter > completedBefore, "the thumbnail was generated anew, not served from the cache")
            try await eventuallyOnMain(timeout: .seconds(20), "the picture's thumbnail is shown again") {
                service.cache.anyImage(for: photoID) != nil
            }
            #expect(service.cache.anyImage(for: otherID) != nil, "thumbnails of other folders stay cached")
        }
    }
}
