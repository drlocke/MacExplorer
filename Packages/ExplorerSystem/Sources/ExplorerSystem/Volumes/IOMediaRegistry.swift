import ExplorerCore
import Foundation
import IOKit
import IOKit.storage

/// The physical medium type of a disk (VIEWS-G262).
public enum MediumType: String, Sendable, Hashable, Codable {
    /// A spinning disk.
    case rotational
    /// Flash storage.
    case solidState
    /// The IORegistry does not say (virtual disks, card readers, network).
    case unknown
}

/// IORegistry lookups for storage media. They read kernel data only (no device I/O), so they are
/// safe for sleeping disks. Production: ``IOMediaRegistry``; tests inject fixed answers.
public protocol IOMediaProbing: Sendable {
    /// The medium type of the device behind a BSD name ("disk4s1").
    func mediumType(bsdName: String) -> MediumType
    /// The BSD name of the physical whole disk that holds a volume: for APFS volumes the disk
    /// below the synthesized container ("disk3s5" → "disk0", an APFS image volume "disk17s1" →
    /// "disk16"), otherwise the whole disk of the partition. `nil` when unknown.
    func physicalWholeDisk(bsdName: String) -> String?
}

/// IORegistry access for storage media.
public struct IOMediaRegistry: IOMediaProbing {
    public init() {}

    /// The IOKit "Device Characteristics" ▸ "Medium Type" of the block storage device above the
    /// medium ("Rotational" / "Solid State").
    public func mediumType(bsdName: String) -> MediumType {
        guard let media = Self.media(bsdName: bsdName) else { return .unknown }
        defer { IOObjectRelease(media) }
        let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        guard let value = IORegistryEntrySearchCFProperty(media, kIOServicePlane, "Device Characteristics" as CFString,
                                                          kCFAllocatorDefault, options),
            let characteristics = value as? [String: Any],
            let medium = characteristics["Medium Type"] as? String
        else { return .unknown }
        return Self.mediumType(named: medium)
    }

    /// Maps the IOKit medium type name.
    static func mediumType(named name: String) -> MediumType {
        switch name {
        case "Rotational": .rotational
        case "Solid State": .solidState
        default: .unknown
        }
    }

    public func physicalWholeDisk(bsdName: String) -> String? {
        guard let media = Self.media(bsdName: bsdName) else { return DiskDescriptionDecoder.wholeDiskName(of: bsdName) }
        var current = media
        IOObjectRetain(current)
        var topmostWhole: String?
        // Walk up the service plane; the last whole IOMedia with a BSD name is the physical disk.
        while true {
            if IOObjectConformsTo(current, "IOMedia") != 0,
               let whole = IORegistryEntryCreateCFProperty(current, "Whole" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Bool, whole,
               let name = IORegistryEntryCreateCFProperty(current, "BSD Name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String {
                topmostWhole = name
            }
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            guard status == KERN_SUCCESS, parent != IO_OBJECT_NULL else { break }
            current = parent
        }
        IOObjectRelease(media)
        return topmostWhole ?? DiskDescriptionDecoder.wholeDiskName(of: bsdName)
    }

    /// The IOMedia object of a BSD name (retained; the caller releases it).
    private static func media(bsdName: String) -> io_service_t? {
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else { return nil }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        return media == IO_OBJECT_NULL ? nil : media
    }

    /// The BSD names of every IOMedia object (whole disks and partitions).
    public static func bsdNames() -> [String] {
        guard let matching = IOServiceMatching("IOMedia") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names: [String] = []
        while case let service = IOIteratorNext(iterator), service != IO_OBJECT_NULL {
            if let value = IORegistryEntryCreateCFProperty(service, "BSD Name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String {
                names.append(value)
            }
            IOObjectRelease(service)
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
