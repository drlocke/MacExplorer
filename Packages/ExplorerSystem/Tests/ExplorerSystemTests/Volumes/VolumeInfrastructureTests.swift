import DiskArbitration
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// VIEWS-G260, VIEWS-G262, VIEWS-G264, VIEWS-G270: the mount table, the volume classes and the
/// DiskArbitration and IORegistry lookups.
struct MountTableTests {
    @Test func entryProperties() {
        let usb = DeviceFixtures.usbMount(total: 1_000, available: 250)
        #expect(usb.bsdName == "disk4s1")
        #expect(usb.isLocal)
        #expect(!usb.isFSKit)
        #expect(!usb.isRootFileSystem)
        #expect(!usb.isReadOnly)
        #expect(usb.totalBytes == 4_096_000)
        #expect(usb.availableBytes == 1_024_000)
        #expect(usb.fallbackVolumeKey == "/dev/disk4s1|exfat")
        #expect(usb.mountPointURL.path == "/Volumes/KINGSTON")
        #expect(usb.mountPointURL.hasDirectoryPath)
        let smb = DeviceFixtures.smbMount()
        #expect(smb.bsdName == nil)
        #expect(!smb.isLocal)
        let localSMB = MountEntry(mountPoint: "/Volumes/S", mountedFrom: "//h/S", fileSystemType: "smbfs", flags: [.local])
        #expect(!localSMB.isLocal, "network types are never local")
        #expect(DeviceFixtures.startupMount.isRootFileSystem)
        #expect(DeviceFixtures.startupMount.isReadOnly)
        #expect(DeviceFixtures.dataMount.isRootDataVolume)
        let fskit = MountEntry(mountPoint: "/Volumes/F", mountedFrom: "/dev/disk9s1", fileSystemType: "ext4", flags: [.local], extendedFlags: 0x2)
        #expect(fskit.isFSKit)
    }

    @Test func capacityNeverOverflows() {
        let huge = MountEntry(mountPoint: "/Volumes/H", mountedFrom: "x", fileSystemType: "apfs", flags: [.local], blockSize: UInt32.max,
                              totalBlocks: UInt64.max, availableBlocks: UInt64.max / 2)
        #expect(huge.totalBytes == Int64.max)
        #expect(huge.availableBytes == Int64.max)
    }

    @Test func mountFlagsMatchTheKernelHeader() {
        #expect(MountFlags.readOnly.rawValue == UInt32(MNT_RDONLY))
        #expect(MountFlags.local.rawValue == UInt32(MNT_LOCAL))
        #expect(MountFlags.rootFileSystem.rawValue == UInt32(MNT_ROOTFS))
        #expect(MountFlags.dontBrowse.rawValue == UInt32(MNT_DONTBROWSE))
        #expect(MountFlags.ignoreOwnership.rawValue == UInt32(MNT_IGNORE_OWNERSHIP))
        #expect(MountFlags.automounted.rawValue == UInt32(MNT_AUTOMOUNTED))
        #expect(MountFlags.journaled.rawValue == UInt32(MNT_JOURNALED))
        #expect(MountFlags.snapshot.rawValue == UInt32(MNT_SNAPSHOT))
        #expect(MountFlags.removable.rawValue == UInt32(MNT_REMOVABLE))
        #expect(MountFlags.quarantine.rawValue == UInt32(MNT_QUARANTINE))
        #expect(MountFlags.noExec.rawValue == UInt32(MNT_NOEXEC))
    }

    @Test func realMountTableHasTheRootFileSystem() throws {
        let table = SystemMountTable()
        let mounts = table.mounts()
        let root = try #require(mounts.first { $0.mountPoint == "/" })
        #expect(root.fileSystemType == "apfs")
        #expect(root.isRootFileSystem)
        #expect(root.totalBytes > 0)
        #expect(mounts.contains { $0.fileSystemType == "devfs" })
        let fresh = try table.statistics(ofMountPoint: "/")
        #expect(fresh.mountPoint == "/")
        #expect(throws: ExplorerError.self) { try table.statistics(ofMountPoint: "/no/such/mount/point") }
        #expect(mounts.filter { VolumeFilter.isListed($0) }.contains { $0.mountPoint == "/" })
    }
}

