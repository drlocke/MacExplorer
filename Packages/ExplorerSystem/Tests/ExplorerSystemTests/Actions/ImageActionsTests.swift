import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSystem

enum ImageProbe {
    static func properties(_ url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [:] }
        return (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
    }

    static func orientation(_ url: URL) -> Int { (properties(url)[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1 }

    static func image(_ url: URL, index: Int = 0) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, index, nil)
    }

    static func frameCount(_ url: URL) -> Int {
        CGImageSourceCreateWithURL(url as CFURL, nil).map(CGImageSourceGetCount) ?? 0
    }

    /// RGBA of a pixel (top-left origin) after drawing into an sRGB context.
    static func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return data }
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return data
    }

    /// The entropy-coded JPEG data from the first SOS marker to the end of the file.
    static func jpegScanData(_ url: URL) throws -> Data {
        let data = try Data(contentsOf: url)
        let bytes = [UInt8](data)
        for index in 0..<(bytes.count - 1) where bytes[index] == 0xFF && bytes[index + 1] == 0xDA {
            return data.subdata(in: index..<data.count)
        }
        return Data()
    }

    /// An image whose four quadrants have distinct colours (top-left red, top-right green,
    /// bottom-left blue, bottom-right white).
    static func writeQuadrants(to url: URL, type: UTType, width: Int = 8, height: Int = 6, frames: Int = 1) throws {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        let halfW = CGFloat(width / 2), halfH = CGFloat(height / 2)
        // CG origin is bottom-left: the top row is y = height - 1.
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); context.fill(CGRect(x: 0, y: halfH, width: halfW, height: halfH))
        context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)); context.fill(CGRect(x: halfW, y: halfH, width: halfW, height: halfH))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: halfW, height: halfH))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); context.fill(CGRect(x: halfW, y: 0, width: halfW, height: halfH))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        for _ in 0..<frames {
            let properties: [CFString: Any] = type == .gif ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] : [:]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct ImageRotationTests {
    @Test func orientationArithmetic() {
        #expect([1, 6, 3, 8].map { ImageOrientation.rotated($0, .right) } == [6, 3, 8, 1])
        #expect([2, 7, 4, 5].map { ImageOrientation.rotated($0, .right) } == [7, 4, 5, 2])
        for value in 1...8 {
            #expect(ImageOrientation.rotated(ImageOrientation.rotated(value, .right), .left) == value)
            var turned = value
            for _ in 0..<4 { turned = ImageOrientation.rotated(turned, .right) }
            #expect(turned == value)
        }
        #expect(ImageOrientation.rotated(99, .right) == 6)
        #expect(ImageRotationDirection.left.inverse == .right)
    }

    @Test func supportedFormats() throws {
        #expect(ImageRotator.method(for: .jpeg) == .orientationTag)
        #expect(ImageRotator.method(for: .heic) == .orientationTag)
        #expect(ImageRotator.method(for: .tiff) == .orientationTag)
        #expect(ImageRotator.method(for: .png) == .losslessReencode)
        #expect(ImageRotator.method(for: .gif) == .losslessReencode)
        #expect(ImageRotator.method(for: .bmp) == .losslessReencode)
        #expect(ImageRotator.method(for: .pdf) == nil)
        #expect(ImageRotator.method(for: .plainText) == nil)
        let directory = try TemporaryDirectory()
        #expect(!ImageRotator.canRotate(try directory.createFile("a.txt", contents: "x")))
        #expect(ImageRotator.canRotate(directory.url("photo.jpg")))
    }

    @Test func jpegRotationChangesOnlyTheOrientation() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Photo.jpg"), width: 64, height: 48, type: .jpeg)
        let before = try ImageProbe.jpegScanData(photo)
        let created = try FileManager.default.attributesOfItem(atPath: photo.path)[.creationDate] as? Date
        #expect(try await ImageRotator().rotate(photo, .right) == .orientationTag)
        #expect(ImageProbe.orientation(photo) == 6)
        #expect(try ImageProbe.jpegScanData(photo) == before, "pixel data bytes unchanged")
        #expect((ImageProbe.properties(photo)[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "FixtureCam 1")
        #expect(try FileManager.default.attributesOfItem(atPath: photo.path)[.creationDate] as? Date == created)
        // Undo = the inverse rotation.
        try await ImageRotator().rotate(photo, .left)
        #expect(ImageProbe.orientation(photo) == 1)
        #expect(try ImageProbe.jpegScanData(photo) == before)
    }

    @Test func tiffRotationChangesTheOrientationToo() async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url("scan.tiff")
        try ImageProbe.writeQuadrants(to: file, type: .tiff)
        try await ImageRotator().rotate(file, .left)
        #expect(ImageProbe.orientation(file) == 8)
    }

    @Test func pngPixelsAreRotatedLosslessly() async throws {
        let directory = try TemporaryDirectory()
        let file = directory.url("Diagram.png")
        try ImageProbe.writeQuadrants(to: file, type: .png)
        #expect(try await ImageRotator().rotate(file, .right) == .losslessReencode)
        let rotated = try #require(ImageProbe.image(file))
        #expect(rotated.width == 6 && rotated.height == 8)
        // Clockwise: top-left becomes top-right; bottom-left becomes top-left.
        #expect(ImageProbe.pixel(rotated, x: 5, y: 0) == [255, 0, 0, 255])
        #expect(ImageProbe.pixel(rotated, x: 0, y: 0) == [0, 0, 255, 255])
        #expect(ImageProbe.pixel(rotated, x: 5, y: 7) == [0, 255, 0, 255])
        #expect(ImageProbe.pixel(rotated, x: 0, y: 7) == [255, 255, 255, 255])
        try await ImageRotator().rotate(file, .left)
        let back = try #require(ImageProbe.image(file))
        #expect(back.width == 8 && back.height == 6)
        #expect(ImageProbe.pixel(back, x: 0, y: 0) == [255, 0, 0, 255])
    }

    @Test func gifsKeepAllFramesAndBMPsRotate() async throws {
        let directory = try TemporaryDirectory()
        let gif = directory.url("anim.gif")
        try ImageProbe.writeQuadrants(to: gif, type: .gif, frames: 3)
        try await ImageRotator().rotate(gif, .left)
        #expect(ImageProbe.frameCount(gif) == 3)
        #expect(ImageProbe.image(gif, index: 2)?.width == 6)
        let bmp = directory.url("icon.bmp")
        try ImageProbe.writeQuadrants(to: bmp, type: .bmp)
        try await ImageRotator().rotate(bmp, .right)
        #expect(ImageProbe.image(bmp)?.height == 8)
    }

    @Test func unsupportedFilesAreRejected() async throws {
        let directory = try TemporaryDirectory()
        let text = try directory.createFile("readme.txt", contents: "x")
        await #expect(throws: ExplorerError.self) { try await ImageRotator().rotate(text, .right) }
        #expect(try String(contentsOf: text, encoding: .utf8) == "x")
    }

    @Test func batchesReportProgress() async throws {
        let directory = try TemporaryDirectory()
        let files = try (1...20).map { try Fixtures.writeImage(to: directory.url("img\($0).jpg"), type: .jpeg) }
        let progress = ActionProgressLog()
        let results = await ImageRotator().rotate(files + [directory.url("missing.jpg")], .right) { done, total in progress.append(done, total) }
        #expect(results.values.filter { (try? $0.get()) != nil }.count == 20)
        #expect(progress.entries.count == 21)
        #expect(progress.entries.last == [21, 21])
        #expect(files.allSatisfy { ImageProbe.orientation($0) == 6 })
    }

    @Test func metadataCanBeStripped() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Photo.jpg"), type: .jpeg, orientation: 6)
        let copy = directory.url("Photo clean.jpg")
        try await ImageRotator().writeCopyWithoutMetadata(of: photo, to: copy)
        let properties = ImageProbe.properties(copy)
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        #expect((properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect(ImageProbe.orientation(copy) == 6, "the orientation stays so the picture looks the same")
    }
}

