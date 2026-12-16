import AppKit
import Darwin
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Quick Look of downloaded (quarantined) web files (MAC-G010): the panel shows the blocked
    /// placeholder with the real name, Preview Anyway in the preview pane unblocks the panel too
    /// (one allow-list), and with the setting off nothing is blocked.
    @Suite(.timeLimit(.minutes(2))) struct QuickLookE2ETests {
        /// Marks a file as downloaded by a browser (the `com.apple.quarantine` attribute).
        func quarantine(_ url: URL) throws {
            let value = "0081;6700f000;Safari;"
            let result = value.withCString { pointer in setxattr(url.path, "com.apple.quarantine", pointer, strlen(pointer), 0, 0) }
            #expect(result == 0, "the quarantine attribute is set")
        }

        /// The listed item of a file in a tab.
        func item(_ name: String, in tab: TabModel) async throws -> FileItem {
            try await eventuallyOnMain(timeout: .seconds(5), "\(name) is listed") { tab.contents.snapshot.items.contains { $0.name == name } }
            return try #require(tab.contents.snapshot.items.first { $0.name == name })
        }

        @Test func quarantinedWebFilesShowThePlaceholderUntilPreviewAnyway() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let page = try fixture.file("Downloads/page.html", contents: "<html><body>hello</body></html>")
            let picture = try fixture.picture("Downloads/photo.png")
            let plain = try fixture.file("Downloads/local.html", contents: "<html><body>local</body></html>")
            try quarantine(page)
            try quarantine(picture)
            let window = try await fixture.openWindow(at: page.deletingLastPathComponent())
            let tab = try #require(window.activeTab)
            let resolver = fixture.app.quickLook
            #expect(fixture.environment.previewDependencies.permissions === resolver.permissions, "the pane and Quick Look share one allow-list")

            let blocked = await resolver.item(for: try await item("page.html", in: tab), in: tab.location)
            #expect(blocked.url != nil && blocked.url?.standardizedFileURL != page.standardizedFileURL, "the placeholder is shown")
            #expect(blocked.title == "page.html", "the title stays the real name")
            let photo = await resolver.item(for: try await item("photo.png", in: tab), in: tab.location)
            #expect(photo.url?.standardizedFileURL == picture.standardizedFileURL, "a quarantined picture previews normally")
            let local = await resolver.item(for: try await item("local.html", in: tab), in: tab.location)
            #expect(local.url?.standardizedFileURL == plain.standardizedFileURL, "a web file that was not downloaded previews normally")

            // Preview Anyway in the preview pane (its registry's allow-list).
            fixture.environment.previewDependencies.permissions.allowPreview(of: page)
            let allowed = await resolver.item(for: try await item("page.html", in: tab), in: tab.location)
            #expect(allowed.url?.standardizedFileURL == page.standardizedFileURL, "the panel shows the real content after Preview Anyway")
        }

        @Test func withTheSettingOffNothingIsBlocked() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let page = try fixture.file("Downloads/page.svg", contents: "<svg xmlns=\"http://www.w3.org/2000/svg\"/>")
            try quarantine(page)
            try await fixture.set(AppSettings.Keys.viewPreviewBlockDownloadedWebFiles, false)
            let window = try await fixture.openWindow(at: page.deletingLastPathComponent())
            let tab = try #require(window.activeTab)
            let shown = await fixture.app.quickLook.item(for: try await item("page.svg", in: tab), in: tab.location)
            #expect(shown.url?.standardizedFileURL == page.standardizedFileURL)
        }
    }
}
