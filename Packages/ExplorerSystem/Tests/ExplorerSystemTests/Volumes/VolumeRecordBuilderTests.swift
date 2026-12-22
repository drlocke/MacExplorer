import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-003, DEV-005, DEV-011, DEV-012, DEV-027, DEV-036, DEV-040, DEVICES-G6, VIEWS-G270: records
/// assembled from fake mount tables, DiskArbitration descriptions and resource values.
struct VolumeRecordBuilderTests {
    // MARK: Startup volume

    @Test func startupVolumeUsesTheDataVolumeUUIDAndIsWritable() {
        let inputs = VolumeRecordBuilder.Inputs(
            mount: DeviceFixtures.startupMount, disk: DeviceFixtures.startupDisk,
            resources: DeviceFixtures.resources(name: "Macintosh HD", format: "APFS", uuid: "SYSTEM-UUID", isInternal: true, root: true),
            mediumType: .solidState, physicalWholeDisk: "disk0", dataVolume: DeviceFixtures.dataMount,
            dataVolumeResources: DeviceFixtures.resources(name: "Macintosh HD - Data", uuid: "DATA-UUID", isInternal: true, encrypted: true),
            dataVolumeDisk: DeviceFixtures.dataDisk
        )
        let record = VolumeRecordBuilder.record(inputs)
        #expect(record.kind == .startup)
        #expect(record.isStartupVolume)
        #expect(record.uuid == "DATA-UUID")
        #expect(record.id.rawValue == "DATA-UUID")
        #expect(record.bsdName == "disk3s5")
        #expect(record.wholeDiskBSDName == "disk3")
        #expect(record.physicalWholeDiskBSDName == "disk0")
        #expect(!record.isReadOnly, "the sealed snapshot is read-only, the Data volume is not")
        #expect(!record.isEjectable)
        #expect(!record.isRemovable)
        #expect(record.isInternal)
        #expect(record.isEncrypted)
        #expect(record.isLocal)
        #expect(record.volumeClass == .localFast)
        #expect(record.name == "Macintosh HD")
        #expect(record.formatDescription == "APFS")
        #expect(record.capacity == VolumeCapacity(total: 487_099_056 * 4096, available: 200_000_000 * 4096))
        #expect(!record.isRemovableForDeletePolicy)
    }

