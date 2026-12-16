import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-003, DEV-005, DEV-011, DEV-012, DEV-024, DEV-036, VIEW-113, PANE-078: names, type labels
/// and status texts of volumes, in English and German.
struct VolumeNamingTests {
    struct FallbackCase: Sendable, CustomStringConvertible {
        var kind: VolumeKind
        var optical: OpticalMediaKind?
        var english: String
        var german: String
        var description: String { "\(kind) \(optical?.rawValue ?? "")" }
    }

    static let fallbackCases: [FallbackCase] = [
        FallbackCase(kind: .internalDisk, english: "Local Disk", german: "Lokaler Datenträger"),
        FallbackCase(kind: .startup, english: "Local Disk", german: "Lokaler Datenträger"),
        FallbackCase(kind: .usbDrive, english: "USB Drive", german: "USB-Laufwerk"),
        FallbackCase(kind: .memoryCard, english: "Memory Card", german: "Speicherkarte"),
        FallbackCase(kind: .optical, optical: .dvd, english: "DVD Drive", german: "DVD-Laufwerk"),
        FallbackCase(kind: .optical, optical: .cd, english: "CD Drive", german: "CD-Laufwerk"),
        FallbackCase(kind: .optical, optical: .bluRay, english: "Blu-ray Drive", german: "Blu-ray-Laufwerk"),
        FallbackCase(kind: .diskImage, english: "Disk Image", german: "Festplattenimage"),
    ]