final class ActionProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _entries: [[Int]] = []
    var entries: [[Int]] { lock.withLock { _entries } }
    func append(_ done: Int, _ total: Int) { lock.withLock { _entries.append([done, total]) } }
}

/// A mask generator that marks the left half of the image as the subject.
struct LeftHalfMask: ForegroundMaskGenerating {
    var finds = true
    func foregroundMask(for image: CGImage) async throws -> CGImage? {
        guard finds else { return nil }
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: image.width / 2, height: image.height))
        return context.makeImage()
    }
}

@Suite(.timeLimit(.minutes(3)))
struct BackgroundActionsTests {
    @Test func removeBackgroundCreatesATransparentPNGNextToTheOriginal() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Holiday.jpg"), width: 40, height: 20, type: .jpeg)
        let actions = BackgroundActions(maskGenerator: LeftHalfMask(), trash: TrashIntoFolder(folder: directory.url("Trash")))
        let output = try await LocalizationOverride.withLanguage("en") { try await actions.removeBackground(from: photo, naming: .windows) }
        #expect(output.output.lastPathComponent == "Holiday - no background.png")
        let image = try #require(ImageProbe.image(output.output))
        #expect(image.alphaInfo != .none && image.alphaInfo != .noneSkipLast)
        #expect(ImageProbe.pixel(image, x: 30, y: 10)[3] == 0, "background is transparent")
        #expect(ImageProbe.pixel(image, x: 5, y: 10)[3] == 255, "subject is opaque")
        let second = try await LocalizationOverride.withLanguage("en") { try await actions.removeBackground(from: photo, naming: .windows) }
        #expect(second.output.lastPathComponent == "Holiday - no background (2).png")
        let german = try await LocalizationOverride.withLanguage("de") { try await actions.removeBackground(from: photo, naming: .finder) }
        #expect(german.output.lastPathComponent == "Holiday - ohne Hintergrund.png")
    }

    @Test func severalImagesRunAsOneJob() async throws {
        let directory = try TemporaryDirectory()
        let photos = try (1...3).map { try Fixtures.writeImage(to: directory.url("P\($0).png"), width: 16, height: 16, type: .png) }
        let progress = ActionProgressLog()
        let results = await BackgroundActions(maskGenerator: LeftHalfMask()).removeBackground(from: photos, naming: .windows) { progress.append($0, $1) }
        #expect(results.values.compactMap { try? $0.get() }.count == 3)
        #expect(progress.entries == [[1, 3], [2, 3], [3, 3]])
    }

    @Test func noSubjectShowsTheMessage() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Blank.png"), type: .png)
        let actions = BackgroundActions(maskGenerator: LeftHalfMask(finds: false))
        do {
            _ = try await actions.removeBackground(from: photo, naming: .windows)
            Issue.record("expected no subject")
        } catch {
            #expect(error.kind == .unsupported)
        }
        LocalizationOverride.withLanguage("en") { #expect(BackgroundActions.noSubjectMessage == "No subject was found in this image.") }
        LocalizationOverride.withLanguage("de") { #expect(BackgroundActions.noSubjectMessage == "In diesem Bild wurde kein Motiv gefunden.") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.url.path) == ["Blank.png"])
    }

    @Test func blurBackgroundSavesACopyOrReplacesTheOriginal() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Portrait.jpg"), width: 60, height: 40, type: .jpeg)
        let trash = TrashIntoFolder(folder: directory.url("Trash"))
        let actions = BackgroundActions(maskGenerator: LeftHalfMask(), trash: trash)
        let copy = try await LocalizationOverride.withLanguage("en") { try await actions.saveBlurredCopy(of: photo, naming: .windows) }
        #expect(copy.output.lastPathComponent == "Portrait - blurred.jpg")
        #expect(UTType(filenameExtension: copy.output.pathExtension) == .jpeg)
        #expect((ImageProbe.properties(copy.output)[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "FixtureCam 1")
        let second = try await LocalizationOverride.withLanguage("de") { try await actions.saveBlurredCopy(of: photo, naming: .windows) }
        #expect(second.output.lastPathComponent == "Portrait - weichgezeichnet.jpg")
        let third = try await LocalizationOverride.withLanguage("en") { try await actions.saveBlurredCopy(of: photo, naming: .windows) }
        #expect(third.output.lastPathComponent == "Portrait - blurred (2).jpg")

        let preview = try await actions.blurredImage(of: photo, intensity: 1)
        #expect(preview.width == 60 && preview.height == 40)

        let original = try Data(contentsOf: photo)
        let replacement = try await actions.replaceWithBlurred(photo)
        #expect(try Data(contentsOf: replacement.originalInTrash) == original, "the original is kept in the Trash for undo")
        #expect(try Data(contentsOf: photo) != original)
        #expect(FileManager.default.fileExists(atPath: photo.path))
    }

    @Test func supportedImageTypes() throws {
        let directory = try TemporaryDirectory()
        #expect(BackgroundActions.supports(directory.url("a.heic")))
        #expect(BackgroundActions.supports(directory.url("a.webp")))
        #expect(BackgroundActions.supports(directory.url("a.JPG")))
        #expect(!BackgroundActions.supports(directory.url("a.gif")))
        #expect(!BackgroundActions.supports(try directory.createFile("a.pdf", contents: "%PDF")))
        #expect(BackgroundActions.defaultBlurIntensity == 0.5)
    }

    @Test func theVisionGeneratorRunsOnDevice() async throws {
        let directory = try TemporaryDirectory()
        let photo = try Fixtures.writeImage(to: directory.url("Flat.png"), width: 64, height: 64, type: .png)
        let image = try #require(ImageProbe.image(photo))
        // A flat synthetic picture may or may not contain a "subject"; the call must not fail
        // in a way other than a Vision error, and a mask has the image's size.
        if let mask = try? await VisionForegroundMaskGenerator().foregroundMask(for: image) {
            #expect(mask.width == 64 && mask.height == 64)
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DesktopPictureTests {
    final class SetterRecorder: DesktopPictureSetting, @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [(URL, DisplayIdentifier)] = []
        let screens: [DisplayIdentifier]
        let current: DisplayIdentifier?
        init(screens: [DisplayIdentifier], current: DisplayIdentifier?) {
            self.screens = screens
            self.current = current
        }
        var calls: [(URL, DisplayIdentifier)] { lock.withLock { _calls } }
        func displays() -> [DisplayIdentifier] { screens }
        func currentDisplay() -> DisplayIdentifier? { current }
        func setDesktopImage(_ url: URL, on display: DisplayIdentifier) throws { lock.withLock { _calls.append((url, display)) } }
    }

    let images = (1...3).map { URL(fileURLWithPath: "/Users/alex/Pictures/\($0).jpg") }

    @Test func thePictureIsSetOnEveryDisplayOrTheCurrentOne() async throws {
        let setter = SetterRecorder(screens: [DisplayIdentifier(1), DisplayIdentifier(2)], current: DisplayIdentifier(2))
        let service = DesktopPictureService(setter: setter, scheduler: ManualWorkScheduler())
        try await service.setDesktopPicture([images[0]])
        #expect(setter.calls.map(\.1) == [DisplayIdentifier(1), DisplayIdentifier(2)])
        try await service.setDesktopPicture([images[1]], target: .currentDisplay)
        #expect(setter.calls.last.map { [$0.0.lastPathComponent, $0.1.description] } == ["2.jpg", "display 2"])
        #expect(!service.isRotating)
        let options = SystemDesktopPictureSetter.options
        #expect(options[.imageScaling] as? UInt == NSImageScaling.scaleProportionallyUpOrDown.rawValue)
        #expect(options[.allowClipping] as? Bool == true)
    }

    @Test func rotationChangesThePictureEvery30MinutesUntilStopped() async throws {
        let setter = SetterRecorder(screens: [DisplayIdentifier(1)], current: nil)
        let scheduler = ManualWorkScheduler()
        let service = DesktopPictureService(setter: setter, scheduler: scheduler)
        try await service.setDesktopPicture(images, mode: .rotateEvery30Minutes)
        #expect(service.isRotating)
        #expect(setter.calls.map(\.0) == [images[0]])
        await scheduler.advance(by: .seconds(29 * 60))
        #expect(setter.calls.count == 1)
        await scheduler.advance(by: .seconds(60))
        #expect(setter.calls.map(\.0) == [images[0], images[1]])
        await scheduler.advance(by: .seconds(60 * 60))
        #expect(setter.calls.map(\.0) == [images[0], images[1], images[2], images[0]])
        service.stopRotation()
        await scheduler.advance(by: .seconds(3 * 60 * 60))
        #expect(setter.calls.count == 4)
        #expect(!service.isRotating)
    }
}

