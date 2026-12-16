import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-003, DEV-005, DEV-006, DEV-016, DEV-027, DEV-171, PANE-007, PANE-153, VIEWS-G260,
/// VIEWS-G264: the volume list with fake mount tables, DiskArbitration and resource values.
@Suite(.timeLimit(.minutes(3)))
struct VolumeServiceTests {
    struct Harness {
        let table: DeviceFakeMountTable
        let arbitration: DeviceFakeDiskArbitration
        let reader: DeviceFakeResourceReader
        let rootProbe: DeviceFakeRootProbe
        let runner: DeviceScriptedRunner
        let administrator: DeviceFakeAdministrator
        let service: VolumeService

        init(mounts: [MountEntry] = VolumeServiceTests.standardMounts, disks: [DiskDescription] = VolumeServiceTests.standardDisks,
             resources: [String: VolumeResourceValues] = VolumeServiceTests.standardResources, dcim: Set<String> = [],
             administrator: Bool = true, localTimeout: Duration = .seconds(3), networkTimeout: Duration = .seconds(5),
             localRetryTimeout: Duration = .seconds(30), mediumTypes: [String: MediumType] = [:]) {
            table = DeviceFakeMountTable(mounts)
            arbitration = DeviceFakeDiskArbitration(disks)
            reader = DeviceFakeResourceReader(resources)
            rootProbe = DeviceFakeRootProbe(dcimRoots: dcim)
            runner = DeviceScriptedRunner()
            self.administrator = DeviceFakeAdministrator()
            service = VolumeService(dependencies: .init(
                mountTable: table, diskArbitration: arbitration, resourceReader: reader,
                mediaProbe: DeviceFakeMediaProbe(mediumTypes: mediumTypes,
                                                 physicalWholeDisks: ["disk3s5": "disk0", "disk3s1": "disk0", "disk16s1": "disk15"]),
                rootProbe: rootProbe, processRunner: runner, administrator: administrator ? self.administrator : nil,
                localReadTimeout: localTimeout, networkReadTimeout: networkTimeout, localRetryTimeout: localRetryTimeout
            ))
        }
    }

    static let alphaMount = DeviceFixtures.usbMount(name: "Alpha", bsd: "disk5s1", type: "msdos")
    static let standardMounts: [MountEntry] = [
        DeviceFixtures.startupMount, DeviceFixtures.dataMount, DeviceFixtures.vmMount, DeviceFixtures.devMount, DeviceFixtures.autoHome,
        DeviceFixtures.usbMount(), alphaMount, DeviceFixtures.smbMount(),
        MountEntry(mountPoint: "/Volumes/.timemachine/nas/2026-09-01/Macintosh HD", mountedFrom: "/dev/disk9s2", fileSystemType: "apfs",
                   flags: [.local, .readOnly]),
    ]
    static let standardDisks: [DiskDescription] = [
        DeviceFixtures.startupDisk, DeviceFixtures.dataDisk, DeviceFixtures.usbDisk(),
        DeviceFixtures.usbDisk(bsd: "disk5s1", name: "Alpha", kind: "msdos"),
    ]
    static let standardResources: [String: VolumeResourceValues] = [
        "/": DeviceFixtures.resources(name: "Macintosh HD", format: "APFS", uuid: "SYSTEM", isInternal: true, root: true),
        "/System/Volumes/Data": DeviceFixtures.resources(name: "Macintosh HD - Data", uuid: "DATA", isInternal: true, encrypted: true),
        "/Volumes/KINGSTON": DeviceFixtures.resources(name: "KINGSTON", format: "ExFAT", uuid: "KINGSTON-UUID", removable: true, ejectable: true),
        "/Volumes/Alpha": DeviceFixtures.resources(name: "Alpha", format: "MS-DOS (FAT32)", uuid: "ALPHA-UUID", removable: true, ejectable: true),
        "/Volumes/Photos": DeviceFixtures.resources(name: "Photos", format: "SMB", local: false, remount: URL(string: "smb://alex@nas.local/Photos")),
    ]

    // MARK: APFS quota and reserve (PANE-150, DEV-023)

