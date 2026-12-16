import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// VIEW-141, VIEW-151 … VIEW-157, VIEW-100, VIEWS-G243, VIEW-204, NAV-081, VIEWS-G272, VIEW-200:
/// contents, appearance, thumbnails and history in the collection layouts.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct GridContentsTests {
    @Test func cutItemsAreGhostedInTheGrid() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let item = try #require(fixture.tab.contents.item(withID: fixture.rowID("a.txt")))
        #expect(fixture.app.clipboard.cut([item], windowID: fixture.window?.id))
        await fixture.settleGrid()
        let view = try #require(fixture.gridView("a.txt"))
        #expect(view.iconView.content?.isCut == true)
        #expect(view.iconView.imageAlpha == ItemStyle.ghostedIconAlpha)
        #expect(view.nameLabel.textColor == Theme.ghostedName)
        #expect(fixture.gridView("b.txt")?.iconView.imageAlpha == 1)
        _ = fixture.app.clipboard.cancelCut(windowID: fixture.window?.id)
        await fixture.settleGrid()
        #expect(fixture.gridView("a.txt")?.iconView.content?.isCut == false)
    }

    @Test func hiddenItemsAreDimmedWhileTheyAreShown() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents")
        fixture.fileSystem.addFile(fixture.home + "/Documents/.secret", flags: [.hidden])
        fixture.fileSystem.addFile(fixture.home + "/Documents/visible.txt")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let hidden = try #require(fixture.gridView(".secret"))
        #expect(hidden.configuration?.state.isGhosted == true)
        #expect(hidden.iconView.imageAlpha == ItemStyle.ghostedIconAlpha)
        #expect(hidden.nameLabel.textColor == Theme.ghostedName)
        #expect(fixture.gridView("visible.txt")?.iconView.imageAlpha == 1)
    }

    @Test func iconLoadsAreCancelledWhenTheirItemsScrollAwayOrTheLayoutChanges() async throws {
        let fixture = try await BrowserFixture.make()
        let provider = HangingImageProvider()
        fixture.environment.imageProvider = provider
        let names = (0..<400).map { String(format: "file-%03d.txt", $0) }
        fixture.files(names, in: "Documents")
        // The folder opens in Details (16 pt icons) and switches to Large icons (96 pt).
        try await fixture.openGrid("Documents", layout: .largeIcons, size: NSSize(width: 700, height: 300))
        try await eventuallyOnMain("the visible icons load") { provider.activeLoads("file-000.txt", size: 96) == 1 }
        try await eventuallyOnMain("the Details loads stopped with the layout") { provider.activeLoads("file-000.txt", size: 16) == 0 }
        #expect(provider.activeLoads("file-399.txt", size: 96) == 0)
        fixture.focusGrid()
        fixture.tab.selection.select(fixture.rowID("file-000.txt"))
        fixture.pressGrid(GridKey.end)
        await fixture.settleGrid()
        try await eventuallyOnMain("the loads of scrolled-away items are cancelled") { provider.activeLoads("file-000.txt", size: 96) == 0 }
        try await eventuallyOnMain("the newly visible items load") { provider.activeLoads("file-399.txt", size: 96) == 1 }
        try await fixture.switchLayout(.details)
        try await eventuallyOnMain("the grid's loads stopped with the layout") { provider.activeLoads("file-399.txt", size: 96) == 0 }
    }

    @Test func thumbnailsFollowTheLayoutAndTheGlobalVeto() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/photo.png", typeDescription: "PNG image")
        let grid = try await fixture.openGrid("Documents", layout: .mediumIcons)
        #expect(grid.presentation.requestsThumbnails)
        #expect(fixture.gridView("photo.png")?.iconView.content?.requestsThumbnail == true)
        try await fixture.switchLayout(.smallIcons)
        #expect(fixture.gridView("photo.png")?.iconView.content?.requestsThumbnail == false)
        try await fixture.switchLayout(.tiles)
        #expect(fixture.gridView("photo.png")?.iconView.content?.requestsThumbnail == true)
        try await fixture.switchLayout(.list)
        #expect(fixture.gridView("photo.png")?.iconView.content?.requestsThumbnail == false)
        // "Always show icons, never thumbnails" wins over the layout (VIEW-100).
        try await fixture.switchLayout(.largeIcons)
        try await fixture.set(true, for: AppSettings.Keys.viewAlwaysShowIcons)
        try await eventuallyOnMain { fixture.grid?.presentation.requestsThumbnails == false }
        await fixture.settleGrid()
        #expect(fixture.gridView("photo.png")?.iconView.content?.requestsThumbnail == false)
    }

    @Test func folderIconsShowTheirContentsThroughThePreviewProvider() async throws {
        let base = SolidImageProvider()
        let previews = FakeFolderPreviews()
        let provider = FolderPreviewImageProvider(base: base, previews: previews, volume: nil)
        let folder = IconRequest(url: URL(filePath: "/tmp/Folder", directoryHint: .isDirectory), kind: .folder, pointSize: 96, scale: 2)
        let icon = try #require(await provider.icon(for: folder))
        #expect(icon.cgImage.width == 7)
        #expect(previews.requests == 1)
        // The composite is cached: a reused cell shows it at once.
        #expect(provider.placeholderIcon(for: folder)?.cgImage.width == 7)
        _ = await provider.icon(for: folder)
        #expect(previews.requests == 1)
        // Small folders, files, aliases and folders with a custom icon keep their icons.
        let small = IconRequest(url: URL(filePath: "/tmp/Folder", directoryHint: .isDirectory), kind: .folder, pointSize: 16, scale: 2)
        #expect(await provider.icon(for: small)?.cgImage.width == 1)
        let file = IconRequest(url: URL(filePath: "/tmp/a.txt"), kind: .file, pointSize: 96, scale: 2)
        #expect(await provider.icon(for: file)?.cgImage.width == 1)
        let custom = IconRequest(url: URL(filePath: "/tmp/Other", directoryHint: .isDirectory), kind: .folder, mayHaveCustomIcon: true, pointSize: 96, scale: 2)
        #expect(await provider.icon(for: custom)?.cgImage.width == 1)
        #expect(previews.requests == 1)
    }

    @Test func theGridUsesFolderPreviewsInIconLayoutsOnly() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Photos"], in: "Documents")
        fixture.environment.imageProvider = SolidImageProvider()
        fixture.environment.folderPreviews = FakeFolderPreviews()
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        #expect(grid.presentation.showsFolderPreviews)
        // Virtual items' symbols are drawn by the outer provider; files and folders reach the previews.
        #expect((fixture.gridView("Photos")?.iconView.imageProvider as? VirtualItemImageProvider)?.base is FolderPreviewImageProvider)
        try await fixture.switchLayout(.tiles)
        #expect(fixture.grid?.presentation.showsFolderPreviews == false)
        // Tiles show no contents previews: only a folder's own picture (PANE-139) is composed.
        let tiles = (fixture.gridView("Photos")?.iconView.imageProvider as? VirtualItemImageProvider)?.base as? FolderPreviewImageProvider
        #expect(tiles?.picturesOnly == true)
    }

    // MARK: PANE-139

    /// Stores a folder picture the way Properties ▸ Customize ▸ Choose File… and OK do.
    private func setFolderPicture(_ picture: URL?, of folder: URL, app: AppModel) async {
        await Self.storeFolderPicture(picture, of: folder, app: app)
    }

    /// Stores a folder picture through the view settings store, as Properties ▸ Customize ▸
    /// Choose File… and OK do (`nil`: Restore Default).
    static func storeFolderPicture(_ picture: URL?, of folder: URL, app: AppModel) async {
        let location = Location.folder(folder)
        let resolved = await app.viewSettingsService.resolve(location, capabilities: LocationCapabilities(), children: nil,
                                                             volumeClass: app.volumeClass(for: location), isCloudFolder: false)
        var settings = resolved.settings
        settings.folderPicture = picture.map { StoredBookmark(path: $0.path(percentEncoded: false)) }
        _ = app.viewSettingsService.record(settings, for: resolved)
    }

    /// Sets a folder picture with the view settings store's own entry point, as Properties ▸
    /// Customize ▸ OK does (`setFolderPicture(_:for:)`: written whatever
    /// `view.rememberFolderViews` says, announcing `.entry(context)`; `nil`: Restore Default).
    static func setFolderPictureInTheStore(_ picture: URL?, of folder: URL, app: AppModel) async {
        let resolved = await app.viewSettingsService.resolve(.folder(folder), capabilities: LocationCapabilities(), children: nil,
                                                             volumeClass: app.volumeClass(for: .folder(folder)), isCloudFolder: app.isCloudFolder(folder))
        guard let context = resolved.context else {
            Issue.record("no view settings context for \(folder.path(percentEncoded: false))")
            return
        }
        _ = app.stores.viewSettings.setFolderPicture(picture.map { StoredBookmark(path: $0.path(percentEncoded: false)) }, for: context)
    }

    /// PANE-139 through the store's entry point with "Remember each folder's view settings" off:
    /// the shown folder icon is composed with the picture at once, and after Restore Default the
    /// `.entry(context)` change redraws it and its request no longer carries the picture.
    @Test func aPictureSetInTheStoreRedrawsTheFolderIconAlsoWithoutRememberedViews() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewRememberFolderViews.name: .bool(false)])
        let previews = FakeFolderPreviews()
        fixture.folders(["Trips", "Other"], in: "Documents")
        fixture.environment.imageProvider = SolidImageProvider()
        fixture.environment.folderPreviews = previews
        let trips = URL(filePath: fixture.home + "/Documents/Trips", directoryHint: .isDirectory)
        let picture = URL(filePath: fixture.home + "/Pictures/beach.jpg")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        try await eventuallyOnMain("the folder icon is composed") { previews.pictures[trips.lastPathComponent] == .some(nil) }

        await Self.setFolderPictureInTheStore(picture, of: trips, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: trips, app: fixture.app)?.path(percentEncoded: false) == picture.path(percentEncoded: false))
        try await eventuallyOnMain("the shown icon is composed with the picture") {
            previews.pictures[trips.lastPathComponent] == .some(picture.path(percentEncoded: false))
        }
        #expect(previews.pictures["Other"] == .some(nil), "other folders stay without a picture")

        // Restore Default: the icon is drawn again, and its request has no picture.
        let requests = previews.requests
        await Self.setFolderPictureInTheStore(nil, of: trips, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: trips, app: fixture.app) == nil)
        try await eventuallyOnMain("the icon is redrawn without the picture") {
            previews.requests > requests && previews.pictures[trips.lastPathComponent] == .some(nil)
        }
        let view = try #require(fixture.gridView("Trips"))
        #expect(view.iconView.displayedImage != nil)
    }

    @Test func aFolderPictureShowsOnTheFolderIconAndRestoreDefaultRemovesIt() async throws {
        let fixture = try await BrowserFixture.make()
        let previews = FakeFolderPreviews()
        fixture.folders(["Trips", "Other"], in: "Documents")
        fixture.environment.imageProvider = SolidImageProvider()
        fixture.environment.folderPreviews = previews
        let trips = URL(filePath: fixture.home + "/Documents/Trips", directoryHint: .isDirectory)
        let picture = URL(filePath: fixture.home + "/Pictures/beach.jpg")
        await setFolderPicture(picture, of: trips, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: trips, app: fixture.app)?.path(percentEncoded: false) == picture.path(percentEncoded: false))
        try await fixture.openGrid("Documents", layout: .largeIcons)
        try await eventuallyOnMain("the folder icon is composed with its picture") {
            previews.pictures[trips.lastPathComponent] == picture.path(percentEncoded: false)
        }
        #expect(previews.pictures["Other"] == .some(nil) || previews.pictures["Other"] == nil)
        // Restore Default removes the picture: the shown icon is composed again without it.
        await setFolderPicture(nil, of: trips, app: fixture.app)
        #expect(await BrowserContext.folderPicture(of: trips, app: fixture.app) == nil)
        try await eventuallyOnMain("the folder icon is composed again without the picture") { previews.pictures[trips.lastPathComponent] == .some(nil) }
        // Choosing it again while the folder is shown puts it back at once.
        await setFolderPicture(picture, of: trips, app: fixture.app)
        try await eventuallyOnMain("the picture is back") { previews.pictures[trips.lastPathComponent] == .some(picture.path(percentEncoded: false)) }
    }

    @Test func withoutFolderPreviewsOnlyFoldersWithAPictureAreComposed() async {
        let previews = FakeFolderPreviews()
        let picture = URL(filePath: "/tmp/beach.jpg")
        let provider = FolderPreviewImageProvider(base: SolidImageProvider(), previews: previews, volume: nil,
                                                  folderPicture: { folder in folder.lastPathComponent == "Trips" ? picture : nil }, picturesOnly: true)
        let plain = IconRequest(url: URL(filePath: "/tmp/Other", directoryHint: .isDirectory), kind: .folder, pointSize: 96, scale: 2)
        #expect(await provider.icon(for: plain)?.cgImage.width == 1)
        #expect(previews.requests == 0)
        let trips = IconRequest(url: URL(filePath: "/tmp/Trips", directoryHint: .isDirectory), kind: .folder, pointSize: 96, scale: 2)
        #expect(await provider.icon(for: trips)?.cgImage.width == 7)
        #expect(previews.pictures["Trips"] == picture.path)
    }

    @Test func externalAdditionsAnimateWithoutAFullReload() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "c.txt"], in: "Documents")
        let grid = try await fixture.openGrid("Documents", layout: .largeIcons)
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let reloads = grid.reloadCount
        let added = fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { fixture.tab.contents.snapshot.count == 3 }
        await fixture.settleGrid()
        #expect(grid.incrementalUpdateCount >= 1)
        #expect(grid.reloadCount == reloads)
        #expect(grid.displayedCount(ofSection: 0) == 3)
        #expect(fixture.gridView("b.txt") != nil)
    }

    @Test func backRestoresTheSelectionAndTheScrollPositionOfTheGrid() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<300).map { String(format: "file-%03d.txt", $0) }, in: "Documents")
        fixture.files(["x.txt"], in: "Downloads")
        try await fixture.openGrid("Documents", layout: .mediumIcons, size: NSSize(width: 600, height: 300))
        let controller = try #require(fixture.controller)
        controller.reveal([fixture.rowID("file-250.txt")], selects: true, position: .top)
        await fixture.settleGrid()
        let anchor = try #require(controller.scrollAnchor)
        #expect(anchor.itemID != fixture.rowID("file-000.txt"))
        _ = await fixture.tab.navigate(to: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(fixture.tab)
        await fixture.settle()
        _ = await fixture.tab.goBack()
        try await fixture.waitUntilLoaded(fixture.tab)
        try await eventuallyOnMain { fixture.selectedNames == ["file-250.txt"] }
        try await eventuallyOnMain { fixture.grid != nil }
        await fixture.settleGrid()
        #expect(fixture.controller?.visibleItemIDs.contains(fixture.rowID("file-250.txt")) == true)
    }

    @Test func visibleItemsAndThePrefetchWindowFeedTheMetadataScheduler() async throws {
        let fixture = try await BrowserFixture.make()
        let names = (0..<400).map { String(format: "img-%03d.png", $0) }
        fixture.files(names, in: "Pictures")
        try await fixture.openGrid("Pictures", layout: .tiles, size: NSSize(width: 800, height: 240))
        let grid = try #require(fixture.grid)
        let visible = fixture.controller?.visibleItemIDs ?? []
        #expect(!visible.isEmpty)
        #expect(visible.count < 60)
        let prefetch = grid.prefetchItemIDs
        #expect(prefetch.count > visible.count)
        #expect(!prefetch.contains(fixture.rowID("img-399.png")))
        try await eventuallyOnMain { fixture.fakes.metadata.loadCalls.contains { $0.keys.contains(.dimensions) } }
        let loaded = Set(fixture.fakes.metadata.loadCalls.map { ($0.path as NSString).lastPathComponent })
        #expect(loaded.contains("img-000.png"))
        #expect(!loaded.contains("img-399.png"))
    }

    @Test func emptyFoldersShowTheEmptyStateOverTheGrid() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders([], in: "Empty")
        try await fixture.openGrid("Empty", layout: .mediumIcons)
        let summary = LocalizationOverride.$language.withValue("en") { fixture.controller?.contentState.title }
        #expect(fixture.controller?.contentState.showsItems == false)
        #expect(summary != nil)
        #expect(fixture.grid?.contentInsetsForOverlays.top == 0)
    }
}