struct VolumeClassifierTests {
    struct ClassCase: Sendable, CustomStringConvertible {
        var type: String
        var local: Bool
        var medium: MediumType
        var fskit: Bool = false
        var expected: VolumeClass
        var description: String { "\(type) \(medium)" }
    }

    /// The shim volumes of VIEWS-G270.
    static let cases: [ClassCase] = [
        ClassCase(type: "apfs", local: true, medium: .solidState, expected: .localFast),
        ClassCase(type: "apfs", local: true, medium: .rotational, expected: .localRotational),
        ClassCase(type: "hfs", local: true, medium: .rotational, expected: .localRotational),
        ClassCase(type: "hfs", local: true, medium: .unknown, expected: .localFast),
        ClassCase(type: "msdos", local: true, medium: .solidState, expected: .localSlow),
        ClassCase(type: "exfat", local: true, medium: .solidState, expected: .localSlow),
        ClassCase(type: "exfat", local: true, medium: .rotational, expected: .localSlow),
        ClassCase(type: "ntfs", local: true, medium: .solidState, expected: .localSlow),
        ClassCase(type: "macfuse", local: true, medium: .unknown, expected: .localSlow),
        ClassCase(type: "fuse-t", local: true, medium: .unknown, expected: .localSlow),
        ClassCase(type: "ext4", local: true, medium: .unknown, fskit: true, expected: .localSlow),
        ClassCase(type: "smbfs", local: false, medium: .unknown, expected: .network),
        ClassCase(type: "nfs", local: false, medium: .unknown, expected: .network),
        ClassCase(type: "webdav", local: true, medium: .unknown, expected: .network),
        ClassCase(type: "afpfs", local: false, medium: .unknown, expected: .network),
        ClassCase(type: "apfs", local: false, medium: .solidState, expected: .network),
    ]

    @Test(arguments: cases)
    func staticClasses(_ item: ClassCase) {
        #expect(VolumeClassifier.staticClass(fileSystemType: item.type, isLocal: item.local, isFSKit: item.fskit, mediumType: item.medium) == item.expected)
    }