    @Test func apfsQuotaAndReserveOfAVolume() async {
        let harness = Harness()
        harness.runner.on("diskutil", ["apfs", "list"], output: VolumeEncryptionServiceTests.apfsList)
        let limited = DeviceFixtures.record(.externalDisk, name: "APFSX", mountPoint: "/Volumes/APFSX", uuid: "8d0b723c-09cb-4855-a2f5-b79ccd8c3cb6")
        let info = await harness.service.apfsVolumeInfo(of: limited)
        #expect(info?.quotaBytes == 5_000_000_000 && info?.reserveBytes == 1_000_000_000)
        #expect(info?.containerBSDName == "disk13")
        // Matched by BSD name when the UUID is unknown; no quota or reserve reads as nil.
        let data = DeviceFixtures.record(.internalDisk, name: "Macintosh HD - Data", mountPoint: "/System/Volumes/Data", bsd: "disk3s1")
        let unlimited = await harness.service.apfsVolumeInfo(of: data)
        #expect(unlimited?.name == "Macintosh HD - Data")
        #expect(unlimited?.quotaBytes == nil && unlimited?.reserveBytes == nil)
        // Other file systems are never looked up.
        let requests = harness.runner.requests.count
        #expect(await harness.service.apfsVolumeInfo(of: DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat")) == nil)
        #expect(harness.runner.requests.count == requests)
    }

    // MARK: Listing (DEV-006, PANE-007)

    @Test func listsTheStartupVolumeFirstThenByName() async {
        let harness = Harness()
        let list = await harness.service.volumes()
        #expect(list.volumes.map(\.mountPoint.path) == ["/", "/Volumes/Alpha", "/Volumes/KINGSTON", "/Volumes/Photos"])
        #expect(list.startupVolume?.uuid == "DATA", "the system/data pair appears once, as “/” with the Data volume's UUID")
        #expect(list.localVolumes.count == 3)
        #expect(list.networkVolumes.map(\.mountPoint.path) == ["/Volumes/Photos"])
        #expect(list.topLevelVolumes.map(\.mountPoint.path) == ["/Volumes/Alpha", "/Volumes/KINGSTON", "/Volumes/Photos"])
        #expect(list.unmountedDisks.isEmpty, "view.hideEmptyDrives is on by default")
        #expect(!list.volumes.contains { $0.mountPoint.path.hasPrefix("/System/Volumes") })
        #expect(!list.volumes.contains { $0.mountPoint.path.contains(".timemachine") })
    }

    @Test func showAllVolumesListsHiddenVolumesButNeverAutomounterOrDeviceMounts() async {
        let list = await Harness().service.volumes(options: VolumeListingOptions(showsAllVolumes: true))
        let paths = Set(list.volumes.map(\.mountPoint.path))
        #expect(paths.contains("/System/Volumes/Data"))
        #expect(paths.contains("/System/Volumes/VM"))
        #expect(paths.contains("/Volumes/.timemachine/nas/2026-09-01/Macintosh HD"))
        #expect(!paths.contains("/dev"))
        #expect(!paths.contains("/System/Volumes/Data/home"))
    }

    @Test func listingOptionsFollowTheSettings() {
        var settings = AppSettings()
        #expect(VolumeListingOptions(settings: settings) == VolumeListingOptions(showsAllVolumes: false, hidesEmptyDrives: true))
        settings.navigation.thisMacShowAllVolumes = true
        settings.view.hideEmptyDrives = false
        #expect(VolumeListingOptions(settings: settings) == VolumeListingOptions(showsAllVolumes: true, hidesEmptyDrives: false))
    }

    // MARK: No-wake-up policy (VIEWS-G260, VIEWS-G264)

    @Test func resourceValuesAreReadOncePerMountInstance() async throws {
        let harness = Harness()
        _ = await harness.service.volumes()
        try await eventually { harness.reader.readPaths.contains("/Volumes/Photos") }
        let reads = harness.reader.readPaths.count
        let dcimChecks = harness.rootProbe.dcimCheckCount
        for _ in 0..<5 { _ = await harness.service.volumes() }
        #expect(harness.reader.readPaths.count == reads, "an idle volume receives no calls after the initial load")
        #expect(harness.rootProbe.dcimCheckCount == dcimChecks)
        #expect(harness.table.statisticsCallCount == 0, "listing never calls statfs with waiting")
    }

