import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// The window's preview controller of the tests: forwards Space to the tab's browser view (the
/// App's window controller does the same).
@MainActor
final class BrowserPreviewForwarder: PreviewControlling {
    weak var controller: BrowserViewController?

    init(_ controller: BrowserViewController?) {
        self.controller = controller
    }

    func toggleQuickLook(_ snapshot: QuickLookSnapshot) { _ = controller?.toggleQuickLook(snapshot) }
    func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool) { _ = controller?.openQuickLook(snapshot, fullScreen: fullScreen) }
    func closeQuickLook() { controller?.closeQuickLook() }
    var isQuickLookVisible: Bool { controller?.isQuickLookVisible ?? false }
    func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot) { controller?.quickLookSelectionDidChange(snapshot) }
    func refreshPreviewPane() {}
}

/// MAC-G008: Space previews items on every surface (Home's Quick access, Favorites and Recent,
/// the Gallery, This Mac volumes, mounted shares), beeps with a message on virtual items, and
/// the files made for the panel are removed when it closes. MAC-G004: the zoom source of a
/// background tab and the transition image.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct QuickLookSurfacesTests {
    /// Space performs `file.quickLook` like the Commands handler: `QuickLookItemResolver.toggle(in:)`
    /// through the window's preview controller (the window holds it weakly: keep it alive).
    private func installQuickLook(_ fixture: BrowserFixture) -> BrowserPreviewForwarder {
        let forwarder = BrowserPreviewForwarder(fixture.controller)
        fixture.window?.preview = forwarder
        let app = fixture.app
        app.commands.register(BlockCommandHandler([.fileQuickLook]) { _, context in
            guard let tab = context.tab else { return .unavailable }
            return await app.quickLook.toggle(in: tab) ? .performed : .unavailable
        })
        return forwarder
    }

    private func space(_ fixture: BrowserFixture, in view: NSView) {
        view.keyDown(with: fixture.key(0x31, " "))
    }

    private func shownURL(_ fixture: BrowserFixture) -> String? {
        fixture.controller?.quickLook.currentItem?.url?.browserPath
    }

    /// Selects an item, presses Space and waits for the panel to show its URL; Space again closes it.
    private func expectSpacePreviews(_ fixture: BrowserFixture, _ id: ItemID, path: String, in view: NSView, _ label: String) async throws {
        fixture.tab.selection.select(id)
        fixture.hostWindow?.makeFirstResponder(view)
        space(fixture, in: view)
        try await eventuallyOnMain("Space previews \(label)") { fixture.panel.isVisible && self.shownURL(fixture) == path }
        space(fixture, in: view)
        try await eventuallyOnMain("Space closes the panel (\(label))") { !fixture.panel.isVisible }
    }

    // MARK: Home

    @Test func spaceOnHomePreviewsQuickAccessFavoritesAndRecent() async throws {
        let fixture = try await BrowserFixture.make { _, root in
            for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
            }
        }
        let path = fixture.home + "/Documents/report.pdf"
        FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
        fixture.fileSystem.addFile(path)
        let report = URL(filePath: path)
        fixture.fakes.recentFiles.set([.init(url: report, lastUsed: fixture.fakes.scheduler.date)])
        _ = await fixture.app.stores.favorites.add(report)
        try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
        let home = try #require(fixture.homePage)
        try await eventuallyOnMain("Home lists the favourite and the recent file") {
            fixture.fakes.scheduler.advance(by: 0.2)
            let sections = fixture.homePage?.sections ?? []
            return sections.first { $0.id == .favorites }?.entries.count == 1 && sections.first { $0.id == .recent }?.entries.count == 1
        }
        await fixture.settle()
        let preview = installQuickLook(fixture)
        defer { withExtendedLifetime(preview) {} }
        let documents = try #require(home.sections.first { $0.id == .quickAccess }?.entries.first { $0.item.name == "Documents" })
        try await expectSpacePreviews(fixture, documents.id, path: fixture.home + "/Documents", in: home.documentView, "a Quick access folder")
        let favorite = try #require(home.sections.first { $0.id == .favorites }?.entries.first)
        try await expectSpacePreviews(fixture, favorite.id, path: path, in: home.documentView, "a favourite")
        let recent = try #require(home.sections.first { $0.id == .recent }?.entries.first)
        try await expectSpacePreviews(fixture, recent.id, path: path, in: home.documentView, "a recent file")
    }

    // MARK: Gallery

    @Test func spaceInTheGalleryPreviewsTheSelectedPhotoInTimelineOrder() async throws {
        let fixture = try await BrowserFixture.make()
        let older = fixture.picture("older.jpg", taken: BrowserFixture.date(2026, 7, 1))
        let newer = fixture.picture("newer.jpg", taken: BrowserFixture.date(2026, 9, 1))
        fixture.serve(.gallery, items: [older, newer])
        try await fixture.open(location: .gallery)
        try await eventuallyOnMain("the gallery shows the items") { fixture.gallery?.items.count == 2 }
        await fixture.settle()
        let gallery = try #require(fixture.gallery)
        let preview = installQuickLook(fixture)
        defer { withExtendedLifetime(preview) {} }
        try await expectSpacePreviews(fixture, older.id, path: older.url.browserPath, in: gallery.documentView, "a photo")
        // The panel's items are the timeline, newest first (PANE-067).
        fixture.tab.selection.select(newer.id)
        space(fixture, in: gallery.documentView)
        try await eventuallyOnMain("the panel opens") { fixture.panel.isVisible }
        #expect(fixture.controller?.quickLook.dataSource.snapshot?.items.compactMap { $0.url?.lastPathComponent } == ["newer.jpg", "older.jpg"])
        fixture.controller?.closeQuickLook()
    }

    // MARK: This Mac, shares and hosts

    @Test func spaceOnAVolumePreviewsItsRootAndAMountedShareItsFolder() async throws {
        let fixture = try await BrowserFixture.make()
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: fixture.root + "/Volumes/USB", uuid: "USB")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [usb])))
        try await eventuallyOnMain("the drive is listed") { fixture.app.volumes.volumes.count == 1 }
        fixture.fileSystem.addFolder(fixture.root + "/Volumes/USB")
        try await fixture.open(location: .thisMac)
        try await eventuallyOnMain("This Mac shows the drive") {
            fixture.fakes.scheduler.advance(by: 0.1)
            return fixture.grid?.snapshot.items.contains { $0.name == "USB" } == true
        }
        await fixture.settleGrid()
        let preview = installQuickLook(fixture)
        defer { withExtendedLifetime(preview) {} }
        let tile = try #require(fixture.grid?.snapshot.items.first { $0.name == "USB" })
        try await expectSpacePreviews(fixture, tile.id, path: fixture.root + "/Volumes/USB", in: fixture.collection, "a volume")

        // A mounted share of a host's page is its folder.
        let share = FileItem(url: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects", kind: .volume)
        let host = NetworkHost(name: "Office NAS", hostName: "nas.local")
        fixture.serve(.networkHost(host), items: [share])
        _ = await fixture.tab.navigate(to: .networkHost(host))
        try await fixture.waitUntilLoaded(fixture.tab)
        await fixture.settle()
        let view = try #require(fixture.controller?.activeSurface?.itemView)
        try await expectSpacePreviews(fixture, share.id, path: "/Volumes/Projects", in: view, "a mounted share")
    }

    @Test func spaceOnAnUnmountedHostBeepsWithAMessage() async throws {
        let fixture = try await BrowserFixture.make()
        let host = NetworkHost(name: "Office NAS", hostName: "nas.local")
        let item = VirtualItems.item(id: VirtualItems.id("host", "nas"), target: .location(.networkHost(host)), name: "Office NAS")
        fixture.serve(.network, items: [item])
        try await fixture.open(location: .network)
        try await eventuallyOnMain("the host is listed") { fixture.tab.contents.snapshot.items.contains { $0.id == item.id } }
        await fixture.settle()
        let preview = installQuickLook(fixture)
        defer { withExtendedLifetime(preview) {} }
        let view = try #require(fixture.controller?.activeSurface?.itemView)
        fixture.tab.selection.select(item.id)
        fixture.hostWindow?.makeFirstResponder(view)
        space(fixture, in: view)
        try await eventuallyOnMain("Space beeps") { fixture.fakes.sounds.sounds.contains("beep") }
        #expect(!fixture.panel.isVisible)
        #expect(fixture.app.feedback.message(for: fixture.window?.id)?.text == QuickLookItemResolver.nothingToPreviewText)
        LocalizationOverride.$language.withValue("en") { #expect(QuickLookItemResolver.nothingToPreviewText == "Nothing to preview") }
        LocalizationOverride.$language.withValue("de") { #expect(QuickLookItemResolver.nothingToPreviewText == "Keine Vorschau verfügbar") }
    }

    // MARK: Closing the panel

    @Test func closingThePanelRemovesTheFilesMadeForItButAHandoverKeepsThem() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        fixture.focusList()
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        let snapshot = try #require(await fixture.app.quickLook.snapshot(for: fixture.tab))
        #expect(controller.toggleQuickLook(snapshot))
        controller.quickLook.begin(fixture.panel)
        await fixture.settle()
        let cleanups = { fixture.fakes.quickLook.recordedCalls.filter { $0 == "cleanup:session" }.count }

        // Another surface takes the open panel over: nothing is removed.
        controller.quickLook.end()
        await fixture.settle()
        try await Task.sleep(for: .milliseconds(50))
        #expect(fixture.panel.isVisible)
        #expect(cleanups() == 0)

        // The panel closes: the session's files go.
        controller.quickLook.begin(fixture.panel)
        fixture.panel.orderOut(nil)
        controller.quickLook.end()
        try await eventuallyOnMain("the session folder is removed") { cleanups() == 1 }
    }

    // MARK: MAC-G004

    @Test func anItemOfABackgroundTabZoomsFromNowhere() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let first = try await fixture.open("Documents")
        let id = fixture.rowID("a.txt")
        #expect(first.sourceFrame(for: id).width > 0, "the active tab zooms from the icon")
        let window = try #require(fixture.window)
        let second = window.openTab(at: fixture.location("Downloads"), policy: .end, activate: true)
        try await fixture.waitUntilLoaded(second)
        #expect(!first.tab.isActiveInWindow)
        #expect(first.sourceFrame(for: id) == .zero, "an item of another tab fades in")
        #expect(first.quickLookPanel(first.quickLook, sourceFrameOnScreenFor: QuickLookItem(itemID: id, url: nil, title: "a.txt")) == .zero)
        window.select(first.tab)
        #expect(first.sourceFrame(for: id).width > 0)
    }
}

/// Icons whose opaque shape covers the middle half of the image.
nonisolated final class ShapedIconProvider: ItemImageProviding {
    private static let image: CGImage = {
        let side = 64
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.setFillColor(CGColor(gray: 0.2, alpha: 1)) // lint:allow test image
        context?.fill(CGRect(x: 16, y: 16, width: 32, height: 32))
        return context?.makeImage() ?? { preconditionFailure("image") }()
    }()

    func placeholderIcon(for request: IconRequest) -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func icon(for request: IconRequest) async -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome { .unavailable(.noThumbnail) }
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}