    /// The six fake volumes of DEV-003 (and the startup and Blu-ray variants) without a name.
    @Test(arguments: fallbackCases)
    func emptyNamesFallBackToTheTypeName(_ item: FallbackCase) {
        let volume = DeviceFixtures.record(item.kind, name: "", opticalMedia: item.optical)
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: volume) } == item.english)
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.displayName(for: volume) } == item.german)
    }

    @Test func namesAreNeverDriveLetters() {
        let volume = DeviceFixtures.record(.usbDrive, name: "KINGSTON", bsd: "disk4s1")
        let name = VolumeNaming.displayName(for: volume)
        #expect(name == "KINGSTON")
        #expect(!name.contains(":"))
        #expect(VolumeNaming.displayName(for: DeviceFixtures.record(.usbDrive, name: "  Spaced  ")) == "Spaced")
    }

    @Test func secondaryLineShowsTypeAndFormat() {
        var volume = DeviceFixtures.record(.usbDrive, name: "TEST", type: "exfat", removable: true)
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.secondaryLine(for: volume) } == "USB drive · ExFAT")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.secondaryLine(for: volume) } == "USB-Laufwerk · ExFAT")
        volume.formatDescription = "MS-DOS (FAT32)"
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.secondaryLine(for: volume) } == "USB drive · MS-DOS (FAT32)")
        let image = DeviceFixtures.record(.diskImage, name: "Installer", type: "hfs")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.secondaryLine(for: image) } == "Disk image")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.secondaryLine(for: image) } == "Festplattenimage")
        let unknown = DeviceFixtures.record(.externalDisk, name: "X", type: "")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.secondaryLine(for: unknown) } == "External disk")
    }

    @Test func tileTypesInBothLanguages() {
        let table: [(VolumeKind, OpticalMediaKind?, String, String)] = [
            (.startup, nil, "Local disk", "Lokaler Datenträger"), (.internalDisk, nil, "Local disk", "Lokaler Datenträger"),
            (.externalDisk, nil, "External disk", "Externer Datenträger"), (.usbDrive, nil, "USB drive", "USB-Laufwerk"),
            (.memoryCard, nil, "Memory card", "Speicherkarte"), (.diskImage, nil, "Disk image", "Festplattenimage"),
            (.network, nil, "Network volume", "Netzwerkvolume"), (.optical, .cd, "CD drive", "CD-Laufwerk"),
            (.optical, .dvd, "DVD drive", "DVD-Laufwerk"), (.optical, .bluRay, "Blu-ray drive", "Blu-ray-Laufwerk"),
        ]
        for (kind, optical, english, german) in table {
            let volume = DeviceFixtures.record(kind, name: "V", opticalMedia: optical)
            #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.tileTypeName(for: volume) } == english)
            #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.tileTypeName(for: volume) } == german)
        }
    }

    @Test func networkVolumesUseThePathStyle() {
        let volume = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", local: false,
                                           remount: URL(string: "smb://alex@nas.local/Photos"))
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: volume) } == "Photos on nas.local")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.displayName(for: volume) } == "Photos auf nas.local")
        let unc = VolumeNaming.Options(networkPathStyle: .unc)
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: volume, options: unc) } == "Photos (\\\\nas.local)")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.displayName(for: volume, options: unc) } == "Photos (\\\\nas.local)")
    }

    @Test func networkNameFallsBackToTheShareWhenTheServerIsUnknown() {
        let volume = DeviceFixtures.record(.network, name: "Share", type: "smbfs", local: false)
        #expect(VolumeNaming.displayName(for: volume) == "Share")
        #expect(VolumeNaming.shareName(of: DeviceFixtures.record(.network, name: "", type: "smbfs", mountPoint: "/Volumes/Public", local: false))
            == "Public")
        let encoded = DeviceFixtures.record(.network, name: "x", type: "smbfs", local: false, remount: URL(string: "smb://nas/My%20Photos"))
        #expect(VolumeNaming.shareName(of: encoded) == "My Photos")
    }

    @Test func mappingLabelsAreShownInBrackets() {
        let volume = DeviceFixtures.record(.network, name: "share", type: "smbfs", local: false, remount: URL(string: "smb://server/share"))
        let options = VolumeNaming.Options(networkPathStyle: .unc, mappingLabel: "Z:")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: volume, options: options) } == "share (\\\\server) (Z:)")
        let url = VolumeNaming.Options(networkPathStyle: .url, mappingLabel: "Z:")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: volume, options: url) } == "share on server (Z:)")
        #expect(VolumeNaming.displayName(for: volume, options: VolumeNaming.Options(mappingLabel: "  ")) == VolumeNaming.displayName(for: volume))
    }

    /// VIEW-113: "Macintosh HD (disk3s1)" and "Projects (nas.local)", computed without volume I/O.
    @Test func deviceIdentifiersAreAppendedWhenEnabled() {
        let options = VolumeNaming.Options(showsDeviceIdentifier: true)
        let local = DeviceFixtures.record(.startup, name: "Macintosh HD", bsd: "disk3s1")
        #expect(VolumeNaming.displayName(for: local, options: options) == "Macintosh HD (disk3s1)")
        #expect(VolumeNaming.displayName(for: local) == "Macintosh HD", "off by default")
        let network = DeviceFixtures.record(.network, name: "Projects", type: "smbfs", local: false,
                                            remount: URL(string: "smb://nas.local/Projects"))
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: network, options: options) } == "Projects (nas.local)")
        let uncWithIdentifier = VolumeNaming.Options(networkPathStyle: .unc, showsDeviceIdentifier: true)
        #expect(VolumeNaming.displayName(for: network, options: uncWithIdentifier) == "Projects (nas.local)")
        #expect(VolumeNaming.deviceIdentifier(of: network) == "nas.local")
        #expect(VolumeNaming.deviceIdentifier(of: local) == "disk3s1")
        let noDevice = DeviceFixtures.record(.other, name: "FUSE")
        #expect(VolumeNaming.displayName(for: noDevice, options: options) == "FUSE")
    }

    @Test func propertiesTypes() {
        let table: [(VolumeKind, String, String)] = [
            (.startup, "Internal Disk", "Interner Datenträger"), (.internalDisk, "Internal Disk", "Interner Datenträger"),
            (.usbDrive, "External Disk", "Externer Datenträger"), (.memoryCard, "External Disk", "Externer Datenträger"),
            (.externalDisk, "External Disk", "Externer Datenträger"), (.diskImage, "Disk Image", "Festplattenimage"),
            (.network, "Network Volume", "Netzwerkvolume"), (.optical, "Optical Disc", "Optisches Medium"),
        ]
        for (kind, english, german) in table {
            let volume = DeviceFixtures.record(kind, name: "V")
            #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.propertiesType(for: volume) } == english)
            #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.propertiesType(for: volume) } == german)
        }
    }

    @Test func formatNamesOfFileSystemTypes() {
        let table: [(String, String?)] = [
            ("apfs", "APFS"), ("hfs", "Mac OS Extended"), ("msdos", "MS-DOS (FAT)"), ("exfat", "ExFAT"), ("ntfs", "NTFS"),
            ("smbfs", "SMB"), ("nfs", "NFS"), ("webdav", "WebDAV"), ("afpfs", "AFP"), ("ftp", "FTP"), ("cd9660", "ISO 9660"),
            ("udf", "UDF"), ("", nil), ("zfs", "zfs"), ("APFS", "APFS"),
        ]
        for (type, expected) in table { #expect(VolumeNaming.formatName(fileSystemType: type) == expected, "\(type)") }
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.formatName(fileSystemType: "cddafs") } == "Audio CD")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.formatName(fileSystemType: "cddafs") } == "Audio-CD")
    }

    @Test func protocolNames() {
        let smb = DeviceFixtures.record(.network, name: "s", type: "smbfs", local: false, remount: URL(string: "smb://h/s"))
        #expect(VolumeNaming.protocolName(of: smb) == "SMB")
        let dav = DeviceFixtures.record(.network, name: "d", type: "webdav", local: false, remount: URL(string: "https://h/d"))
        #expect(VolumeNaming.protocolName(of: dav) == "WebDAV")
        let nfs = DeviceFixtures.record(.network, name: "n", type: "nfs", local: false)
        #expect(VolumeNaming.protocolName(of: nfs) == "NFS")
        let ftp = DeviceFixtures.record(.network, name: "f", type: "ftp", local: false, remount: URL(string: "ftp://h/"))
        #expect(VolumeNaming.protocolName(of: ftp) == "FTP")
        let afp = DeviceFixtures.record(.network, name: "a", type: "afpfs", local: false)
        #expect(VolumeNaming.protocolName(of: afp) == "AFP")
        let image = DeviceFixtures.record(.diskImage, name: "i", protocol: "Virtual Interface")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.protocolName(of: image) } == "Disk Image")
        let usb = DeviceFixtures.record(.usbDrive, name: "u", protocol: "USB")
        #expect(VolumeNaming.protocolName(of: usb) == "USB")
    }

    @Test func symbolsOfVolumeKinds() {
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.usbDrive, name: "u")) == "externaldrive")
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.memoryCard, name: "c")) == "sdcard")
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.optical, name: "o")) == "opticaldisc")
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.network, name: "n", local: false)) == "server.rack")
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.startup, name: "s")) == "internaldrive")
        #expect(VolumeNaming.symbolName(for: DeviceFixtures.record(.diskImage, name: "i")) == "externaldrive")
    }

    @Test func statusTexts() {
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.notMountedStatus } == "Not mounted")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.notMountedStatus } == "Nicht aktiviert")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.readOnlyStatus } == "Read-only volume")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.readOnlyStatus } == "Schreibgeschütztes Volume")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.unreadableTitle } == "This disk isn’t readable by macOS")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.unreadableTitle } == "Dieses Volume kann von macOS nicht gelesen werden")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.unreadableDetail(.windows) } == "Windows partition (NTFS, ReFS or BitLocker)")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.unreadableDetail(.windows) } == "Windows-Partition (NTFS, ReFS oder BitLocker)")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.unreadableDetail(.linux) } == "Linux file system")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.unreadableDetail(.linux) } == "Linux-Dateisystem")
        #expect(VolumeNaming.unreadableDetail(.unknown) == nil)
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.bitLockerLabel } == "BitLocker-encrypted (not supported on macOS)")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.bitLockerLabel } == "Mit BitLocker verschlüsselt (von macOS nicht unterstützt)")
    }

    @Test func unmountedDiskNames() {
        #expect(VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk5s1", volumeName: "BACKUP", mediaName: "Flash")) == "BACKUP")
        #expect(VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk5", mediaName: "SanDisk Ultra")) == "SanDisk Ultra")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk6", opticalMedia: .dvd)) }
            == "DVD Drive")
        #expect(LocalizationOverride.withLanguage("en") { VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk7", isDiskImage: true)) }
            == "Disk Image")
        #expect(LocalizationOverride.withLanguage("de") {
            VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk8", deviceProtocol: "Secure Digital"))
        } == "Speicherkarte")
        #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.displayName(for: UnmountedDisk(bsdName: "disk9")) } == "USB-Laufwerk")
    }
}