    @Test func dcimIsProbedOnlyForRemovableAndExternalVolumes() async {
        let harness = Harness(dcim: ["/Volumes/KINGSTON"])
        let list = await harness.service.volumes()
        #expect(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/KINGSTON"))?.hasDCIMFolder == true)
        #expect(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/Alpha"))?.hasDCIMFolder == false)
        #expect(list.startupVolume?.hasDCIMFolder == false)
        #expect(harness.rootProbe.dcimCheckCount == 2, "never for the startup volume and never on network shares")
    }

    @Test func aSpinningDiskIsNotWokenForTheDCIMProbe() async {
        let harness = Harness(dcim: ["/Volumes/KINGSTON"], mediumTypes: ["disk4s1": .rotational])
        let list = await harness.service.volumes()
        #expect(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/KINGSTON"))?.hasDCIMFolder == false)
        #expect(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/KINGSTON"))?.volumeClass == .localSlow)
        #expect(harness.rootProbe.dcimCheckCount == 1, "only the flash stick “Alpha” is probed")
    }

    @Test func concurrentListingsReadEachMountOnce() async {
        let harness = Harness()
        harness.reader.setDelay(0.2)
        async let first = harness.service.volumes()
        async let second = harness.service.volumes()
        let (a, b) = await (first, second)
        #expect(a.volumes.map(\.id) == b.volumes.map(\.id))
        #expect(harness.reader.readPaths.filter { $0 == "/Volumes/KINGSTON" }.count == 1)
        #expect(harness.reader.readPaths.filter { $0 == "/" }.count == 1)
    }

    @Test func aRemountReadsTheVolumeAgain() async {
        let harness = Harness()
        _ = await harness.service.volumes()
        let before = harness.reader.readPaths.filter { $0 == "/Volumes/KINGSTON" }.count
        var remounted = DeviceFixtures.usbMount()
        remounted.fileSystemID = [77, 78]
        harness.table.set(Self.standardMounts.map { $0.mountPoint == "/Volumes/KINGSTON" ? remounted : $0 })
        _ = await harness.service.volumes()
        #expect(harness.reader.readPaths.filter { $0 == "/Volumes/KINGSTON" }.count == before + 1)
    }

    @Test func invalidateForcesAFreshRead() async {
        let harness = Harness()
        _ = await harness.service.volumes()
        let before = harness.reader.readPaths.filter { $0 == "/Volumes/Alpha" }.count
        await harness.service.invalidate(mountPoint: URL(fileURLWithPath: "/Volumes/Alpha/"))
        _ = await harness.service.volumes()
        #expect(harness.reader.readPaths.filter { $0 == "/Volumes/Alpha" }.count == before + 1)
        await harness.service.invalidateAll()
        _ = await harness.service.volumes()
        #expect(harness.reader.readPaths.filter { $0 == "/Volumes/Alpha" }.count == before + 2)
    }

    @Test func mountTableCapacityIsRefreshedWithoutIO() async throws {
        let harness = Harness()
        _ = await harness.service.volumes()
        try await eventually { harness.reader.readPaths.contains("/Volumes/Photos") }
        harness.table.set(Self.standardMounts.map {
            $0.mountPoint == "/Volumes/KINGSTON" ? DeviceFixtures.usbMount(available: 100) : $0
        })
        let reads = harness.reader.readPaths.count
        let list = await harness.service.volumes()
        let capacity = try #require(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/KINGSTON"))?.capacity)
        #expect(capacity.available == Int64(100 * 4096))
        #expect(capacity.total == Int64(1_000_000 * 4096))
        #expect(harness.reader.readPaths.count == reads, "\(harness.reader.readPaths)")
    }