    @Test func cloudStoragePathsAreCloud() {
        let home = "/Users/alex"
        #expect(VolumeClassifier.pathClass("/Users/alex/Library/CloudStorage/OneDrive-Personal/a.docx", volumeClass: .localFast, homeDirectory: home) == .cloud)
        #expect(VolumeClassifier.pathClass("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/x", volumeClass: .localFast, homeDirectory: home + "/")
            == .cloud)
        #expect(VolumeClassifier.pathClass("/Users/alex/Documents/x", volumeClass: .localFast, homeDirectory: home) == .localFast)
        #expect(VolumeClassifier.pathClass("/Volumes/NAS/x", volumeClass: .network, homeDirectory: home) == .network)
    }

    @Test func aSlowLocalVolumeIsTreatedAsNetworkAfterTheSamplingWindow() {
        let classifier = VolumeClassifier()
        for _ in 0..<(VolumeClassifier.minimumSamples - 1) { classifier.recordLatency(.milliseconds(30), forVolume: "V") }
        #expect(classifier.medianLatency(forVolume: "V") == nil)
        #expect(classifier.effectiveClass(.localFast, volumeKey: "V") == .localFast, "not before enough samples")
        classifier.recordLatency(.milliseconds(30), forVolume: "V")
        #expect(classifier.medianLatency(forVolume: "V") == .milliseconds(30))
        #expect(classifier.effectiveClass(.localFast, volumeKey: "V") == .network)
        #expect(classifier.effectiveClass(.localRotational, volumeKey: "V") == .network)
        #expect(classifier.effectiveClass(.localFast, volumeKey: "Other") == .localFast)
        classifier.resetSamples(forVolume: "V")
        #expect(classifier.effectiveClass(.localFast, volumeKey: "V") == .localFast)
    }

    @Test func theMedianIgnoresOutliersAndOldSamples() {
        let classifier = VolumeClassifier()
        for value in [1, 2, 3, 500, 2] { classifier.recordLatency(.milliseconds(value), forVolume: "V") }
        #expect(classifier.medianLatency(forVolume: "V") == .milliseconds(2))
        #expect(classifier.effectiveClass(.localFast, volumeKey: "V") == .localFast)
        for _ in 0..<VolumeClassifier.sampleWindow { classifier.recordLatency(.milliseconds(25), forVolume: "V") }
        #expect(classifier.medianLatency(forVolume: "V") == .milliseconds(25), "only the last \(VolumeClassifier.sampleWindow) samples count")
        classifier.recordLatency(.milliseconds(10), forVolume: "E")
        classifier.recordLatency(.milliseconds(20), forVolume: "E")
        classifier.recordLatency(.milliseconds(30), forVolume: "E")
        classifier.recordLatency(.milliseconds(40), forVolume: "E")
        classifier.recordLatency(.milliseconds(50), forVolume: "E")
        classifier.recordLatency(.milliseconds(60), forVolume: "E")
        #expect(classifier.medianLatency(forVolume: "E") == .milliseconds(35), "even counts average the middle values")
        #expect(VolumeClassifier.slowLatencyThreshold == .milliseconds(20))
    }

    @Test func networkVolumesStayNetwork() {
        let classifier = VolumeClassifier()
        for _ in 0..<10 { classifier.recordLatency(.microseconds(10), forVolume: "N") }
        #expect(classifier.effectiveClass(.network, volumeKey: "N") == .network)
    }

    /// VIEWS-G262: triangles without enumeration on slow, network, cloud and rotational volumes.
    @Test func disclosurePolicies() {
        #expect(VolumeClassifier.disclosurePolicy(for: .localFast) == .probeVisibleRows)
        for volumeClass in [VolumeClass.localRotational, .localSlow, .network, .cloud] {
            #expect(VolumeClassifier.disclosurePolicy(for: volumeClass) == .alwaysShow)
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DiskArbitrationDecodingTests {
    @Test func rawDescriptionsAreDecoded() {
        let uuid = CFUUIDCreateFromString(kCFAllocatorDefault, "11111111-2222-3333-4444-555555555555" as CFString)
        let raw: [String: Any] = [
            kDADiskDescriptionMediaBSDNameKey as String: "disk4s1",
            kDADiskDescriptionMediaWholeKey as String: false,
            kDADiskDescriptionDeviceProtocolKey as String: "USB",
            kDADiskDescriptionDeviceModelKey as String: " DataTraveler 3.0 ",
            kDADiskDescriptionDeviceVendorKey as String: "Kingston",
            kDADiskDescriptionDeviceInternalKey as String: NSNumber(value: false),
            kDADiskDescriptionMediaNameKey as String: "",
            kDADiskDescriptionMediaKindKey as String: "IOMedia",
            kDADiskDescriptionMediaContentKey as String: "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7",
            kDADiskDescriptionMediaRemovableKey as String: true,
            kDADiskDescriptionMediaEjectableKey as String: true,
            kDADiskDescriptionMediaWritableKey as String: true,
            kDADiskDescriptionMediaSizeKey as String: NSNumber(value: 16_000_000_000 as Int64),
            kDADiskDescriptionVolumeKindKey as String: "exfat",
            kDADiskDescriptionVolumeNameKey as String: "KINGSTON",
            kDADiskDescriptionVolumeMountableKey as String: true,
            kDADiskDescriptionVolumePathKey as String: URL(fileURLWithPath: "/Volumes/KINGSTON"),
            kDADiskDescriptionVolumeUUIDKey as String: uuid as Any,
        ]
        let description = DiskDescriptionDecoder.decode(raw)
        #expect(description.bsdName == "disk4s1")
        #expect(description.wholeDiskBSDName == "disk4")
        #expect(!description.isWholeDisk)
        #expect(description.deviceProtocol == "USB")
        #expect(description.deviceModel == "DataTraveler 3.0", "values are trimmed")
        #expect(description.mediaName == nil, "empty values are nil")
        #expect(description.isRemovable && description.isEjectable && description.isWritable)
        #expect(!description.isInternal)
        #expect(description.mediaSize == 16_000_000_000)
        #expect(description.volumeKind == "exfat")
        #expect(description.volumeName == "KINGSTON")
        #expect(description.isMountable)
        #expect(description.volumePath?.path == "/Volumes/KINGSTON")
        #expect(description.volumeUUID == "11111111-2222-3333-4444-555555555555")
        #expect(!description.isDiskImage)
        #expect(!description.isMemoryCard)
        #expect(description.opticalMedia == nil)
    }

    @Test func wholeDisksAndMediaKinds() {
        let whole = DiskDescriptionDecoder.decode([kDADiskDescriptionMediaBSDNameKey as String: "disk6", kDADiskDescriptionMediaWholeKey as String: true,
                                                   kDADiskDescriptionMediaKindKey as String: "IODVDMedia"])
        #expect(whole.isWholeDisk)
        #expect(whole.wholeDiskBSDName == "disk6")
        #expect(whole.opticalMedia == .dvd)
        #expect(DiskDescription(bsdName: "disk6", mediaKind: "IOCDMedia").opticalMedia == .cd)
        #expect(DiskDescription(bsdName: "disk6", mediaKind: "IOBDMedia").opticalMedia == .bluRay)
        #expect(DiskDescription(bsdName: "d", deviceProtocol: "Virtual Interface", deviceModel: "Disk Image").isDiskImage)
        #expect(!DiskDescription(bsdName: "d", deviceProtocol: "Virtual Interface", deviceModel: "RAM Disk").isDiskImage)
        #expect(DiskDescription(bsdName: "d", deviceProtocol: "Virtual Interface").isVirtual)
        #expect(DiskDescription(bsdName: "d", deviceProtocol: "Secure Digital").isMemoryCard)
        #expect(DiskDescription(bsdName: "d", deviceModel: "USB3.0 Card Reader").isMemoryCard)
        #expect(DiskDescription(bsdName: "d", mediaName: "Generic- SD/MMC").isMemoryCard)
        #expect(!DiskDescription(bsdName: "d", mediaName: "SDisk Extreme").isMemoryCard, "whole words only")
    }

    @Test func wholeDiskNames() {
        #expect(DiskDescriptionDecoder.wholeDiskName(of: "disk4s1") == "disk4")
        #expect(DiskDescriptionDecoder.wholeDiskName(of: "disk3s5s1") == "disk3")
        #expect(DiskDescriptionDecoder.wholeDiskName(of: "disk12") == "disk12")
        #expect(DiskDescriptionDecoder.wholeDiskName(of: "rdisk4") == nil)
        #expect(DiskDescriptionDecoder.wholeDiskName(of: "disk") == nil)
    }

    @Test func realSessionDescribesTheStartupDisk() throws {
        let session = DiskArbitrationSession()
        let root = try #require(session.description(volumePath: URL(fileURLWithPath: "/")))
        #expect(root.volumeKind == "apfs")
        #expect(root.bsdName.hasPrefix("disk"))
        #expect(root.wholeDiskBSDName != nil)
        #expect(session.description(bsdName: root.bsdName)?.bsdName == root.bsdName)
        #expect(session.description(bsdName: "disk999999") == nil)
        #expect(!session.allDisks().isEmpty)
    }

    @Test func realSessionEventsStreamStartsAndStops() async throws {
        var session: DiskArbitrationSession? = DiskArbitrationSession()
        let events = DeviceStreamCollector(try #require(session).events())
        // Registering the appeared callback reports the disks that are already present.
        try await eventually(timeout: .seconds(10)) {
            events.elements.contains { if case .appeared = $0 { true } else { false } }
        }
        session = nil
        #expect(session == nil, "releasing the session unregisters its callbacks on its queue")
    }
}

struct IOMediaRegistryTests {
    @Test func mediumTypeNames() {
        #expect(IOMediaRegistry.mediumType(named: "Rotational") == .rotational)
        #expect(IOMediaRegistry.mediumType(named: "Solid State") == .solidState)
        #expect(IOMediaRegistry.mediumType(named: "Other") == .unknown)
    }

    @Test func realRegistryKnowsTheStartupDisk() throws {
        let registry = IOMediaRegistry()
        let names = IOMediaRegistry.bsdNames()
        #expect(!names.isEmpty)
        let root = try #require(SystemMountTable().mounts().first { $0.mountPoint == "/" })
        let bsd = try #require(VolumeRecordBuilder.volumeBSDName(of: root))
        let physical = try #require(registry.physicalWholeDisk(bsdName: bsd))
        #expect(physical.hasPrefix("disk"))
        #expect(DiskDescriptionDecoder.wholeDiskName(of: physical) == physical)
        #expect(registry.mediumType(bsdName: bsd) != .rotational, "Macs start from SSDs")
        #expect(registry.mediumType(bsdName: "disk999999") == .unknown)
        #expect(registry.physicalWholeDisk(bsdName: "disk999999s1") == "disk999999")
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DeviceWorkQueueTests {
    @Test func workRunsOffTheMainThreadWithTheDatalessPolicyOff() async throws {
        let queue = DeviceWorkQueue(label: "test.queue")
        let (isMain, policy) = try await queue.run { (Thread.isMainThread, DatalessIOPolicy.currentThread) }
        #expect(!isMain)
        #expect(policy == .doNotMaterialize)
        let performed = await queue.perform { DatalessIOPolicy.currentThread }
        #expect(performed == .doNotMaterialize)
    }

    @Test func theForcedLanguageFollowsTheWorkItem() async throws {
        let queue = DeviceWorkQueue(label: "test.language")
        let german = await LocalizationOverride.withLanguage("de") { await queue.perform { loc("volume.status.notMounted") } }
        #expect(german == "Nicht aktiviert")
        let english = try await LocalizationOverride.withLanguage("en") { try await queue.run { loc("volume.status.notMounted") } }
        #expect(english == "Not mounted")
        let timed = try await LocalizationOverride.withLanguage("de") {
            try await queue.run(timeout: .seconds(5)) { LocalizationOverride.language }
        }
        #expect(timed == "de")
    }

    @Test func errorsArePassedThrough() async {
        let queue = DeviceWorkQueue(label: "test.errors")
        await #expect(throws: ExplorerError.self) { try await queue.run { () throws -> Int in throw ExplorerError(.notFound) } }
    }

    @Test func aTimeoutReturnsWhileTheLateResultIsDropped() async {
        let queue = DeviceWorkQueue(label: "test.timeout")
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await queue.run(timeout: .milliseconds(50)) { () -> Int in
                Thread.sleep(forTimeInterval: 6)
                return 1
            }
            Issue.record("the call times out")
        } catch let error as ExplorerError {
            #expect(error.kind == .timeout)
        } catch {
            Issue.record("\(error)")
        }
        // Wall-clock bounds leave seconds of headroom: a full parallel test run can stall the
        // cooperative pool for over a second (Swift Testing's console output lock).
        #expect(clock.now - start < .seconds(4), "the caller returns long before the 6 s call ends")
        let value = try? await queue.run(timeout: .seconds(20)) { 42 }
        #expect(value == 42, "the queue keeps working after the hung call finishes")
    }

    @Test func theHubFansOutToEverySubscriber() async throws {
        let hub = DeviceEventHub<Int>()
        let first = DeviceStreamCollector(hub.subscribe())
        let second = DeviceStreamCollector(hub.subscribe())
        #expect(hub.subscriberCount == 2)
        hub.publish(1)
        hub.publish(2)
        try await eventually { first.elements == [1, 2] && second.elements == [1, 2] }
        second.cancel()
        try await eventually { hub.subscriberCount == 1 }
        hub.finish()
        #expect(hub.subscriberCount == 0)
        hub.publish(3)
        try await Task.sleep(for: .milliseconds(20))
        #expect(first.elements == [1, 2])
    }

    @Test func helpers() {
        #expect(DeviceSupport.seconds(.milliseconds(1_500)) == 1.5)
        #expect(DeviceSupport.normalizedPath("/Volumes/X/") == "/Volumes/X")
        #expect(DeviceSupport.normalizedPath("/") == "/")
        #expect(DeviceSupport.normalizedPath("") == "/")
        #expect(DeviceSupport.isPath("/Volumes/X/a", inside: "/Volumes/X"))
        #expect(DeviceSupport.isPath("/Volumes/X", inside: "/Volumes/X/"))
        #expect(!DeviceSupport.isPath("/Volumes/XY", inside: "/Volumes/X"))
        #expect(DeviceSupport.isPath("/anything", inside: "/"))
        let plist = "Warning: something\n<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>a</key><integer>1</integer></dict></plist>"
        #expect((DeviceSupport.propertyList(in: Data(plist.utf8)) as? [String: Int])?["a"] == 1)
        #expect(DeviceSupport.propertyList(in: Data("none".utf8)) == nil)
        #expect(DeviceSupport.operatingSystemMajorVersion >= 26)
    }

    @Test func systemClockAdvances() async throws {
        let clock = SystemMonitoringClock()
        let start = clock.now
        try await clock.sleep(for: .milliseconds(20))
        #expect(clock.now - start >= .milliseconds(20))
        #expect(abs(clock.wallNow.timeIntervalSinceNow) < 5)
    }
}
