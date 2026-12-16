import DiskArbitration
import ExplorerCore
import Foundation

/// Decides whether a volume is a removable drive for the delete policy (DEVICES-G6).
public protocol RemovableDriveClassifying: Sendable {
    /// Whether Delete on this volume follows `files.trash.removableDrives`. Blocking.
    func isRemovableDrive(_ capability: VolumeCapability) -> Bool
}

/// DiskArbitration: removable media (`kDADiskDescriptionMediaRemovableKey`) on a local volume
/// that is not a disk image (protocol "Virtual Interface" with model "Disk Image"); SD cards in
/// built-in readers ("Secure Digital") count as removable, external SSDs and HDDs ("Removable
/// Media: Fixed") do not.
public struct DiskArbitrationDriveClassifier: RemovableDriveClassifying {
    public init() {}

    public func isRemovableDrive(_ capability: VolumeCapability) -> Bool {
        guard capability.isLocal, !capability.isNetwork else { return false }
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, URL(fileURLWithPath: capability.mountPoint, isDirectory: true) as CFURL),
              let description = DADiskCopyDescription(disk) as NSDictionary? else {
            return capability.isRemovable
        }
        let protocolName = description[kDADiskDescriptionDeviceProtocolKey as String] as? String
        let model = description[kDADiskDescriptionDeviceModelKey as String] as? String
        return Self.classify(
            mediaRemovable: description[kDADiskDescriptionMediaRemovableKey as String] as? Bool ?? capability.isRemovable,
            deviceProtocol: protocolName, deviceModel: model
        )
    }

    /// The pure rule (unit-tested): disk images are never removable drives, SD cards always are.
    public static func classify(mediaRemovable: Bool, deviceProtocol: String?, deviceModel: String?) -> Bool {
        if deviceProtocol == "Virtual Interface", deviceModel?.localizedCaseInsensitiveContains("Disk Image") == true { return false }
        if deviceProtocol == "Secure Digital" { return true }
        return mediaRemovable
    }
}

/// A classifier from a closure (tests, and volumes classified elsewhere).
public struct ClosureDriveClassifier: RemovableDriveClassifying {
    private let rule: @Sendable (VolumeCapability) -> Bool

    public init(_ rule: @escaping @Sendable (VolumeCapability) -> Bool) {
        self.rule = rule
    }

    public func isRemovableDrive(_ capability: VolumeCapability) -> Bool { rule(capability) }
}