    @Test func networkVolumesAreListedWithoutTouchingTheServer() async throws {
        let harness = Harness(mounts: [DeviceFixtures.smbMount()], disks: [], networkTimeout: .seconds(30))
        // The server's resource read is held until the list is back: a slow server never
        // blocks the list (no wall-clock bound, which a loaded parallel run would break).
        harness.reader.holdReads()
        defer { harness.reader.releaseReads() }
        let changes = DeviceStreamCollector(harness.service.changes())
        let list = await harness.service.volumes()
        harness.reader.releaseReads()
        let first = try #require(list.volumes.first)
        #expect(first.isNetworkVolume)
        #expect(first.name.isEmpty, "details arrive in the background")
        #expect(first.remountURL == URL(string: "smb://alex@nas.local/Photos"))
        try await eventually(timeout: .seconds(20)) { !changes.elements.isEmpty }
        let completed = await harness.service.volumes()
        #expect(completed.volumes.first?.name == "Photos")
    }

    @Test func aHangingServerTimesOutAndIsNotRetriedForTheSameMount() async throws {
        let harness = Harness(mounts: [DeviceFixtures.smbMount()], disks: [], networkTimeout: .milliseconds(100))
        harness.reader.setDelay(1)
        _ = await harness.service.volumes()
        try await Task.sleep(for: .milliseconds(300))
        let list = await harness.service.volumes()
        #expect(list.volumes.first?.name.isEmpty == true)
        #expect(harness.reader.readPaths.filter { $0 == "/Volumes/Photos" }.count == 1, "one call in flight per volume, no retry storm")
    }

    @Test func aSlowLocalVolumeFallsBackToTheMountTableAndCompletesLater() async throws {
        let harness = Harness(mounts: [DeviceFixtures.usbMount()], disks: [DeviceFixtures.usbDisk()], localTimeout: .milliseconds(100))
        // The read is held until the list is back: listed after the 100 ms limit, while the
        // read still runs (no wall-clock bound, which a loaded parallel run would break).
        harness.reader.holdReads()
        defer { harness.reader.releaseReads() }
        let changes = DeviceStreamCollector(harness.service.changes())
        let list = await harness.service.volumes()
        harness.reader.releaseReads()
        #expect(list.volumes.first?.name == "KINGSTON", "the mount-point name")
        #expect(list.volumes.first?.uuid == nil)
        try await eventually(timeout: .seconds(20)) { !changes.elements.isEmpty }
        let completed = await harness.service.volumes()
        #expect(completed.volumes.first?.uuid == "KINGSTON-UUID")
        #expect(completed.volumes.first?.kind == .usbDrive)
    }

    // MARK: Lookups

