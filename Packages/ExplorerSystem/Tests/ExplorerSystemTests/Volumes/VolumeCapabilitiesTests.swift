import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-009, DEV-010, DEV-012, DEV-016, DEV-017, DEV-024, DEV-027, DEV-054, DEV-171, DEVICES-G6,
/// DEVICES-G12: what the commands may do with a volume.
struct VolumeCapabilitiesTests {
    @Test func startupVolumeOffersNoFormatEncryptOrEject() {
        let startup = DeviceFixtures.record(.startup, name: "Macintosh HD", bsd: "disk3s5")
        let capabilities = startup.capabilities
        #expect(capabilities.isBoot)
        #expect(!capabilities.isEjectable, "the internal startup volume has no ⏏ button")
        #expect(!capabilities.isFormattable)
        #expect(capabilities.encryption == .unavailable, "FileVault settings instead")
        #expect(capabilities.isRenamable, "renaming asks for administrator rights")
        #expect(!capabilities.canIgnoreOwnership)
        #expect(!capabilities.supportsEjectForWindows)
        #expect(capabilities.canVerify)
        #expect(capabilities.supportsTrash)
        #expect(!capabilities.isRemovableForDeletePolicy)
    }

    @Test func removableFATDriveOffersEjectForWindows() {
        let fat = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "msdos", bsd: "disk4s1", removable: true, ejectable: true)
        let capabilities = fat.capabilities
        #expect(capabilities.isEjectable)
        #expect(capabilities.supportsEjectForWindows)
        #expect(capabilities.isFormattable)
        #expect(capabilities.isRenamable)
        #expect(capabilities.encryption == .unavailable)
        #expect(capabilities.isRemovableForDeletePolicy)
        let exfat = DeviceFixtures.record(.usbDrive, name: "X", type: "exfat", removable: true, ejectable: true)
        #expect(exfat.capabilities.supportsEjectForWindows)
        let apfs = DeviceFixtures.record(.usbDrive, name: "X", type: "apfs", removable: true, ejectable: true)
        #expect(!apfs.capabilities.supportsEjectForWindows, "not on APFS")
    }

    @Test func encryptionCommandsByFileSystem() {
        #expect(DeviceFixtures.record(.externalDisk, name: "A", type: "apfs").capabilities.encryption == .encrypt)
        #expect(DeviceFixtures.record(.externalDisk, name: "A", type: "apfs", encrypted: true).capabilities.encryption == .decrypt)
        #expect(DeviceFixtures.record(.externalDisk, name: "H", type: "hfs").capabilities.encryption == .requiresErase)
        #expect(DeviceFixtures.record(.externalDisk, name: "E", type: "exfat").capabilities.encryption == .unavailable)
        #expect(DeviceFixtures.record(.externalDisk, name: "R", type: "apfs", readOnly: true).capabilities.encryption == .unavailable)
        #expect(DeviceFixtures.record(.network, name: "N", type: "smbfs", local: false).capabilities.encryption == .unavailable)
        #expect(DeviceFixtures.record(.optical, name: "O", type: "udf").capabilities.encryption == .unavailable)
    }

    @Test func networkVolumesCannotBeRenamedOrFormattedAndHaveNoTrash() {
        let share = DeviceFixtures.record(.network, name: "share", type: "smbfs", local: false, remount: URL(string: "smb://s/share"))
        let capabilities = share.capabilities
        #expect(capabilities.isNetwork)
        #expect(capabilities.isEjectable)
        #expect(!capabilities.isRenamable)
        #expect(!capabilities.isFormattable)
        #expect(!capabilities.supportsTrash)
        #expect(!capabilities.canVerify)
        #expect(!capabilities.isRemovableForDeletePolicy)
    }

    @Test func readOnlyVolumesDisableWritingCommands() {
        let iso = DeviceFixtures.record(.optical, name: "ISO", type: "cd9660", readOnly: true, opticalMedia: .cd)
        let capabilities = iso.capabilities
        #expect(!capabilities.isWritable)
        #expect(!capabilities.isRenamable)
        #expect(!capabilities.supportsTrash)
        #expect(!capabilities.isFormattable)
        #expect(capabilities.isOptical)
        #expect(capabilities.isEjectable)
        #expect(!capabilities.canVerify)
        let ntfs = DeviceFixtures.record(.externalDisk, name: "WIN", type: "ntfs", readOnly: true)
        #expect(!ntfs.capabilities.isWritable)
        #expect(!ntfs.capabilities.isRenamable)
    }

    @Test func diskImagesAreEjectableButNotRemovableForTheDeletePolicy() {
        let image = DeviceFixtures.record(.diskImage, name: "Installer", type: "hfs")
        #expect(image.capabilities.isDiskImage)
        #expect(image.capabilities.isEjectable)
        #expect(!image.capabilities.isRemovableForDeletePolicy)
        #expect(image.capabilities.encryption == .requiresErase)
    }

    @Test func dcimFolderOffersImport() {
        #expect(DeviceFixtures.record(.memoryCard, name: "EOS", type: "exfat", dcim: true).capabilities.hasDCIM)
        #expect(!DeviceFixtures.record(.usbDrive, name: "DATA", type: "exfat").capabilities.hasDCIM)
    }

    @Test func ignoreOwnershipOnlyOnExternalAPFSAndHFS() {
        #expect(DeviceFixtures.record(.externalDisk, name: "A", type: "apfs").capabilities.canIgnoreOwnership)
        #expect(DeviceFixtures.record(.usbDrive, name: "H", type: "hfs").capabilities.canIgnoreOwnership)
        #expect(DeviceFixtures.record(.diskImage, name: "I", type: "hfs").capabilities.canIgnoreOwnership)
        #expect(!DeviceFixtures.record(.usbDrive, name: "F", type: "msdos").capabilities.canIgnoreOwnership)
        #expect(!DeviceFixtures.record(.internalDisk, name: "I", type: "apfs").capabilities.canIgnoreOwnership)
        #expect(!DeviceFixtures.record(.startup, name: "S").capabilities.canIgnoreOwnership)
    }

    @Test func internalVolumesOfTheStartupContainerCannotBeFormatted() {
        let work = DeviceFixtures.record(.internalDisk, name: "Work", type: "apfs", bsd: "disk3s7")
        #expect(work.capabilities.isFormattable, "without the container rule")
        #expect(!VolumeCapabilities(work, startupContainer: "disk3").isFormattable)
        #expect(VolumeCapabilities(work, startupContainer: "disk5").isFormattable)
        let helper = DeviceFixtures.record(.internalDisk, name: "Preboot", mountPoint: "/System/Volumes/Preboot")
        #expect(!helper.capabilities.isFormattable)
        let recovery = DeviceFixtures.record(.internalDisk, name: "Recovery", mountPoint: "/Volumes/Recovery")
        #expect(!recovery.capabilities.isFormattable)
    }

    @Test func ejectableFollowsTheNavigationPaneRule() {
        // ejectable = volumeIsEjectable || volumeIsRemovable || !volumeIsLocal || an external
        // device, as in Finder (DEV-009)
        #expect(DeviceFixtures.record(.externalDisk, name: "E", ejectable: true).capabilities.isEjectable)
        #expect(DeviceFixtures.record(.externalDisk, name: "R", removable: true).capabilities.isEjectable)
        #expect(!DeviceFixtures.record(.internalDisk, name: "I").capabilities.isEjectable)
        #expect(!DeviceFixtures.record(.other, name: "O").capabilities.isEjectable)
        #expect(DeviceFixtures.record(.externalDisk, name: "F").capabilities.isEjectable,
                "an external disk whose media reports fixed and not ejectable (USB SSD enclosures)")
    }

    @Test func opticalVolumesCannotBeRenamed() {
        #expect(!DeviceFixtures.record(.optical, name: "DVD", type: "udf").capabilities.isRenamable)
    }
}
