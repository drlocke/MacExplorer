import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDialogsUI

/// A subject mask: the centre of the picture, or no subject at all.
nonisolated struct FixedMask: ForegroundMaskGenerating {
    var findsSubject = true

    func foregroundMask(for image: CGImage) async throws -> CGImage? {
        guard findsSubject else { return nil }
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.setFillColor(gray: 1, alpha: 1)
        context?.fill(CGRect(x: image.width / 4, y: image.height / 4, width: image.width / 2, height: image.height / 2))
        return context?.makeImage()
    }
}

/// A Trash inside the test's temporary folder.
nonisolated struct FolderTrash: ItemTrashing {
    let folder: URL

    func trashItem(at url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

/// Blur Background (DEV-132): the editor sheet, Save as Copy, Replace Original with undo and
/// the no-subject message.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct BlurBackgroundSheetTests {
    static func makePhoto(in fixture: DialogFixture, name: String = "Photo.jpg") throws -> URL {
        let url = try fixture.temp.createFolder("Users/alex/Pictures").appendingPathComponent(name)
        let size = 64
        let context = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for x in 0..<8 {
            context.setFillColor(red: CGFloat(x) / 8, green: 0.4, blue: 1 - CGFloat(x) / 8, alpha: 1)
            context.fill(CGRect(x: x * 8, y: 0, width: 8, height: size))
        }
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func start(_ fixture: CoordinatorFixture, photo: URL, findsSubject: Bool = true)
        async throws -> (Task<BlurBackgroundOutcome, Never>, BlurBackgroundSheet) {
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        let actions = BackgroundActions(maskGenerator: FixedMask(findsSubject: findsSubject),
                                        trash: FolderTrash(folder: fixture.base.temp.url("Trash")))
        let task = Task { await coordinator.blurBackground(photo, actions: actions, anchor: anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.currentBlurSheet)
        await sheet.waitForPreview()
        return (task, sheet)
    }

    @Test func saveAsCopyWritesTheBlurredCopyNextToTheOriginalAndASecondRunCountsUp() async throws {
        let fixture = try await CoordinatorFixture.make()
        let photo = try Self.makePhoto(in: fixture.base)
        let (task, sheet) = try await start(fixture, photo: photo)
        #expect(sheet.intensitySlider.doubleValue == 50, "the default intensity is 50 %")
        #expect(sheet.beforeAfterControl.selectedSegment == 1, "the preview shows the result")
        #expect(sheet.blurredImage != nil)
        #expect(sheet.saveCopyButton.isEnabled)
        sheet.beforeAfterControl.selectedSegment = 0
        sheet.beforeAfterControl.sendAction(sheet.beforeAfterControl.action, to: sheet.beforeAfterControl.target)
        #expect(sheet.imageView.image === sheet.originalImage, "Before shows the original")
        await sheet.perform("saveCopy")
        guard case .savedCopy(let copy) = await task.value else {
            Issue.record("Save as Copy writes a copy")
            return
        }
        #expect(["Photo - blurred.jpg", "Photo - weichgezeichnet.jpg"].contains(copy.lastPathComponent))
        #expect(FileManager.default.fileExists(atPath: copy.path))
        let (second, again) = try await start(fixture, photo: photo)
        await again.perform("saveCopy")
        guard case .savedCopy(let next) = await second.value else {
            Issue.record("a second copy")
            return
        }
        #expect(next.lastPathComponent.hasSuffix(" (2).jpg"), "the duplicate naming style: \(next.lastPathComponent)")
    }

    @Test func replaceOriginalAsksFirstAndIsUndoable() async throws {
        let fixture = try await CoordinatorFixture.make()
        let photo = try Self.makePhoto(in: fixture.base)
        let originalData = try Data(contentsOf: photo)
        let (task, sheet) = try await start(fixture, photo: photo)
        let replace = Task { await sheet.perform("replace") }
        let alert = try await fixture.base.waitForPresentation(count: 2)
        #expect(alert.placement == .sheet(parent: sheet.window), "the confirmation is a sheet on the editor")
        let button = try #require(alert.window.contentView?.allSubviews.compactMap { $0 as? NSButton }.first { $0.title == loc("blur.replaceConfirm") })
        button.performClick(nil)
        await replace.value
        guard case .replaced(let replacement) = await task.value else {
            Issue.record("Replace Original replaces the picture")
            return
        }
        #expect(try Data(contentsOf: photo) != originalData, "the picture is blurred")
        #expect(FileManager.default.fileExists(atPath: replacement.originalInTrash.path), "the original is in the Trash")
        #expect(fixture.base.app.undo.canUndo)
        _ = await fixture.base.app.undo.undo()
        #expect(try Data(contentsOf: photo) == originalData, "Edit ▸ Undo brings the original back")
    }

    @Test func anImageWithoutASubjectShowsTheMessage() async throws {
        let fixture = try await CoordinatorFixture.make()
        let photo = try Self.makePhoto(in: fixture.base)
        let (task, sheet) = try await start(fixture, photo: photo, findsSubject: false)
        #expect(!sheet.problemLabel.isHidden)
        #expect(sheet.problemLabel.stringValue == BackgroundActions.noSubjectMessage)
        #expect(!sheet.saveCopyButton.isEnabled)
        #expect(!sheet.replaceButton.isEnabled)
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == .cancelled)
        #expect(withLanguage("de") { loc("blur.saveCopy") } == "Als Kopie sichern")
    }
}
