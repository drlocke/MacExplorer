import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-006, VIEWS-G264: which mounts are volumes.
struct VolumeFilterTests {
    struct Case: Sendable, CustomStringConvertible {
        var entry: MountEntry
        var isBrowsable: Bool?
        var exclusion: VolumeFilter.Exclusion?
        var listedWithShowAll: Bool
        var description: String { entry.mountPoint }
    }

    static let cases: [Case] = [
        Case(entry: DeviceFixtures.startupMount, exclusion: nil, listedWithShowAll: true),
        Case(entry: DeviceFixtures.dataMount, exclusion: .systemHelperVolume, listedWithShowAll: true),
        Case(entry: DeviceFixtures.vmMount, exclusion: .systemHelperVolume, listedWithShowAll: true),
        Case(entry: MountEntry(mountPoint: "/System/Volumes/Preboot", mountedFrom: "/dev/disk3s2", fileSystemType: "apfs",
                               flags: [.local, .dontBrowse]), exclusion: .systemHelperVolume, listedWithShowAll: true),
        Case(entry: MountEntry(mountPoint: "/Volumes/Recovery", mountedFrom: "/dev/disk3s3", fileSystemType: "apfs",
                               flags: [.local, .dontBrowse]), exclusion: .systemHelperVolume, listedWithShowAll: true),
        Case(entry: DeviceFixtures.devMount, exclusion: .pseudoFileSystem, listedWithShowAll: false),
        Case(entry: DeviceFixtures.autoHome, exclusion: .automounter, listedWithShowAll: false),
        Case(entry: MountEntry(mountPoint: "/net", mountedFrom: "map -hosts", fileSystemType: "autofs", flags: [.automounted]),
             exclusion: .automounter, listedWithShowAll: false),
        Case(entry: MountEntry(mountPoint: "/Network/Servers", mountedFrom: "map auto_nfs", fileSystemType: "autofs", flags: []),
             exclusion: .automounter, listedWithShowAll: false),
        Case(entry: MountEntry(mountPoint: "/Volumes/.timemachine/nas/2026-09-01/Macintosh HD", mountedFrom: "/dev/disk9s2",
                               fileSystemType: "apfs", flags: [.local, .readOnly]), exclusion: .timeMachine, listedWithShowAll: true),
        Case(entry: MountEntry(mountPoint: "/Volumes/Hidden", mountedFrom: "/dev/disk7s1", fileSystemType: "apfs",
                               flags: [.local, .dontBrowse]), exclusion: .notBrowsable, listedWithShowAll: true),
        Case(entry: MountEntry(mountPoint: "/private/var/run/com.apple.security.cryptexd/mnt/x", mountedFrom: "/dev/disk5s1",
                               fileSystemType: "apfs", flags: [.local, .readOnly, .dontBrowse]), exclusion: .privateLocation, listedWithShowAll: true),
        Case(entry: MountEntry(mountPoint: "/Library/Developer/CoreSimulator/Volumes/iOS_23F77", mountedFrom: "/dev/disk7s1",
                               fileSystemType: "apfs", flags: [.local, .readOnly, .dontBrowse]), exclusion: .privateLocation, listedWithShowAll: true),
        Case(entry: DeviceFixtures.usbMount(), exclusion: nil, listedWithShowAll: true),
        Case(entry: DeviceFixtures.smbMount(), exclusion: nil, listedWithShowAll: true),
        Case(entry: DeviceFixtures.usbMount(name: "NoBrowse"), isBrowsable: false, exclusion: .notBrowsable, listedWithShowAll: true),
    ]

    @Test(arguments: cases)
    func exclusionTable(_ item: Case) {
        #expect(VolumeFilter.exclusion(for: item.entry, isBrowsable: item.isBrowsable) == item.exclusion)
        #expect(VolumeFilter.isListed(item.entry, isBrowsable: item.isBrowsable) == (item.exclusion == nil))
        #expect(VolumeFilter.isListed(item.entry, isBrowsable: item.isBrowsable, showsAllVolumes: true) == item.listedWithShowAll)
    }

    @Test func tableHasAtLeastTwelveCombinations() {
        #expect(Self.cases.count >= 12)
    }

    @Test func automounterPathsAreNeverTouched() {
        let mounts = [DeviceFixtures.autoHome, MountEntry(mountPoint: "/mnt/auto", mountedFrom: "map auto_x", fileSystemType: "autofs", flags: [])]
        #expect(VolumeFilter.isAutomounterPath("/net/server/share", mounts: mounts))
        #expect(VolumeFilter.isAutomounterPath("/Network/Servers/nas", mounts: mounts))
        #expect(VolumeFilter.isAutomounterPath("/mnt/auto/x", mounts: mounts))
        #expect(!VolumeFilter.isAutomounterPath("/Volumes/USB", mounts: mounts))
        #expect(!VolumeFilter.isAutomounterPath("/network", mounts: mounts))
    }

    @Test func pathPrefixesMatchWholeComponents() {
        #expect(VolumeFilter.isPath("/System/Volumes/Data", inside: "/System/Volumes"))
        #expect(!VolumeFilter.isPath("/System/VolumesX", inside: "/System/Volumes"))
        #expect(VolumeFilter.isPath("/net", inside: "/net"))
    }
}