/// Solid 1-pixel images for every request.
nonisolated final class SolidImageProvider: ItemImageProviding {
    private static let image: CGImage = {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        return context?.makeImage() ?? { preconditionFailure("image") }()
    }()

    func placeholderIcon(for request: IconRequest) -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func icon(for request: IconRequest) async -> IconImage? { IconImage(cgImage: Self.image, pointSize: request.pointSize, scale: request.scale) }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome { .unavailable(.noThumbnail) }
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}

/// Folder previews of 7 × 7 pixels that count their requests.
nonisolated final class FakeFolderPreviews: FolderPreviewProviding {
    private let count = Mutex(0)
    private let recordedPictures = Mutex<[String: String?]>([:])

    var requests: Int { count.withLock { $0 } }

    /// The folder picture path of the last request per folder name.
    var pictures: [String: String?] { recordedPictures.withLock { $0 } }

    func preview(for request: FolderPreviewRequest) async -> FolderPreviewOutcome {
        count.withLock { $0 += 1 }
        recordedPictures.withLock { $0[request.folderURL.lastPathComponent] = .some(request.folderPicture?.path(percentEncoded: false)) }
        let context = CGContext(data: nil, width: 7, height: 7, bitsPerComponent: 8, bytesPerRow: 28, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let image = context?.makeImage() else { return .plainFolder(.noPreviewableContents) }
        return .composite(ThumbnailImage(cgImage: image, scale: request.scale, source: .folderComposite))
    }
}

/// Icon loads that never finish until they are cancelled; counts the loads in flight per name
/// and point size.
nonisolated final class HangingImageProvider: ItemImageProviding {
    private let active = Mutex<[String: Int]>([:])

    /// The loads of a file name at a point size that started and were not cancelled yet.
    func activeLoads(_ name: String, size: Int) -> Int { active.withLock { $0["\(name)@\(size)"] ?? 0 } }

    func placeholderIcon(for request: IconRequest) -> IconImage? { nil }
    func icon(for request: IconRequest) async -> IconImage? {
        let key = "\(request.url?.lastPathComponent ?? "")@\(Int(request.pointSize))"
        active.withLock { $0[key, default: 0] += 1 }
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
        active.withLock { $0[key, default: 0] -= 1 }
        return nil
    }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { nil }
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome { .unavailable(.noThumbnail) }
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? { nil }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? { nil }
}
