import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Eject for Windows: removing Finder's helper files from FAT and exFAT drives (DEVICES-G12).
@Suite(.timeLimit(.minutes(3)))
struct CleanVolumeJobTests {
    // MARK: Eject for Windows (DEVICES-G12)

    @Test(.enabled(if: DiskImage.isSupported)) func cleaningAFATDriveRemovesMacHelperFiles() async throws {
        let image = try await DiskImage.make(.fat32)
        let root = image.mountPoint
        let manager = FileManager.default
        try image.file("docs/a.txt", "a")
        try image.file("docs/.DS_Store", "store")
        try image.file(".DS_Store", "store")
        try Data([0x00, 0x05, 0x16, 0x07] + [UInt8](repeating: 0, count: 60)).write(to: image.url("docs/._a.txt"))
        for folder in [".fseventsd", ".TemporaryItems", ".Trashes/\(getuid())"] {
            try manager.createDirectory(at: image.url(folder), withIntermediateDirectories: true)
        }
        // macOS may refuse to let users create the Spotlight folder; removed when present.
        try? manager.createDirectory(at: image.url(".Spotlight-V100"), withIntermediateDirectories: true)
        try image.file(".fseventsd/log", "l")
        let harness = try EngineHarness()
        #expect(CleanVolumeJob.isAvailable(for: try harness.services.volumes.capability(for: root)))
        _ = try await harness.run(CleanVolumeJob(volume: root, preventsIndexing: true, services: harness.services))
        let names = try manager.contentsOfDirectory(atPath: root.path)
        for gone in [".fseventsd", ".Spotlight-V100", ".TemporaryItems", ".Trashes", ".DS_Store"] {
            #expect(!names.contains(gone), "\(gone) is removed")
        }
        #expect(names.contains(".metadata_never_index"))
        let docs = try manager.contentsOfDirectory(atPath: image.url("docs").path).sorted()
        #expect(docs == ["a.txt"])
        let text = texts { (CleanVolumeJob.confirmationMessage(volumeName: "KINGSTON"), CleanVolumeJob.resultMessage(volumeName: "KINGSTON")) }
        #expect(text.en.0 == "Finder tags and other Mac-only information on files on “KINGSTON” will be removed.")
        #expect(text.de.0 == "Finder-Tags und andere nur für den Mac bestimmte Informationen zu Dateien auf „KINGSTON“ werden entfernt.")
        #expect(text.en.1 == "“KINGSTON” was cleaned and can be removed safely.")
        #expect(texts { CleanVolumeJob.confirmButtonTitle }.en == "Clean and Eject")
    }

    @Test func onlyRealAppleDoubleFilesCount() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("._real", data: Data([0x00, 0x05, 0x16, 0x07, 0, 0, 0, 0]))
        try directory.createFile("._fake", contents: "not an AppleDouble file")
        let fd = open(directory.url.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        defer { close(fd) }
        #expect(CleanVolumeWorker.isAppleDouble(fd, "._real"))
        #expect(!CleanVolumeWorker.isAppleDouble(fd, "._fake"))
        #expect(!CleanVolumeWorker.isAppleDouble(fd, "._missing"))
    }

    @Test func cleaningIsOnlyOfferedForFATAndExFAT() async throws {
        let apfs = VolumeCapability(mountPoint: "/", device: 1, name: "HD", fileSystemType: "apfs")
        #expect(!CleanVolumeJob.isAvailable(for: apfs))
        #expect(CleanVolumeJob.isAvailable(for: VolumeCapability(mountPoint: "/", device: 1, name: "X", fileSystemType: "exfat")))
        let harness = try EngineHarness()
        await #expect(throws: (any Error).self) { try await harness.run(CleanVolumeJob(volume: harness.root, services: harness.services)) }
    }
}
