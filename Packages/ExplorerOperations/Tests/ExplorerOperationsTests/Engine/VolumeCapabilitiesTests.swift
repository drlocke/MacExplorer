import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Rename capabilities per volume and the publishing methods they select (OPS-G006).
@Suite(.timeLimit(.minutes(3)))
struct VolumeCapabilitiesTests {
    // MARK: Capabilities (OPS-G006)

    @Test(.enabled(if: DiskImage.isSupported), arguments: DiskImage.FileSystem.allCases)
    func capabilitiesPerFileSystem(_ fileSystem: DiskImage.FileSystem) async throws {
        let image = try await DiskImage.make(fileSystem)
        let capability = try VolumeCapabilities().capability(for: image.mountPoint)
        #expect(capability.fileSystemType == fileSystem.typeName)
        #expect(capability.name == fileSystem.volumeName)
        #expect(capability.uuid != nil)
        switch fileSystem {
        case .apfs, .caseSensitiveAPFS:
            #expect(capability.supportsSwapRenaming && capability.supportsExclusiveRenaming)
            #expect(capability.supportsCloning)
            #expect(capability.isCaseSensitive == (fileSystem == .caseSensitiveAPFS))
            #expect(capability.storesExtendedAttributesNatively)
        case .hfs:
            #expect(!capability.supportsSwapRenaming && capability.supportsExclusiveRenaming, "HFS+: exclusive only")
            #expect(!capability.supportsCloning)
            #expect(capability.storesExtendedAttributesNatively)
        case .exfat, .fat32:
            #expect(!capability.supportsSwapRenaming && !capability.supportsExclusiveRenaming, "FAT and exFAT: neither")
            #expect(!capability.storesExtendedAttributesNatively)
            #expect(capability.hasCoarseTimestamps)
            #expect(!capability.supportsPersistentIDs || fileSystem == .exfat)
        }
        if fileSystem == .fat32 { #expect(capability.maximumFileSize == 4 * 1024 * 1024 * 1024 - 1) }
        #expect(capability.needsFinalFlush, "disk images are ejectable")
        #expect(capability.maximumNameLength == 255)
    }

    @Test func theTemporaryFolderIsInternalAPFS() throws {
        let directory = try TemporaryDirectory()
        let volumes = VolumeCapabilities()
        let capability = try volumes.capability(for: directory.url)
        #expect(capability.fileSystemType == "apfs")
        #expect(capability.supportsCloning && capability.supportsSwapRenaming && capability.supportsExclusiveRenaming)
        #expect(!capability.needsFinalFlush)
        #expect(volumes.cachedCapability(device: capability.device) == capability)
        #expect(volumes.isMounted(capability))
        // A path that does not exist yet reports its nearest existing ancestor's volume.
        #expect(try volumes.capability(for: directory.url("a/b/c.txt")).device == capability.device)
        volumes.invalidate(device: capability.device)
        #expect(volumes.cachedCapability(device: capability.device) == nil)
        let rules = capability.nameRules(windowsRulesEverywhere: false)
        #expect(rules.family == .mac)
        #expect(capability.nameRules(windowsRulesEverywhere: true).family != .mac)
        #expect(capability.volumeInfo.fileSystemType == "apfs")
        #expect(capability.classifierState(isPresent: true) == ErrorClassifier.VolumeState.local)
    }

    @Test func networkAndCoarseVolumes() {
        let smb = VolumeCapability(mountPoint: "/Volumes/Share", device: 9, name: "Share", fileSystemType: "smbfs")
        #expect(smb.isNetwork && smb.needsFinalFlush)
        #expect(smb.classifierState(isPresent: true).isNetwork)
        #expect(smb.volumeInfo.volumeClass == .network)
        let fat = VolumeCapability(mountPoint: "/Volumes/USB", device: 10, name: "USB", fileSystemType: "msdos", isRemovable: true)
        #expect(fat.hasCoarseTimestamps && fat.needsFinalFlush && !fat.storesExtendedAttributesNatively)
        #expect(fat.classifierState(isPresent: false) == ErrorClassifier.VolumeState(isPresent: false, isRemovableOrOptical: true))
    }

    @Test(.enabled(if: DiskImage.isSupported)) func swapIsNeverAttemptedOnFAT() async throws {
        let image = try await DiskImage.make(.fat32)
        try image.file("x.txt", "old")
        let harness = try EngineHarness()
        try harness.file("A/x.txt", "new content")
        harness.interaction.resolveAll(.replace)
        harness.hooks.clearEvents()
        _ = try await harness.run(TransferJob(mode: .copy, sources: [harness.url("A/x.txt")], destination: image.mountPoint, services: harness.services))
        #expect(harness.hooks.events(of: .renameSwap).isEmpty, "RENAME_SWAP overwrites on msdos: never used")
        #expect(harness.hooks.events(of: .renameExclusive).isEmpty)
        #expect(try String(contentsOf: image.url("x.txt"), encoding: .utf8) == "new content")
        #expect(harness.contents("Trash/x.txt") == "old")
        let names = try FileManager.default.contentsOfDirectory(atPath: image.mountPoint.path).filter { TemporaryNames.isTemporaryName($0) }
        #expect(names.isEmpty)
    }

    @Test func renameSwapRefusesVolumesWithoutTheCapability() throws {
        let posix = EnginePOSIX(hooks: nil)
        let capability = VolumeCapability(mountPoint: "/", device: 1, name: "FAT", fileSystemType: "msdos")
        #expect(throws: EngineIOError.self) { try posix.renameSwap(AT_FDCWD, "a", "b", capability: capability) }
    }
}
