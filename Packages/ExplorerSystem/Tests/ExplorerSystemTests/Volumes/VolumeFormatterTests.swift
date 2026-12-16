import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-017: the Format sheet's defaults and the `diskutil` commands (argument capture).
@Suite(.timeLimit(.minutes(3)))
struct VolumeFormatterTests {
    static let gb: Int64 = 1_000_000_000

    static func target(_ capacity: Int64, removable: Bool, whole: Bool = false, isInternal: Bool = false, solidState: Bool = true,
                       protected: Bool = false) -> FormatTarget {
        FormatTarget(bsdName: whole ? "disk5" : "disk5s1", displayName: "KINGSTON", isWholeDisk: whole, capacity: capacity,
                     isRemovable: removable, isInternal: isInternal, isSolidState: solidState, isProtected: protected)
    }

    @Test func defaultFileSystemsBySizeAndKind() {
        #expect(VolumeFormatter.defaultFileSystem(for: Self.target(16 * Self.gb, removable: true)) == .fat32)
        #expect(VolumeFormatter.defaultFileSystem(for: Self.target(32 * Self.gb, removable: true)) == .fat32)
        #expect(VolumeFormatter.defaultFileSystem(for: Self.target(64 * Self.gb, removable: true)) == .exfat)
        #expect(VolumeFormatter.defaultFileSystem(for: Self.target(500 * Self.gb, removable: false)) == .apfs)
        #expect(VolumeFormatter.defaultFileSystem(for: Self.target(16 * Self.gb, removable: false, isInternal: true)) == .apfs)
    }

