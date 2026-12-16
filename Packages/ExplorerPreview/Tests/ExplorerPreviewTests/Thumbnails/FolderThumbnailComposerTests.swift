import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// VIEW-155: folder icons with contents previews.
@Suite(.timeLimit(.minutes(3)))
struct FolderThumbnailComposerTests {
    static func composer(policy: ThumbnailPolicy = ThumbnailPolicy(), listing: CountingFolderListing = CountingFolderListing())
        -> (FolderThumbnailComposer, ThumbnailService, FakeThumbnailGenerator) {
        let generator = FakeThumbnailGenerator()
        let service = ThumbnailService(configuration: .init(cacheByteLimit: 1 << 26, localConcurrency: 2), generator: generator,
                                       conditions: .testing(), policy: policy)
        return (FolderThumbnailComposer(thumbnailService: service, iconSource: CountingIconSource(), listing: listing), service, generator)
    }

    @Test func folderWithTwoImagesShowsBothInsideTheFolderIcon() async throws {
        let folder = try TemporaryDirectory()
        let photos = try folder.createFolder("Photos")
        try Fixtures.writeImage(to: photos.appendingPathComponent("b.jpg"), type: .jpeg)
        try Fixtures.writeImage(to: photos.appendingPathComponent("a.jpg"), type: .jpeg)
        try folder.createFile("Photos/readme.zip", contents: "zip")
        let (composer, service, generator) = Self.composer()
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: photos, pointSize: 96, scale: 2))
        let image = try #require(outcome.image)
        #expect(image.source == .folderComposite)
        #expect(image.cgImage.width == 192)
        #expect(Set(generator.calls.map(\.url.lastPathComponent)) == ["a.jpg", "b.jpg"])
        // Charged to the thumbnail budget (VIEWS-G282).
        #expect(service.cacheUsage.count >= 3)
        // The second request is served from the cache.
        _ = await composer.preview(for: FolderPreviewRequest(folderURL: photos, pointSize: 96, scale: 2))
        #expect(await composer.statistics.cacheHits == 1)
    }

    @Test func firstTwoByNaturalName() async throws {
        let folder = try TemporaryDirectory()
        for name in ["img10.png", "img2.png", "img1.png"] { try Fixtures.writeImage(to: folder.url(name)) }
        let (composer, _, generator) = Self.composer()
        _ = await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 64))
        #expect(generator.calls.map(\.url.lastPathComponent).sorted() == ["img1.png", "img2.png"])
    }

    @Test func onlyHiddenImagesShowAPlainFolder() async throws {
        let folder = try TemporaryDirectory()
        try Fixtures.writeImage(to: folder.url(".hidden.png"))
        try Fixtures.writeImage(to: folder.url("flagged.png"))
        try folder.setHidden("flagged.png")
        let (composer, _, _) = Self.composer()
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96))
        #expect(outcome == .plainFolder(.noPreviewableContents))
    }

    @Test func customFolderIconsWinAndDisableThePreview() async throws {
        let folder = try TemporaryDirectory()
        try Fixtures.writeImage(to: folder.url("a.png"))
        let listing = CountingFolderListing()
        let (composer, _, _) = Self.composer(listing: listing)
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96, hasCustomIcon: true))
        #expect(outcome == .plainFolder(.customIcon))
        #expect(listing.enumerations.count == 0)
    }

    @Test func aFolderPictureReplacesTheContents() async throws {
        let folder = try TemporaryDirectory()
        let empty = try folder.createFolder("Empty")
        let picture = try Fixtures.writeImage(to: folder.url("picture.jpg"), type: .jpeg)
        let listing = CountingFolderListing()
        let (composer, _, generator) = Self.composer(listing: listing)
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: empty, pointSize: 96, folderPicture: picture))
        #expect(outcome.image != nil)
        #expect(generator.calls.map(\.url) == [picture])
        #expect(listing.enumerations.count == 0)
    }

    @Test func networkVolumesDoNotEnumerateByDefault() async throws {
        let folder = try TemporaryDirectory()
        try Fixtures.writeImage(to: folder.url("a.png"))
        let listing = CountingFolderListing()
        let (composer, _, _) = Self.composer(listing: listing)
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96, volumeClass: .network))
        #expect(outcome == .plainFolder(.disabled))
        #expect(listing.enumerations.count == 0)
        let (enabled, _, _) = Self.composer(policy: ThumbnailPolicy(networkFolderPreviews: true), listing: listing)
        #expect(await enabled.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96, volumeClass: .network)).image != nil)
    }

    @Test func alwaysShowIconsRemovesFolderPreviews() async throws {
        let folder = try TemporaryDirectory()
        try Fixtures.writeImage(to: folder.url("a.png"))
        let (composer, _, _) = Self.composer(policy: ThumbnailPolicy(alwaysShowIcons: true))
        #expect(await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96)) == .plainFolder(.disabled))
        let (off, _, _) = Self.composer(policy: ThumbnailPolicy(folderContentPreviews: false))
        #expect(await off.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96)) == .plainFolder(.disabled))
    }

    @Test func datalessFoldersAreNeverEnumerated() async throws {
        let folder = try TemporaryDirectory()
        let listing = CountingFolderListing()
        let (composer, _, _) = Self.composer(listing: listing)
        #expect(await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, pointSize: 96, isDataless: true)) == .plainFolder(.dataless))
        #expect(listing.enumerations.count == 0)
    }

    @Test func addingAnImageUpdatesThePreviewAfterInvalidation() async throws {
        let folder = try TemporaryDirectory()
        let (composer, _, _) = Self.composer()
        let date = Date(timeIntervalSince1970: 1)
        #expect(await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, modificationDate: date, pointSize: 96)) == .plainFolder(.noPreviewableContents))
        try Fixtures.writeImage(to: folder.url("new.png"))
        await composer.invalidate(folder: folder.url)
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await composer.preview(for: FolderPreviewRequest(folderURL: folder.url, modificationDate: date, pointSize: 96))
        #expect(outcome.image != nil)
        #expect(clock.now - start < .seconds(1))
    }

    @Test func documentsAndPDFsArePreviewable() throws {
        let folder = try TemporaryDirectory()
        let pdf = try PDFFixtures.write(to: folder.url("a.pdf"), pages: 1)
        #expect(FolderThumbnailComposer.isPreviewable(pdf))
        #expect(FolderThumbnailComposer.isPreviewable(try folder.createFile("b.docx", contents: "x")))
        #expect(FolderThumbnailComposer.isPreviewable(try Fixtures.writeImage(to: folder.url("c.png"))))
        #expect(!FolderThumbnailComposer.isPreviewable(try folder.createFile("d.zip", contents: "x")))
        #expect(!FolderThumbnailComposer.isPreviewable(try folder.createFolder("Sub")))
    }

    @Test func requestFromAFolderItem() {
        let item = FileItem(url: URL(fileURLWithPath: "/tmp/Folder"), kind: .folder, dateModified: Date(timeIntervalSince1970: 3), flags: [.customIcon])
        let request = FolderPreviewRequest(item: item, pointSize: 96, scale: 2)
        #expect(request.hasCustomIcon)
        #expect(request.modificationDate == item.dateModified)
    }
}
