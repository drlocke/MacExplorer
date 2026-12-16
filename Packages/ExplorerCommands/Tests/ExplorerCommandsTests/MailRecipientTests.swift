import CoreGraphics
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCommands

/// Mail Recipient with picture resizing (CMD-216, DEV-141).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct MailRecipientTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["notes.txt", "photo.jpg", "drawing.svg", "scan.png"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    @Test func picturesAskForTheSizeAndAttachResizedCopiesInSelectionOrder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/notes.txt", "Documents/photo.jpg", "Documents/scan.png"], in: tab)
        #expect(await fixture.perform(.shareEmail) == .performed)
        let request = try #require(fixture.panels.attachFilesRequests.last)
        #expect(request.pictures.map(\.lastPathComponent) == ["photo.jpg", "scan.png"])
        #expect(request.otherFiles.map(\.lastPathComponent) == ["notes.txt"])
        #expect(Set(request.estimatedTotals.keys) == Set(MailPictureSize.allCases))
        #expect(request.defaultSize == .medium)
        #expect(fixture.images.calls == ["estimate:2:1", "resize:medium:2"])
        let share = try #require(fixture.sharing.shares.last)
        #expect(share.service == ShareCommands.mailService)
        #expect(share.items.map(\.lastPathComponent) == ["notes.txt", "photo.jpg", "scan.jpg"])
        #expect(share.items[1].path(percentEncoded: false).hasPrefix("/tmp/mail/"))
        #expect(share.anchor.windowID == window.id)
    }

    @Test func originalSizeAttachesTheOriginals() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/photo.jpg"], in: tab)
        fixture.panels.mailPictureSize = .original
        await fixture.perform(.shareEmail)
        #expect(fixture.sharing.shares.last?.items == [fixture.url("Documents/photo.jpg")])
        #expect(!fixture.images.calls.contains { $0.hasPrefix("resize") })
    }

    @Test func cancellingTheSheetSendsNothing() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/photo.jpg"], in: tab)
        fixture.panels.mailPictureSize = nil
        #expect(await fixture.perform(.shareEmail) == .cancelled)
        #expect(fixture.sharing.shares.isEmpty)
    }

    @Test func nonPicturesSkipTheSheet() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/notes.txt", "Documents/drawing.svg"], in: tab)
        await fixture.perform(.shareEmail)
        #expect(fixture.panels.attachFilesRequests.isEmpty, "vector drawings are not resized")
        #expect(fixture.sharing.shares.last?.items.count == 2)
    }

    @Test func mailRecipientIsDisabledWhenMailCannotTakeTheItems() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/notes.txt"], in: tab)
        #expect(fixture.state(.shareEmail).isEnabled)
        fixture.environment.canComposeMail = { _ in false }
        #expect(!fixture.state(.shareEmail).isEnabled)
    }

    @Test func sizeTitlesInEnglishAndGerman() {
        LocalizationOverride.withLanguage("en") {
            #expect(MailPictureSize.allCases.map(\.title) == [
                "Smaller: 640 × 480", "Small: 800 × 600", "Medium: 1024 × 768", "Large: 1280 × 1024", "Original Size",
            ])
            #expect(AttachFilesRequest.title == "Attach Files")
            #expect(AttachFilesRequest.estimatedSizeText("1.2 MB") == "Total estimated size: 1.2 MB")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(MailPictureSize.allCases.map(\.title) == [
                "Kleiner: 640 × 480", "Klein: 800 × 600", "Mittel: 1024 × 768", "Groß: 1280 × 1024", "Originalgröße",
            ])
            #expect(AttachFilesRequest.title == "Dateien anhängen")
            #expect(AttachFilesRequest.pictureSizeLabel == "Bildgröße:")
            #expect(AttachFilesRequest.attachButton == "Anhängen")
        }
    }
}

/// The ImageIO resizing of Mail Recipient against real image files.
@Suite(.limitedConcurrency) struct MailPictureResizerTests {
    /// Writes a JPEG of `width` × `height` pixels with an EXIF orientation.
    private func writeJPEG(to url: URL, width: Int, height: Int, orientation: Int = 1) throws {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func resizedCopiesKeepTheAspectRatioAndApplyTheOrientation() throws {
        let temp = try TemporaryDirectory(prefix: "MailPictureResizerTests")
        let landscape = temp.url("Landscape.jpg")
        let rotated = temp.url("Rotated.jpg")
        let small = temp.url("Small.jpg")
        try writeJPEG(to: landscape, width: 2_000, height: 1_500)
        try writeJPEG(to: rotated, width: 2_000, height: 1_000, orientation: 6)
        try writeJPEG(to: small, width: 300, height: 200)
        let copies = try MailPictureResizer.resize([landscape, rotated, small], size: .medium)
        defer { try? FileManager.default.removeItem(at: copies[0].deletingLastPathComponent()) }
        #expect(copies.count == 3)
        #expect(copies[0] != landscape && copies[0].pathExtension == "jpg")
        let first = try #require(MailPictureResizer.pixelSize(of: copies[0]))
        #expect(first.width == 1_024 && first.height == 768)
        let second = try #require(MailPictureResizer.pixelSize(of: copies[1]))
        #expect(second.width == 512 && second.height == 1_024, "the EXIF rotation is applied")
        #expect(copies[2] == small, "a picture that is small enough is attached as it is")
        #expect(try MailPictureResizer.resize([landscape], size: .original) == [landscape])
    }

    @Test func estimatesScaleWithThePixelCount() {
        #expect(MailPictureResizer.estimatedSize(fileSize: 4_000_000, pixels: (4_000, 3_000), size: .original) == 4_000_000)
        #expect(MailPictureResizer.estimatedSize(fileSize: 4_000_000, pixels: (4_000, 3_000), size: .medium) == Int64(1_024.0 * 768.0 * 0.25))
        #expect(MailPictureResizer.estimatedSize(fileSize: 50_000, pixels: (600, 400), size: .smaller) == 50_000, "already small")
        #expect(MailPictureResizer.estimatedSize(fileSize: 10_000, pixels: (4_000, 3_000), size: .large) == 10_000, "never larger than the file")
        #expect(MailPictureResizer.estimatedSize(fileSize: 10_000, pixels: nil, size: .large) == 10_000)
    }

    @Test func totalsAddTheOtherFiles() throws {
        let temp = try TemporaryDirectory(prefix: "MailPictureResizerTests")
        let picture = temp.url("Photo.jpg")
        try writeJPEG(to: picture, width: 3_000, height: 2_000)
        let other = try temp.createFile("notes.txt", size: 1_000)
        let totals = MailPictureResizer.estimates(pictures: [picture], otherFiles: [other])
        let pictureSize = Int64(try #require(try picture.resourceValues(forKeys: [.fileSizeKey]).fileSize))
        #expect(totals[.original] == pictureSize + 1_000)
        #expect((totals[.smaller] ?? 0) <= (totals[.medium] ?? 0))
        #expect((totals[.smaller] ?? 0) >= 1_000)
    }
}