    @Test func startupVolumeFallsBackToTheDiskArbitrationUUIDOfTheDataVolume() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.startupMount, disk: DeviceFixtures.startupDisk,
                                                      dataVolume: DeviceFixtures.dataMount, dataVolumeDisk: DeviceFixtures.dataDisk))
        #expect(record.uuid == DeviceFixtures.dataDisk.volumeUUID)
        #expect(record.isEncrypted)
        #expect(record.name == "Macintosh HD", "the DiskArbitration volume name is the fallback")
    }

    @Test func startupVolumeWithoutAnyNameHasAnEmptyNameForTheTypeFallback() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.startupMount))
        #expect(record.name.isEmpty)
        #expect(record.kind == .startup)
    }

    // MARK: Kinds

    struct KindCase: Sendable, CustomStringConvertible {
        var label: String
        var mount: MountEntry
        var disk: DiskDescription?
        var resources: VolumeResourceValues?
        var kind: VolumeKind
        var optical: OpticalMediaKind? = nil
        var description: String { label }
    }

    static let kindCases: [KindCase] = [
        KindCase(label: "USB stick", mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk(), kind: .usbDrive),
        KindCase(label: "SD card (Secure Digital)", mount: DeviceFixtures.usbMount(name: "CARD", type: "msdos"),
                 disk: DeviceFixtures.usbDisk(name: "CARD", protocol: "Secure Digital", mediaName: "Built In SDXC Reader", model: "SD Card Reader"),
                 kind: .memoryCard),
        KindCase(label: "card by media name", mount: DeviceFixtures.usbMount(name: "EOS", type: "exfat"),
                 disk: DeviceFixtures.usbDisk(name: "EOS", mediaName: "SDXC Card", model: "Multi-Reader"), kind: .memoryCard),
        KindCase(label: "disk image", mount: DeviceFixtures.usbMount(name: "TESTX", bsd: "disk16s1"), disk: DeviceFixtures.imageDisk(),
                 kind: .diskImage),
        KindCase(label: "CD", mount: DeviceFixtures.usbMount(name: "AUDIO", bsd: "disk6", type: "cddafs"),
                 disk: DeviceFixtures.usbDisk(bsd: "disk6", name: "AUDIO", protocol: "ATAPI", kind: "cddafs", mediaKind: "IOCDMedia"),
                 kind: .optical, optical: .cd),
        KindCase(label: "DVD", mount: DeviceFixtures.usbMount(name: "MOVIE", bsd: "disk6", type: "udf"),
                 disk: DeviceFixtures.usbDisk(bsd: "disk6", name: "MOVIE", protocol: "USB", kind: "udf", mediaKind: "IODVDMedia"),
                 kind: .optical, optical: .dvd),
        KindCase(label: "Blu-ray", mount: DeviceFixtures.usbMount(name: "BD", bsd: "disk6", type: "udf"),
                 disk: DeviceFixtures.usbDisk(bsd: "disk6", name: "BD", kind: "udf", mediaKind: "IOBDMedia"), kind: .optical, optical: .bluRay),
        KindCase(label: "ISO 9660 without a disk description", mount: DeviceFixtures.usbMount(name: "ISO", type: "cd9660"),
                 kind: .optical, optical: .cd),
        KindCase(label: "Thunderbolt SSD", mount: DeviceFixtures.usbMount(name: "T7", type: "apfs"),
                 disk: DeviceFixtures.usbDisk(name: "T7", protocol: "Thunderbolt", removable: false, mediaName: "Samsung T7", kind: "apfs"),
                 kind: .externalDisk),
        KindCase(label: "second internal volume",
                 mount: MountEntry(mountPoint: "/Volumes/Work", mountedFrom: "/dev/disk3s7", fileSystemType: "apfs", flags: [.local, .journaled]),
                 disk: DiskDescription(bsdName: "disk3s7", deviceProtocol: "Apple Fabric", isInternal: true, volumeKind: "apfs", volumeName: "Work"),
                 kind: .internalDisk),
        KindCase(label: "SMB share", mount: DeviceFixtures.smbMount(), kind: .network),
        KindCase(label: "local resources say not local", mount: DeviceFixtures.usbMount(name: "Odd", type: "apfs"),
                 resources: DeviceFixtures.resources(name: "Odd", local: false), kind: .network),
        KindCase(label: "user-space file system marked removable",
                 mount: MountEntry(mountPoint: "/Volumes/FUSE", mountedFrom: "fuse-t:/x", fileSystemType: "fusefs", flags: [.local, .removable]),
                 kind: .usbDrive),
        KindCase(label: "user-space file system without device",
                 mount: MountEntry(mountPoint: "/Volumes/Remote", mountedFrom: "sshfs@host", fileSystemType: "macfuse", flags: [.local]),
                 kind: .other),
        KindCase(label: "internal without a disk description",
                 mount: MountEntry(mountPoint: "/Volumes/Int", mountedFrom: "/dev/disk9s1", fileSystemType: "apfs", flags: [.local]),
                 resources: DeviceFixtures.resources(name: "Int", isInternal: true), kind: .internalDisk),
        KindCase(label: "external SSD without a disk description",
                 mount: MountEntry(mountPoint: "/Volumes/T7", mountedFrom: "/dev/disk9s1", fileSystemType: "apfs", flags: [.local]),
                 resources: DeviceFixtures.resources(name: "T7", isInternal: false), kind: .externalDisk),
    ]

    @Test(arguments: kindCases)
    func kindOfAMount(_ item: KindCase) {
        #expect(VolumeRecordBuilder.kind(mount: item.mount, disk: item.disk, resources: item.resources) == item.kind)
        let record = VolumeRecordBuilder.record(.init(mount: item.mount, disk: item.disk, resources: item.resources))
        #expect(record.kind == item.kind)
        if let optical = item.optical { #expect(record.opticalMedia == optical) }
    }

    @Test func usbStickRecord() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk(),
                                                      resources: DeviceFixtures.resources(name: "KINGSTON", format: "ExFAT", uuid: "UUID-K",
                                                                                          removable: true, ejectable: true),
                                                      mediumType: .solidState, physicalWholeDisk: "disk4", hasDCIMFolder: true))
        #expect(record.kind == .usbDrive)
        #expect(record.name == "KINGSTON")
        #expect(record.isRemovable)
        #expect(record.isEjectable)
        #expect(!record.isInternal)
        #expect(record.volumeClass == .localSlow, "exFAT flash media are slow local volumes (VIEWS-G270)")
        #expect(record.hasDCIMFolder)
        #expect(record.supportsTrash)
        #expect(record.isRemovableForDeletePolicy)
        #expect(record.deviceProtocol == "USB")
        #expect(record.mediaName == "DataTraveler")
        #expect(record.ownerUID == 501)
        #expect(record.ignoresOwnership)
        #expect(record.id == VolumeID(rawValue: "UUID-K"))
        #expect(record.cacheKey == "UUID-K")
        #expect(record.info.volumeClass == .localSlow)
        #expect(record.info.isRemovable)
    }

    @Test func diskImagesAreNotRemovableForTheDeletePolicyButSDCardsAre() {
        let image = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(name: "TESTX", bsd: "disk16s1"), disk: DeviceFixtures.imageDisk()))
        #expect(image.kind == .diskImage)
        #expect(image.isDiskImage)
        #expect(image.isEjectable)
        #expect(!image.isInternal)
        #expect(!image.isRemovableForDeletePolicy)
        let card = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(name: "CARD", type: "msdos"),
                                                    disk: DeviceFixtures.usbDisk(name: "CARD", protocol: "Secure Digital", removable: false)))
        #expect(card.kind == .memoryCard)
        #expect(card.isRemovableForDeletePolicy, "SD cards in built-in readers count as removable (DEVICES-G6)")
        let ssd = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(name: "T7", type: "apfs"),
                                                   disk: DeviceFixtures.usbDisk(name: "T7", protocol: "Thunderbolt", removable: false)))
        #expect(ssd.kind == .externalDisk)
        #expect(!ssd.isRemovableForDeletePolicy, "external SSDs with fixed media keep the Trash")
        #expect(ssd.isEjectable && ssd.capabilities.isEjectable, "fixed external media can be ejected all the same")
    }

    /// DEV-009: a USB SSD in an enclosure that reports fixed, non-ejectable media (exFAT,
    /// "Removable Media: Fixed") gets ⏏ and its top-level navigation-pane node.
    @Test func fixedUSBDrivesAreEjectableAndListedAtTheTopLevel() {
        let nvme = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(name: "500gNVMe", type: "exfat"),
                                                    disk: DeviceFixtures.usbDisk(name: "500gNVMe", removable: false)))
        #expect(nvme.kind == .externalDisk)
        #expect(nvme.isEjectable)
        #expect(nvme.capabilities.isEjectable)
        #expect(nvme.capabilities.supportsEjectForWindows)
        let startup = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.startupMount, disk: DeviceFixtures.startupDisk))
        let list = VolumeList(volumes: [startup, nvme])
        #expect(list.topLevelVolumes.map(\.name) == ["500gNVMe"])
    }

    @Test func networkVolumeRecordDerivesTheServerWithoutIO() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.smbMount()))
        #expect(record.kind == .network)
        #expect(record.isNetworkVolume)
        #expect(!record.isLocal)
        #expect(record.isEjectable)
        #expect(!record.supportsTrash, "network volumes have no usable Trash (DEV-054)")
        #expect(record.remountURL == URL(string: "smb://alex@nas.local/Photos"))
        #expect(record.serverHost == "nas.local")
        #expect(record.sessionUser == "alex")
        #expect(record.volumeClass == .network)
        #expect(record.name.isEmpty)
        #expect(record.cacheKey == "//alex@nas.local/Photos|smbfs")
        let guest = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.smbMount(user: nil)))
        #expect(guest.sessionUser == nil)
    }

    @Test func readOnlyComesFromTheMountTheResourcesOrTheMedium() {
        let readOnlyMount = DeviceFixtures.usbMount(flags: [.local, .readOnly])
        #expect(VolumeRecordBuilder.record(.init(mount: readOnlyMount)).isReadOnly)
        #expect(!VolumeRecordBuilder.record(.init(mount: readOnlyMount)).isWritable)
        #expect(!VolumeRecordBuilder.record(.init(mount: readOnlyMount)).supportsTrash)
        #expect(VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(),
                                                 resources: DeviceFixtures.resources(name: "X", readOnly: true))).isReadOnly)
        var locked = DeviceFixtures.usbDisk()
        locked.isWritable = false
        #expect(VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: locked)).isReadOnly,
                "write-protected cards are read-only (DEV-012)")
        #expect(!VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk())).isReadOnly)
    }

    @Test func opticalMediaHaveNoTrash() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(name: "ISO", type: "cd9660", flags: [.local, .readOnly])))
        #expect(record.kind == .optical)
        #expect(!record.supportsTrash)
        #expect(record.isEjectable)
        #expect(record.volumeClass == .localSlow)
    }

    @Test func volumeClassFollowsTheMediumType() {
        let mount = MountEntry(mountPoint: "/Volumes/HDD", mountedFrom: "/dev/disk5s2", fileSystemType: "hfs", flags: [.local, .journaled])
        let disk = DiskDescription(bsdName: "disk5s2", deviceProtocol: "USB", isRemovable: false, volumeKind: "hfs")
        #expect(VolumeRecordBuilder.record(.init(mount: mount, disk: disk, mediumType: .rotational)).volumeClass == .localRotational)
        #expect(VolumeRecordBuilder.record(.init(mount: mount, disk: disk, mediumType: .solidState)).volumeClass == .localFast)
        let fskit = MountEntry(mountPoint: "/Volumes/FS", mountedFrom: "/dev/disk5s3", fileSystemType: "ext4", flags: [.local], extendedFlags: 0x2)
        #expect(VolumeRecordBuilder.record(.init(mount: fskit)).volumeClass == .localSlow)
    }

    @Test func fileSystemDefaultsWhenResourcesAreMissing() {
        let fat = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(type: "msdos")))
        #expect(fat.maximumFileSize == 4 * 1_073_741_824 - 1)
        #expect(!fat.supportsHardLinks)
        #expect(fat.supportsSymbolicLinks)
        #expect(!fat.supportsPersistentIDs)
        let exfat = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(type: "exfat")))
        #expect(exfat.maximumFileSize == nil)
        #expect(!exfat.supportsSymbolicLinks)
        let apfs = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(type: "apfs")))
        #expect(apfs.supportsHardLinks && apfs.supportsSymbolicLinks && apfs.supportsPersistentIDs)
        #expect(apfs.name == "KINGSTON", "without resources the mount-point name is used")
        let smb = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.smbMount()))
        #expect(!smb.supportsHardLinks && smb.supportsSymbolicLinks)
    }

    @Test func resourceValuesWinOverDefaults() {
        var resources = DeviceFixtures.resources(name: "Data", format: "APFS (Case-sensitive)", uuid: "U")
        resources.supportsCaseSensitiveNames = true
        resources.maximumFileSize = 1_000
        resources.isJournaling = true
        resources.creationDate = Date(timeIntervalSince1970: 1_000_000)
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(type: "apfs"), resources: resources))
        #expect(record.isCaseSensitive)
        #expect(record.maximumFileSize == 1_000)
        #expect(record.isJournaled)
        #expect(record.creationDate == Date(timeIntervalSince1970: 1_000_000))
        #expect(record.formatDescription == "APFS (Case-sensitive)")
        #expect(record.maximumNameLength == 255)
    }

    @Test func localizedNameWinsOverTheOnDiskNameAndTheDiskArbitrationName() {
        var resources = DeviceFixtures.resources(name: "RAW")
        resources.localizedName = "Localized"
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk(name: "DA"), resources: resources))
        #expect(record.name == "Localized")
        resources.localizedName = "  "
        #expect(VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk(name: "DA"), resources: resources)).name == "RAW")
        #expect(VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(), disk: DeviceFixtures.usbDisk(name: "DA"))).name == "DA")
    }

    @Test func mountTableCapacityIsUsedWhenBlocksAreKnown() {
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(total: 1_000, available: 250)))
        #expect(record.capacity == VolumeCapacity(total: 4_096_000, available: 1_024_000))
        let empty = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.usbMount(total: 0, available: 0)))
        #expect(empty.capacity == nil)
    }

    // MARK: Identifiers

    @Test func volumeIDFallsBackToMountSourceAndType() {
        let mount = DeviceFixtures.usbMount(type: "msdos")
        #expect(VolumeRecordBuilder.volumeID(uuid: "ABC", mount: mount) == VolumeID(rawValue: "ABC"))
        #expect(VolumeRecordBuilder.volumeID(uuid: nil, mount: mount) == VolumeID(rawValue: "/dev/disk4s1|msdos"))
        #expect(VolumeRecordBuilder.volumeID(uuid: " ", mount: mount) == VolumeID(rawValue: "/dev/disk4s1|msdos"))
    }

    @Test func snapshotBSDNamesMapToTheirVolume() {
        #expect(VolumeRecordBuilder.volumeBSDName(of: DeviceFixtures.startupMount) == "disk3s5")
        var plain = DeviceFixtures.startupMount
        plain.flags.remove(.snapshot)
        #expect(VolumeRecordBuilder.volumeBSDName(of: plain) == "disk3s5s1")
        let usbSnapshot = MountEntry(mountPoint: "/Volumes/X", mountedFrom: "/dev/disk4s1", fileSystemType: "apfs", flags: [.local, .snapshot])
        #expect(VolumeRecordBuilder.volumeBSDName(of: usbSnapshot) == "disk4s1")
        #expect(VolumeRecordBuilder.volumeBSDName(of: DeviceFixtures.smbMount()) == nil)
    }

    struct RemountCase: Sendable, CustomStringConvertible {
        var source: String
        var type: String
        var expected: String?
        var description: String { "\(type) \(source)" }
    }

    static let remountCases: [RemountCase] = [
        RemountCase(source: "//alex@nas.local/Photos", type: "smbfs", expected: "smb://alex@nas.local/Photos"),
        RemountCase(source: "//nas.local/My Photos", type: "smbfs", expected: "smb://nas.local/My%20Photos"),
        RemountCase(source: "//GUEST:@nas.local/Public", type: "smbfs", expected: "smb://GUEST:@nas.local/Public"),
        RemountCase(source: "nas.local/Photos", type: "smbfs", expected: nil),
        RemountCase(source: "//mini.local/Share", type: "afpfs", expected: "afp://mini.local/Share"),
        RemountCase(source: "nas:/export/home", type: "nfs", expected: "nfs://nas/export/home"),
        RemountCase(source: "nas:export", type: "nfs", expected: "nfs://nas/export"),
        RemountCase(source: "nfs://nas/export", type: "nfs", expected: "nfs://nas/export"),
        RemountCase(source: "https://dav.example.com/remote.php/webdav", type: "webdav", expected: "https://dav.example.com/remote.php/webdav"),
        RemountCase(source: "ftp://ftp.example.com/pub", type: "ftp", expected: "ftp://ftp.example.com/pub"),
        RemountCase(source: "dav.example.com", type: "webdav", expected: nil),
        RemountCase(source: "", type: "smbfs", expected: nil),
        RemountCase(source: "/dev/disk4s1", type: "apfs", expected: nil),
    ]

    @Test(arguments: remountCases)
    func remountURLFromTheMountSource(_ item: RemountCase) {
        #expect(VolumeRecordBuilder.remountURL(mountedFrom: item.source, fileSystemType: item.type)?.absoluteString == item.expected)
    }

    @Test func resourceRemountURLWinsOverTheDerivedOne() {
        let url = URL(string: "smb://alex@nas.local/Photos%20Archive")!
        let record = VolumeRecordBuilder.record(.init(mount: DeviceFixtures.smbMount(), resources: DeviceFixtures.resources(name: "Photos", local: false,
                                                                                                                             remount: url)))
        #expect(record.remountURL == url)
        #expect(record.name == "Photos")
    }

    // MARK: Unmounted disks (DEV-005, DEV-011, DEV-024)

    static func whole(_ name: String, protocol deviceProtocol: String = "USB", isInternal: Bool = false, image: Bool = false,
                      mediaName: String? = "Flash Disk", content: String? = "GUID_partition_scheme", volumeKind: String? = nil,
                      mediaKind: String = "IOMedia") -> DiskDescription {
        DiskDescription(bsdName: name, wholeDiskBSDName: name, isWholeDisk: true, deviceProtocol: image ? "Virtual Interface" : deviceProtocol,
                        deviceModel: image ? "Disk Image" : "Flash", isInternal: isInternal, mediaName: mediaName, mediaKind: mediaKind,
                        mediaContent: content, isRemovable: !isInternal, isEjectable: !isInternal, mediaSize: 16_000_000_000,
                        volumeKind: volumeKind)
    }

    static func partition(_ name: String, kind: String?, content: String, volumeName: String? = nil, mounted: Bool = false,
                          uuid: String? = nil, protocol deviceProtocol: String? = "USB", image: Bool = false) -> DiskDescription {
        DiskDescription(bsdName: name, wholeDiskBSDName: DiskDescriptionDecoder.wholeDiskName(of: name),
                        deviceProtocol: image ? "Virtual Interface" : deviceProtocol, deviceModel: image ? "Disk Image" : nil,
                        mediaContent: content, mediaSize: 8_000_000_000, volumeKind: kind, volumeName: volumeName,
                        isMountable: kind != nil, volumePath: mounted ? URL(fileURLWithPath: "/Volumes/" + (volumeName ?? name)) : nil,
                        volumeUUID: uuid)
    }

    @Test func attachedImageWithoutMountedFileSystemIsListed() {
        let disks = [Self.whole("disk20", image: true), Self.partition("disk20s1", kind: "msdos", content: "DOS_FAT_32", volumeName: "NOMOUNT", image: true)]
        let result = VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: [], physicalWholeDisk: { _ in nil })
        #expect(result.map(\.bsdName) == ["disk20s1"])
        let disk = result[0]
        #expect(disk.isMountable)
        #expect(disk.isDiskImage)
        #expect(!disk.isUnreadable)
        #expect(disk.wholeDiskBSDName == "disk20")
        #expect(disk.volumeName == "NOMOUNT")
        #expect(disk.unreadableFormat == nil)
    }

    @Test func unformattedWholeDiskIsListedAsUnreadable() {
        let result = VolumeRecordBuilder.unmountedDisks([Self.whole("disk8", content: nil)], mountedBSDNames: [], physicalWholeDisk: { _ in nil })
        #expect(result.count == 1)
        #expect(result[0].isUnreadable)
        #expect(!result[0].isMountable)
        #expect(result[0].unreadableFormat == .unknown)
        #expect(result[0].mediaSize == 16_000_000_000)
    }

    @Test func windowsAndLinuxPartitionsAreDetected() {
        let disks = [
            Self.whole("disk8"),
            Self.partition("disk8s1", kind: nil, content: "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"),
            Self.partition("disk8s2", kind: nil, content: "E3C9E316-0B5C-4DB8-817D-F92DF00215AE"),
            Self.partition("disk8s3", kind: nil, content: UnreadableMediaFormat.microsoftBasicDataGUID),
            Self.partition("disk8s4", kind: nil, content: UnreadableMediaFormat.linuxFileSystemGUID),
        ]
        let result = VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: [], physicalWholeDisk: { _ in nil })
        #expect(result.map(\.bsdName) == ["disk8s3", "disk8s4"], "EFI and Microsoft reserved partitions are helpers")
        #expect(result[0].unreadableFormat == .windows)
        #expect(result[1].unreadableFormat == .linux)
        #expect(result.allSatisfy { $0.isUnreadable })
        #expect(result.allSatisfy { !$0.isMountable })
        #expect(result[0].mediaName == "Flash Disk", "partitions inherit the media name of their disk")
        #expect(result[0].deviceProtocol == "USB")
    }

    @Test func internalDisksNeverAppear() {
        let disks = [Self.whole("disk0", protocol: "Apple Fabric", isInternal: true),
                     Self.partition("disk0s1", kind: nil, content: "69646961-6700-11AA-AA11-00306543ECAC", protocol: "Apple Fabric"),
                     Self.partition("disk0s3", kind: "apfs", content: "Apple_APFS_Recovery", volumeName: "Recovery", protocol: "Apple Fabric")]
        #expect(VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: [], physicalWholeDisk: { _ in nil }).isEmpty)
    }

    @Test func nextToMountedVolumesOnlyKnownVolumesAreListed() {
        let disks = [
            Self.whole("disk9"),
            Self.partition("disk9s1", kind: "exfat", content: "Microsoft Basic Data", volumeName: "MOUNTED", mounted: true),
            Self.partition("disk9s2", kind: "msdos", content: "Microsoft Basic Data", volumeName: "UNMOUNTED"),
            Self.partition("disk9s3", kind: nil, content: "Linux Filesystem"),
        ]
        let result = VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: ["disk9s1"], physicalWholeDisk: { _ in nil })
        #expect(result.map(\.bsdName) == ["disk9s2"])
    }

    @Test func lockedEncryptedAPFSVolumesGetThePadlockState() {
        let disks = [
            Self.whole("disk16", image: true),
            Self.partition("disk16s1", kind: nil, content: "Apple_APFS", image: true),
            DiskDescription(bsdName: "disk17", wholeDiskBSDName: "disk17", isWholeDisk: true, deviceProtocol: "Virtual Interface",
                            deviceModel: "Disk Image", mediaContent: "EF57347C-0000-11AA-AA11-00306543ECAC"),
            DiskDescription(bsdName: "disk17s1", wholeDiskBSDName: "disk17", deviceProtocol: "Virtual Interface", deviceModel: "Disk Image",
                            mediaContent: "41504653-0000-11AA-AA11-00306543ECAC", isEncrypted: true, volumeKind: "apfs", volumeName: "Secret",
                            isMountable: true, volumeUUID: "8d0b723c-09cb-4855-a2f5-b79ccd8c3cb6"),
        ]
        let physical: (String) -> String? = { name in name.hasPrefix("disk17") || name.hasPrefix("disk16") ? "disk16" : nil }
        let result = VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: [], physicalWholeDisk: physical,
                                                       lockedVolumeUUIDs: ["8D0B723C-09CB-4855-A2F5-B79CCD8C3CB6"])
        let locked = result.first { $0.bsdName == "disk17s1" }
        #expect(locked?.isLockedEncryptedVolume == true)
        #expect(locked?.isMountable == false, "locked volumes are unlocked, not mounted")
        #expect(locked?.isUnreadable == false)
        #expect(locked?.wholeDiskBSDName == "disk16")
        #expect(!result.contains { $0.bsdName == "disk17" }, "the synthesized APFS container is no leaf")
    }

    @Test func resultIsSortedNaturally() {
        let disks = [Self.whole("disk10", content: nil), Self.whole("disk9", content: nil), Self.whole("disk11", content: nil)]
        let result = VolumeRecordBuilder.unmountedDisks(disks, mountedBSDNames: [], physicalWholeDisk: { _ in nil })
        #expect(result.map(\.bsdName) == ["disk9", "disk10", "disk11"])
    }

    @Test func networkDisksAreIgnored() {
        var network = Self.whole("disk30", content: nil)
        network.isNetwork = true
        #expect(VolumeRecordBuilder.unmountedDisks([network], mountedBSDNames: [], physicalWholeDisk: { _ in nil }).isEmpty)
    }

    @Test func unreadableFormatFromPartitionTypeNames() {
        #expect(UnreadableMediaFormat(mediaContent: "Windows_NTFS") == .windows)
        #expect(UnreadableMediaFormat(mediaContent: "Microsoft Basic Data") == .windows)
        #expect(UnreadableMediaFormat(mediaContent: "0fc63daf-8483-4772-8e79-3d69d8477de4") == .linux)
        #expect(UnreadableMediaFormat(mediaContent: "Linux") == .linux)
        #expect(UnreadableMediaFormat(mediaContent: nil) == .unknown)
        #expect(UnreadableMediaFormat(mediaContent: "Apple_HFS") == .unknown)
    }
}
