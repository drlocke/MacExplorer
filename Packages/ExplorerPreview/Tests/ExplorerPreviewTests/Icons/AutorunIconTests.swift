import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// DEV-026: Windows drives without their own volume icon show the image of `autorun.inf`.
@Suite(.timeLimit(.minutes(3)))
struct AutorunIconTests {
    /// A PNG file of one colour.
    static func writeImage(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, TestImages.solid(width: 32, height: 32), nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    @Test func theIconLineOfTheAutorunSectionIsRead() {
        func value(_ text: String) -> String? { AutorunIcon.iconValue(inAutorunINF: Data(text.utf8)) }
        #expect(value("[autorun]\r\nopen=setup.exe\r\nicon=drive.ico\r\n") == "drive.ico")
        #expect(value("[AutoRun]\nIcon = \"Icons\\My Drive.ico\",0\n") == "Icons\\My Drive.ico")
        #expect(value("[autorun]\nicon=setup.exe,0\n") == "setup.exe")
        #expect(value("[autorun]\nicon=art/logo.png\n") == "art\\logo.png")
        #expect(value("; comment\n[Content]\nicon=other.ico\n[autorun]\nlabel=USB\n") == nil)
        #expect(value("icon=before-any-section.ico") == nil)
    }

    @Test func imagesAreFoundWhateverTheirCapitalisation() throws {
        let volume = try TemporaryDirectory()
        try volume.createFile("AUTORUN.INF", contents: "[autorun]\r\nicon=Icons\\Drive.PNG\r\n")
        try Self.writeImage(to: volume.url("icons/drive.png"))
        let url = try #require(AutorunIcon.iconURL(forVolumeAt: volume.url))
        #expect(url.path == volume.url("icons/drive.png").path)
        let image = try #require(AutorunIcon.image(forVolumeAt: volume.url, fileSystemType: "msdos"))
        #expect(image.isValid)
    }

    @Test func onlyWindowsDrivesWithoutTheirOwnIconAndWithImagesQualify() throws {
        let volume = try TemporaryDirectory()
        try volume.createFile("autorun.inf", contents: "[autorun]\nicon=drive.png\n")
        try Self.writeImage(to: volume.url("drive.png"))
        #expect(AutorunIcon.image(forVolumeAt: volume.url, fileSystemType: "exfat") != nil)
        #expect(AutorunIcon.image(forVolumeAt: volume.url, fileSystemType: "apfs") == nil, "Mac volumes use their own icons")
        try volume.createFile(".VolumeIcon.icns", contents: "icns")
        #expect(AutorunIcon.image(forVolumeAt: volume.url, fileSystemType: "msdos") == nil, "a custom volume icon wins")

        let program = try TemporaryDirectory()
        try program.createFile("autorun.inf", contents: "[autorun]\nicon=setup.exe,0\n")
        try program.createFile("setup.exe", contents: "MZ")
        #expect(AutorunIcon.image(forVolumeAt: program.url, fileSystemType: "msdos") == nil, "icons inside programs are not read")

        let escaping = try TemporaryDirectory()
        try escaping.createFile("autorun.inf", contents: "[autorun]\nicon=..\\outside.png\n")
        #expect(AutorunIcon.iconURL(forVolumeAt: escaping.url) == nil)
        #expect(AutorunIcon.image(forVolumeAt: try TemporaryDirectory().url, fileSystemType: "msdos") == nil, "no autorun.inf")
    }

    @Test func theIconServiceShowsTheOverrideForVolumes() async throws {
        let source = CountingIconSource()
        let asked = Counter()
        let service = IconService(source: source, volumeIconOverride: { _ in
            asked.increment()
            return TestImages.nsImage(color: .systemRed)
        })
        let volume = FileItem(url: URL(fileURLWithPath: "/Volumes/KINGSTON", isDirectory: true), kind: .volume, contentType: .volume)
        let icon = try #require(await service.icon(for: IconRequest(item: volume, pointSize: 32, scale: 1, appearance: .light)))
        #expect(asked.count == 1)
        let bitmap = NSBitmapImageRep(cgImage: icon.cgImage)
        let color = try #require(bitmap.colorAt(x: 16, y: 16)?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.8 && color.greenComponent < 0.5, "the autorun image, not the system icon")
        // Other items never ask.
        _ = await service.icon(for: IconRequest(item: FileItem(url: URL(fileURLWithPath: "/Applications/A.app"), kind: .package,
                                                               contentType: .applicationBundle), pointSize: 32, scale: 1, appearance: .light))
        #expect(asked.count == 1)
    }
}