    @Test func fileSystemsInPopUpOrder() {
        #expect(LocalizationOverride.withLanguage("en") { FormatFileSystem.allCases.map(\.localizedTitle) } == [
            "APFS", "APFS (Case-sensitive)", "APFS (Encrypted)", "ExFAT", "MS-DOS (FAT32)", "Mac OS Extended (Journaled)",
            "Mac OS Extended (Case-sensitive, Journaled)",
        ])
        #expect(LocalizationOverride.withLanguage("de") { FormatFileSystem.apfsEncrypted.localizedTitle } == "APFS (verschlüsselt)")
        #expect(FormatFileSystem.allCases.map(\.personality) == [
            "APFS", "Case-sensitive APFS", "APFS", "ExFAT", "MS-DOS FAT32", "JHFS+", "Case-sensitive JHFS+",
        ])
        #expect(FormatFileSystem.allCases.filter(\.supportsAllocationUnitSize) == [.exfat, .fat32])
        #expect(LocalizationOverride.withLanguage("en") { PartitionScheme.allCases.map(\.localizedTitle) } == ["GUID Partition Map", "Master Boot Record"])
        #expect(LocalizationOverride.withLanguage("de") { PartitionScheme.guid.localizedTitle } == "GUID-Partitionstabelle")
    }

    @Test func allocationUnitSizesOnlyForFATAndExFAT() {
        #expect(VolumeFormatter.allocationUnitSizes(for: .apfs, capacity: 64 * Self.gb).isEmpty)
        #expect(VolumeFormatter.allocationUnitSizes(for: .hfsJournaled, capacity: 64 * Self.gb).isEmpty)
        #expect(VolumeFormatter.allocationUnitSizes(for: .fat32, capacity: 16 * Self.gb) == [512, 1024, 2048, 4096, 8192, 16384, 32768])
        let small = VolumeFormatter.allocationUnitSizes(for: .exfat, capacity: 8_000_000)
        #expect(small.last.map { Int64($0) * 16 <= 8_000_000 } == true)
        #expect(VolumeFormatter.allocationUnitSizes(for: .exfat, capacity: 64 * Self.gb).last == 33_554_432)
    }

    @Test func fullFormatIsNotOfferedOnSSDs() {
        #expect(!VolumeFormatter.allowsFullFormat(Self.target(64 * Self.gb, removable: true, solidState: true)))
        #expect(VolumeFormatter.allowsFullFormat(Self.target(1_000 * Self.gb, removable: false, solidState: false)))
    }

    @Test func labelsFollowTheTargetFileSystem() {
        #expect(VolumeFormatter.validatedLabel("test", fileSystem: .fat32) == .valid("TEST"))
        #expect(VolumeFormatter.validatedLabel("test", fileSystem: .exfat) == .valid("test"))
        #expect(VolumeFormatter.validatedLabel("TWELVE_CHARS", fileSystem: .fat32) == .tooLong)
        #expect(VolumeFormatter.validatedLabel("a:b", fileSystem: .hfsJournaled) == .invalidCharacters([":"]))
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.validatedLabel("  ", fileSystem: .apfs) } == .valid("Untitled"))
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.validatedLabel("", fileSystem: .apfs) } == .valid("Ohne Titel"))
    }

    @Test func volumeFormatCommand() throws {
        let formatter = VolumeFormatter(runner: DeviceScriptedRunner())
        let commands = try formatter.commands(for: FormatRequest(target: Self.target(64 * Self.gb, removable: true), fileSystem: .exfat, label: "TEST"))
        #expect(commands.map(\.arguments) == [["eraseVolume", "ExFAT", "TEST", "disk5s1"]])
        #expect(commands.first?.executable.path == "/usr/sbin/diskutil")
    }

    @Test func wholeDiskFormatWithScheme() throws {
        let formatter = VolumeFormatter(runner: DeviceScriptedRunner())
        let commands = try formatter.commands(for: FormatRequest(target: Self.target(16 * Self.gb, removable: true, whole: true), fileSystem: .fat32,
                                                                 label: "usbstick", scheme: .masterBootRecord))
        #expect(commands.map(\.arguments) == [["eraseDisk", "MS-DOS FAT32", "USBSTICK", "MBR", "disk5"]])
    }

    @Test func customAllocationUnitsFormatWithNewfs() throws {
        let formatter = VolumeFormatter(runner: DeviceScriptedRunner())
        let fat = try formatter.commands(for: FormatRequest(target: Self.target(16 * Self.gb, removable: true), fileSystem: .fat32, label: "CARD",
                                                            allocationUnitSize: 32_768))
        #expect(fat.map(\.arguments) == [["eraseVolume", "MS-DOS FAT32", "%noformat%", "disk5s1"], ["-F", "32", "-c", "64", "-v", "CARD", "/dev/rdisk5s1"],
                                         ["mount", "disk5s1"]])
        #expect(fat[1].executable.path == "/sbin/newfs_msdos")
        let exfat = try formatter.commands(for: FormatRequest(target: Self.target(64 * Self.gb, removable: true, whole: true), fileSystem: .exfat,
                                                              label: "DATA", allocationUnitSize: 131_072))
        #expect(exfat.map(\.arguments) == [["eraseDisk", "ExFAT", "%noformat%", "GPT", "disk5"], ["-b", "131072", "-v", "DATA", "/dev/rdisk5s1"],
                                           ["mount", "disk5s1"]])
        #expect(exfat[1].executable.path == "/sbin/newfs_exfat")
        let ignored = try formatter.commands(for: FormatRequest(target: Self.target(64 * Self.gb, removable: true), fileSystem: .apfs, label: "A",
                                                                allocationUnitSize: 4096))
        #expect(ignored.map(\.arguments) == [["eraseVolume", "APFS", "A", "disk5s1"]], "APFS has no allocation unit choice")
    }

    @Test func fullFormatOnRotationalDisks() throws {
        let formatter = VolumeFormatter(runner: DeviceScriptedRunner())
        let whole = try formatter.commands(for: FormatRequest(target: Self.target(1_000 * Self.gb, removable: false, whole: true, solidState: false),
                                                              fileSystem: .hfsJournaled, label: "Backup", quickFormat: false))
        #expect(whole.map(\.arguments) == [["secureErase", "0", "disk5"], ["eraseDisk", "JHFS+", "Backup", "GPT", "disk5"]])
        let volume = try formatter.commands(for: FormatRequest(target: Self.target(1_000 * Self.gb, removable: false, solidState: false),
                                                               fileSystem: .apfs, label: "Backup", quickFormat: false))
        #expect(volume.map(\.arguments) == [["eraseVolume", "APFS", "Backup", "disk5s1"], ["secureErase", "freespace", "0", "disk5s1"]])
        let ssd = try formatter.commands(for: FormatRequest(target: Self.target(1_000 * Self.gb, removable: false), fileSystem: .apfs, label: "SSD",
                                                            quickFormat: false))
        #expect(ssd.count == 1, "no full format on SSDs")
    }

    @Test func protectedAndInvalidRequestsAreRefused() {
        let formatter = VolumeFormatter(runner: DeviceScriptedRunner())
        #expect(throws: ExplorerError.self) {
            try formatter.commands(for: FormatRequest(target: Self.target(500 * Self.gb, removable: false, protected: true), fileSystem: .apfs, label: "X"))
        }
        #expect(throws: ExplorerError.self) {
            try formatter.commands(for: FormatRequest(target: Self.target(16 * Self.gb, removable: true), fileSystem: .fat32, label: "TWELVE_CHARS"))
        }
        #expect(throws: ExplorerError.self) {
            try formatter.commands(for: FormatRequest(target: Self.target(16 * Self.gb, removable: true), fileSystem: .apfsEncrypted, label: "X"))
        }
        let noDevice = FormatTarget(bsdName: "", displayName: "X", isWholeDisk: false, capacity: 1, isRemovable: true)
        #expect(throws: ExplorerError.self) { try formatter.commands(for: FormatRequest(target: noDevice, fileSystem: .exfat, label: "X")) }
    }

    @Test func theStartupVolumeIsProtected() {
        let startup = DeviceFixtures.record(.startup, name: "Macintosh HD", bsd: "disk3s5", capacity: VolumeCapacity(total: 500 * Self.gb, available: 1))
        let target = FormatTarget(volume: startup)
        #expect(target.isProtected)
        #expect(target.capacity == 500 * Self.gb)
        let usb = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", bsd: "disk4s1", removable: true)
        let usbTarget = FormatTarget(volume: usb, mediumType: .solidState)
        #expect(!usbTarget.isProtected)
        #expect(usbTarget.isRemovable)
        #expect(usbTarget.bsdName == "disk4s1")
        #expect(usbTarget.isSolidState)
        #expect(!FormatTarget(volume: usb, mediumType: .rotational).isSolidState)
        let disk = FormatTarget(disk: UnmountedDisk(bsdName: "disk8", mediaName: "Flash", mediaSize: 16 * Self.gb), isWholeDisk: true, isRemovable: true)
        #expect(disk.displayName == "Flash")
        #expect(disk.capacity == 16 * Self.gb)
        #expect(disk.isWholeDisk)
    }

    @Test func encryptedAPFSPassesThePasswordOnStandardInputOnly() async throws {
        let runner = DeviceScriptedRunner()
        let list = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Containers</key><array><dict>
        <key>ContainerReference</key><string>disk6</string>
        <key>PhysicalStores</key><array><dict><key>DeviceIdentifier</key><string>disk5s1</string></dict></array>
        <key>Volumes</key><array><dict><key>DeviceIdentifier</key><string>disk6s1</string><key>Name</key><string>SECRET</string>
        <key>APFSVolumeUUID</key><string>abc</string><key>Locked</key><false/><key>Encryption</key><false/></dict></array>
        </dict></array></dict></plist>
        """
        runner.on("diskutil", ["apfs", "list"], output: list)
        let formatter = VolumeFormatter(runner: runner)
        try await formatter.format(FormatRequest(target: Self.target(64 * Self.gb, removable: true), fileSystem: .apfsEncrypted, label: "SECRET",
                                                 password: DiskPassword("pa55word")))
        #expect(runner.requests.map(\.arguments) == [
            ["eraseVolume", "APFS", "SECRET", "disk5s1"], ["apfs", "list", "-plist"],
            ["apfs", "encryptVolume", "disk6s1", "-user", "disk", "-stdinpassphrase"],
        ])
        for request in runner.requests { #expect(!request.arguments.contains("pa55word")) }
        #expect(runner.requests.last?.standardInput == Data("pa55word".utf8))
    }

    @Test func internalDisksGoThroughTheHelper() async throws {
        let runner = DeviceScriptedRunner()
        let administrator = DeviceFakeAdministrator()
        let formatter = VolumeFormatter(runner: runner, administrator: administrator)
        try await formatter.format(FormatRequest(target: Self.target(500 * Self.gb, removable: false, isInternal: true), fileSystem: .apfs, label: "Work"))
        #expect(administrator.requests.map(\.arguments) == [["eraseVolume", "APFS", "Work", "disk5s1"]])
        #expect(runner.requests.isEmpty)
        await #expect(throws: ExplorerError.self) {
            try await VolumeFormatter(runner: runner).format(FormatRequest(target: Self.target(500 * Self.gb, removable: false, isInternal: true),
                                                                           fileSystem: .apfs, label: "Work"))
        }
    }

    @Test func progressAndFailures() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("diskutil", ["eraseVolume"], output: "Started erase on disk5s1\n[ / 0%..10%..20%..30%..\n")
        let formatter = VolumeFormatter(runner: runner)
        let progress = DeviceValueRecorder<Double?>()
        try await formatter.format(FormatRequest(target: Self.target(64 * Self.gb, removable: true), fileSystem: .exfat, label: "X")) { progress.append($0) }
        #expect(progress.values == [0.3, 1])
        runner.on("diskutil", ["eraseVolume"], output: "", error: "Error: -69888: Couldn't unmount disk", status: 1)
        do {
            try await formatter.format(FormatRequest(target: Self.target(64 * Self.gb, removable: true), fileSystem: .exfat, label: "X"))
            Issue.record("the erase fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .processFailed(exitStatus: 1))
            #expect(error.underlyingDescription == "Error: -69888: Couldn't unmount disk")
        }
        #expect(VolumeFormatter.progress(inDiskutilOutput: "[ | 0%..10%..20%..") == 0.2)
        #expect(VolumeFormatter.progress(inDiskutilOutput: "100%") == 1)
        #expect(VolumeFormatter.progress(inDiskutilOutput: "no percentage") == nil)
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.sheetTitle("KINGSTON") } == "Format “KINGSTON”")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.sheetTitle("KINGSTON") } == "„KINGSTON“ formatieren")
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.eraseWarning("KINGSTON") } == "Formatting will erase all data on “KINGSTON”.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.eraseWarning("KINGSTON") } == "Beim Formatieren werden alle Daten auf „KINGSTON“ gelöscht.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.eraseButtonTitle } == "Erase")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.eraseButtonTitle } == "Löschen")
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.completeMessage } == "Format complete.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.completeMessage } == "Formatieren abgeschlossen.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.startupDiskMessage } == "You can’t format the startup disk.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.startupDiskMessage } == "Das Startvolume kann nicht formatiert werden.")
        #expect(LocalizationOverride.withLanguage("en") { VolumeFormatter.fullFormatSSDTooltip } == "A full format isn’t useful on solid-state drives.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.fullFormatSSDTooltip } == "Ein vollständiges Formatieren ist auf SSDs nicht sinnvoll.")
        #expect(LocalizationOverride.withLanguage("de") { VolumeFormatter.defaultAllocationSizeTitle } == "Standardgröße der Zuordnungseinheit")
    }
}
