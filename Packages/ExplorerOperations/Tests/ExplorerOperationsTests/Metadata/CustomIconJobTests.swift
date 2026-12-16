import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Custom icons (DEV-026 "Change volume icon", the Customize tab): folders get `Icon\r`, volume
/// roots `.VolumeIcon.icns`, Restore Default removes them, and undo brings the previous icon back.
extension PropertyWriterTests {
    /// A 64 × 64 PNG icon.
    static func iconData(color: NSColor) throws -> Data {
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw ExplorerError(.corrupt) }
        return png
    }

    func restore(_ outcome: OperationOutcome) async throws {
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step,
                  let job = WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path), dependencies: .init(passwords: ArchivePasswordStore()))
            else { continue }
            _ = try await job.run(in: WriterTestContext())
        }
    }

    @Test func folderIconsAreSetRestoredAndUndone() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Pictures")
        #expect(!CustomIconJob.hasCustomIcon(folder))
        let outcome = try await CustomIconJob(target: folder, image: try Self.iconData(color: .systemRed)).run(in: WriterTestContext())
        #expect(outcome.affectedItems == [folder])
        #expect(CustomIconJob.hasCustomIcon(folder))
        #expect(directory.exists("Pictures/Icon\r"))
        // Restore Default removes it; undo of that brings the icon back.
        let restored = try await CustomIconJob(target: folder, image: nil).run(in: WriterTestContext())
        #expect(!CustomIconJob.hasCustomIcon(folder))
        try await restore(restored)
        #expect(CustomIconJob.hasCustomIcon(folder))
        // Undo of the first change removes the icon again.
        try await restore(outcome)
        #expect(!CustomIconJob.hasCustomIcon(folder))
    }

    @Test func unreadableImagesAreRefused() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Plain")
        let outcome = try await CustomIconJob(target: folder, image: Data("not an image".utf8)).run(in: WriterTestContext(recovery: { _ in .skip }))
        #expect(outcome.failures.first?.error.kind == .unsupported)
        #expect(!CustomIconJob.hasCustomIcon(folder))
    }

    @Test func volumeIconsAreWrittenAtTheVolumeRoot() async throws {
        let directory = try TemporaryDirectory()
        guard let image = DiskImageFixture.attachFAT(in: directory.url("")) else { return }
        defer { image.detach() }
        let root = image.mountPoint
        _ = try await CustomIconJob(target: root, image: try Self.iconData(color: .systemBlue)).run(in: WriterTestContext())
        #expect(FileManager.default.fileExists(atPath: root.appending(component: ".VolumeIcon.icns").path))
        #expect(CustomIconJob.hasCustomIcon(root))
        _ = try await CustomIconJob(target: root, image: nil).run(in: WriterTestContext())
        #expect(!FileManager.default.fileExists(atPath: root.appending(component: ".VolumeIcon.icns").path))
    }
}