    @Test func volumeContainingAPath() async {
        let service = Harness().service
        #expect(await service.volume(containing: URL(fileURLWithPath: "/Users/alex/Documents/x.txt"))?.isStartupVolume == true)
        #expect(await service.volume(containing: URL(fileURLWithPath: "/Volumes/KINGSTON/DCIM/a.jpg"))?.name == "KINGSTON")
        #expect(await service.volume(containing: URL(fileURLWithPath: "/Volumes/KINGSTONX/a"))?.isStartupVolume == true)
        #expect(await service.volume(containing: URL(fileURLWithPath: "/System/Volumes/Data/Users/alex"))?.mountPoint.path == "/System/Volumes/Data")
        #expect(await service.volume(containing: URL(fileURLWithPath: "/System/Volumes/Data/home/alex"))?.mountPoint.path == "/System/Volumes/Data",
                "automounter trigger points are never a volume")
        #expect(await service.volume(mountedAt: URL(fileURLWithPath: "/Volumes/Alpha/"))?.name == "Alpha")
        #expect(await service.volume(mountedAt: URL(fileURLWithPath: "/Volumes/None")) == nil)
        #expect(await service.startupVolume()?.isStartupVolume == true)
    }

    @Test func listLookups() async {
        let list = await Harness().service.volumes()
        #expect(list.volume(containing: URL(fileURLWithPath: "/Volumes/Photos/2026/a.jpg"))?.isNetworkVolume == true)
        #expect(list.volume(containing: URL(fileURLWithPath: "/Applications"))?.isStartupVolume == true)
        #expect(list.volume(id: VolumeID(rawValue: "ALPHA-UUID"))?.name == "Alpha")
        #expect(list.mountedShares == [NetworkPathParser.MountedShare(mountPoint: URL(fileURLWithPath: "/Volumes/Photos", isDirectory: true),
                                                                      remountURL: URL(string: "smb://alex@nas.local/Photos")!)])
        let snapshot = list.snapshot(homeDirectory: "/Users/alex")
        #expect(snapshot.volumes.count == 4)
        #expect(snapshot.volumes.first?.rootPath == "/")
        #expect(snapshot.volumes.first?.name == "Macintosh HD")
    }

    // MARK: Empty drives (DEV-005, DEV-011)

    @Test func emptyDrivesAppearOnlyWhenNotHidden() async {
        let image = [
            DiskDescription(bsdName: "disk20", wholeDiskBSDName: "disk20", isWholeDisk: true, deviceProtocol: "Virtual Interface",
                            deviceModel: "Disk Image", mediaContent: "FDisk_partition_scheme"),
            DiskDescription(bsdName: "disk20s1", wholeDiskBSDName: "disk20", deviceProtocol: "Virtual Interface", deviceModel: "Disk Image",
                            mediaContent: "DOS_FAT_32", volumeKind: "msdos", volumeName: "NOMOUNT", isMountable: true),
        ]
        let harness = Harness(disks: Self.standardDisks + image)
        #expect(await harness.service.volumes().unmountedDisks.isEmpty)
        let list = await harness.service.volumes(options: VolumeListingOptions(hidesEmptyDrives: false))
        #expect(list.unmountedDisks.map(\.bsdName) == ["disk20s1"])
        #expect(list.unmountedDisks.first?.isMountable == true)
        #expect(await harness.service.unmountedDisks().map(\.bsdName) == ["disk20s1"])
        let mounted = try? await harness.service.mount(list.unmountedDisks[0])
        #expect(mounted == URL(fileURLWithPath: "/Volumes/disk20s1"))
        #expect(harness.arbitration.recordedCalls.contains(.mount("disk20s1")))
    }

    @Test func mountFailuresAreMappedForTheAlert() async {
        let harness = Harness()
        harness.arbitration.fail("mount:disk21s1", with: DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0002), statusString: "busy"))
        await #expect(throws: ExplorerError.self) { _ = try await harness.service.mount(UnmountedDisk(bsdName: "disk21s1", isMountable: true)) }
        do {
            _ = try await harness.service.mount(UnmountedDisk(bsdName: "disk21s1", isMountable: true))
        } catch let error as ExplorerError {
            #expect(error.kind == .fileInUse)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    // MARK: Rename (DEV-016)

    @Test func fatNamesAreStoredInUpperCase() async throws {
        let harness = Harness()
        let list = await harness.service.volumes()
        let alpha = try #require(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/Alpha")))
        #expect(harness.service.validateName("usbstick", for: alpha) == .valid("USBSTICK"))
        let changes = DeviceStreamCollector(harness.service.changes())
        let written = try await harness.service.rename(alpha, to: "usbstick")
        #expect(written == "USBSTICK")
        #expect(harness.reader.renameCalls.map(\.1) == ["USBSTICK"])
        try await eventually { !changes.elements.isEmpty }
    }

    @Test func nameValidationPerFileSystem() {
        let service = Harness().service
        let fat = DeviceFixtures.record(.usbDrive, name: "FAT", type: "msdos")
        #expect(service.validateName("ABCDEFGHIJKL", for: fat) == .tooLong)
        #expect(service.validateName("A:B", for: fat) == .invalidCharacters([":"]))
        #expect(service.validateName("  ", for: fat) == .empty)
        let hfs = DeviceFixtures.record(.externalDisk, name: "H", type: "hfs")
        #expect(service.validateName("a:b", for: hfs) == .invalidCharacters([":"]))
        let apfs = DeviceFixtures.record(.externalDisk, name: "A", type: "apfs")
        let long = String(repeating: "é", count: 127) + "x"
        #expect(long.utf8.count == 255)
        #expect(service.validateName(long, for: apfs) == .valid(long), "APFS accepts 255 UTF-8 bytes")
        #expect(service.validateName(long + "y", for: apfs) == .tooLong)
        let share = DeviceFixtures.record(.network, name: "S", type: "smbfs", local: false)
        #expect(service.validateName("New", for: share) == .cannotRename)
        let readOnly = DeviceFixtures.record(.externalDisk, name: "R", type: "apfs", readOnly: true)
        #expect(service.validateName("New", for: readOnly) == .cannotRename)
        let dvd = DeviceFixtures.record(.optical, name: "D", type: "udf")
        #expect(service.validateName("New", for: dvd) == .cannotRename)
        #expect(LocalizationOverride.withLanguage("en") { NameValidator.VolumeNameValidation.tooLong.localizedDescription }
            == "The name is too long for this volume.")
        #expect(LocalizationOverride.withLanguage("de") { NameValidator.VolumeNameValidation.tooLong.localizedDescription }
            == "Der Name ist zu lang für dieses Volume.")
    }

    @Test func renameErrors() async throws {
        let service = Harness().service
        let fat = DeviceFixtures.record(.usbDrive, name: "FAT", type: "msdos", bsd: "disk5s1")
        await #expect(throws: ExplorerError.self) { _ = try await service.rename(fat, to: "TWELVE_CHARS") }
        do {
            _ = try await service.rename(fat, to: "TWELVE_CHARS")
        } catch let error as ExplorerError {
            #expect(error.kind == .nameTooLong)
        }
        do {
            _ = try await service.rename(DeviceFixtures.record(.network, name: "S", type: "smbfs", local: false), to: "New")
            Issue.record("network volumes cannot be renamed")
        } catch let error as ExplorerError {
            #expect(error.kind == .unsupported)
        }
        do {
            _ = try await service.rename(fat, to: "A*B")
            Issue.record("invalid characters")
        } catch let error as ExplorerError {
            #expect(error.kind == .invalidName)
        }
        #expect(try await service.rename(fat, to: "fat") == "FAT", "an unchanged name writes nothing")
    }

    @Test func renameFallsBackToDiskArbitrationThenDiskutil() async throws {
        let harness = Harness()
        harness.reader.setRenameFails(true)
        let volume = DeviceFixtures.record(.usbDrive, name: "OLD", type: "exfat", bsd: "disk4s1")
        #expect(try await harness.service.rename(volume, to: "New") == "New")
        #expect(harness.arbitration.recordedCalls.contains(.rename("disk4s1", "New")))
        #expect(harness.runner.requests.isEmpty)
        harness.arbitration.fail("rename:disk4s1", with: DiskArbitrationFailure(status: 1))
        #expect(try await harness.service.rename(volume, to: "Newer") == "Newer")
        let diskutil = try #require(harness.runner.requests(for: "diskutil").last)
        #expect(diskutil.arguments == ["rename", "disk4s1", "Newer"])
        #expect(diskutil.executable.path == "/usr/sbin/diskutil")
    }

    @Test func renamingTheStartupVolumeUsesTheHelper() async throws {
        let harness = Harness()
        let startup = DeviceFixtures.record(.startup, name: "Macintosh HD", bsd: "disk3s5")
        #expect(try await harness.service.rename(startup, to: "Mac") == "Mac")
        #expect(harness.administrator.requests.map(\.arguments) == [["rename", "disk3s5", "Mac"]])
        #expect(harness.reader.renameCalls.isEmpty)
        let unprivileged = Harness(administrator: false)
        await #expect(throws: ExplorerError.self) { _ = try await unprivileged.service.rename(startup, to: "Mac") }
    }

    // MARK: Ownership (DEV-171)

    @Test func ignoreOwnershipGoesThroughTheHelper() async throws {
        let harness = Harness()
        let hfs = DeviceFixtures.record(.externalDisk, name: "Backup", type: "hfs", flags: [.local, .ignoreOwnership])
        #expect(harness.service.ignoresOwnership(hfs))
        #expect(!harness.service.ignoresOwnership(DeviceFixtures.record(.externalDisk, name: "B", type: "hfs")))
        try await harness.service.setIgnoresOwnership(false, on: hfs)
        try await harness.service.setIgnoresOwnership(true, on: hfs)
        #expect(harness.administrator.requests.map(\.arguments) == [["enableOwnership", "/Volumes/Backup"], ["disableOwnership", "/Volumes/Backup"]])
        await #expect(throws: ExplorerError.self) {
            try await harness.service.setIgnoresOwnership(true, on: DeviceFixtures.record(.startup, name: "Macintosh HD"))
        }
        await #expect(throws: ExplorerError.self) {
            try await Harness(administrator: false).service.setIgnoresOwnership(true, on: hfs)
        }
    }

    // MARK: Spotlight (DEV-018)

    @Test func indexingStatusFromMdutil() async {
        let harness = Harness()
        harness.runner.on("mdutil", ["-s"], output: "/Volumes/KINGSTON:\n\tIndexing enabled. \n")
        let volume = DeviceFixtures.record(.usbDrive, name: "KINGSTON")
        #expect(await harness.service.indexingStatus(of: volume) == .enabled)
        #expect(harness.runner.requests(for: "mdutil").first?.arguments == ["-s", "/Volumes/KINGSTON"])
        #expect(SpotlightIndexingStatus(mdutilOutput: "/:\n\tIndexing disabled.") == .disabled)
        #expect(SpotlightIndexingStatus(mdutilOutput: "/Volumes/X:\n\tError: unknown indexing state.") == .unavailable)
        #expect(SpotlightIndexingStatus(mdutilOutput: "Indexing and searching disabled.") == .unavailable)
        #expect(SpotlightIndexingStatus(mdutilOutput: "nothing") == nil)
        #expect(LocalizationOverride.withLanguage("en") { SpotlightIndexingStatus.enabled.localizedDescription } == "Indexing enabled")
        #expect(LocalizationOverride.withLanguage("de") { SpotlightIndexingStatus.disabled.localizedDescription } == "Indizierung deaktiviert")
    }

    // MARK: Capabilities with the startup container (DEV-017)

    @Test func capabilitiesKnowTheStartupContainer() async throws {
        let work = MountEntry(mountPoint: "/Volumes/Work", mountedFrom: "/dev/disk3s7", fileSystemType: "apfs", flags: [.local, .journaled])
        let workDisk = DiskDescription(bsdName: "disk3s7", wholeDiskBSDName: "disk3", deviceProtocol: "Apple Fabric", isInternal: true,
                                       volumeKind: "apfs", volumeName: "Work")
        let harness = Harness(mounts: [DeviceFixtures.startupMount, DeviceFixtures.dataMount, work],
                              disks: [DeviceFixtures.startupDisk, DeviceFixtures.dataDisk, workDisk])
        let list = await harness.service.volumes()
        let volume = try #require(list.volume(mountedAt: URL(fileURLWithPath: "/Volumes/Work")))
        #expect(volume.kind == .internalDisk)
        #expect(!(await harness.service.capabilities(of: volume)).isFormattable)
    }

    // MARK: The real system (read-only)

    @Test func realSystemListsTheStartupVolume() async throws {
        let service = VolumeService(dependencies: .init(diskArbitration: DiskArbitrationSession(), rootProbe: DeviceFakeRootProbe()))
        let list = await service.volumes()
        let startup = try #require(list.startupVolume)
        #expect(startup.mountPoint.path == "/")
        #expect(!VolumeNaming.displayName(for: startup).isEmpty)
        #expect(startup.fileSystemType == "apfs")
        #expect(startup.uuid != nil)
        #expect(!startup.isReadOnly)
        #expect(!list.volumes.contains { $0.mountPoint.path.hasPrefix("/System/Volumes/") })
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(await service.volume(containing: home)?.isStartupVolume == true)
        let itemUUID = try home.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        #expect(startup.uuid == itemUUID, "the startup record carries the UUID that items in the home folder report")
    }
}
