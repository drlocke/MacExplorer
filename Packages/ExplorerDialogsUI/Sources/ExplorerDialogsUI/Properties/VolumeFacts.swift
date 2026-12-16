import ExplorerCore
import ExplorerSystem
import Foundation

// MARK: - Disks (Tools and Hardware tabs)

/// One physical disk behind a volume, for Properties ▸ Hardware and ▸ Tools (PANE-148, PANE-149,
/// DEV-022): the DiskArbitration description plus what `diskutil info -plist` and System
/// Information add (S.M.A.R.T. status, solid state, TRIM).
public nonisolated struct VolumeDiskFacts: Hashable, Sendable, Identifiable {
    /// What kind of medium the disk is.
    public enum MediaType: String, Hashable, Sendable, CaseIterable {
        /// Flash storage (SSD, NVMe, USB flash).
        case solidState
        /// A spinning disk.
        case hardDisk
        /// An attached disk image.
        case diskImage
        /// A CD, DVD or Blu-ray disc.
        case optical
        /// The system does not say.
        case unknown
    }

    /// The S.M.A.R.T. status (`diskutil info` ▸ SMART Status).
    public enum SMARTStatus: Hashable, Sendable {
        /// "Verified".
        case verified
        /// "Failing": the disk reports a hardware problem.
        case failing
        /// "Not Supported" (USB bridges, disk images).
        case notSupported
        /// Any other text, shown as reported.
        case other(String)

        /// Maps the `diskutil` value.
        public init(diskutilValue: String) {
            switch diskutilValue.trimmingCharacters(in: .whitespaces).lowercased() {
            case "verified": self = .verified
            case "failing": self = .failing
            case "not supported", "notsupported": self = .notSupported
            default: self = .other(diskutilValue)
            }
        }
    }

    /// The BSD name of the whole disk ("disk4").
    public var bsdName: String
    /// The medium type.
    public var mediaType: MediaType
    /// The vendor ("Apple", "SanDisk"), when the device reports one.
    public var vendor: String?
    /// The model ("Disk Image", "Cruzer Blade", "APPLE SSD AP2048Z").
    public var model: String?
    /// How the disk is attached ("USB", "Thunderbolt", "PCI-Express", "Apple Fabric", "Disk Image").
    public var connection: String?
    /// The controller the disk hangs off (DiskArbitration bus name).
    public var bus: String?
    /// The medium's name.
    public var mediaName: String?
    /// The medium's size in bytes.
    public var mediaSize: Int64?
    /// Whether the medium is removable.
    public var isRemovable: Bool
    /// Whether the device is internal.
    public var isInternal: Bool
    /// The S.M.A.R.T. status, `nil` when unknown.
    public var smartStatus: SMARTStatus?
    /// The partition scheme as DiskArbitration names it ("GUID_partition_scheme").
    public var partitionScheme: String?
    /// Whether TRIM is enabled for the disk (System Information), `nil` when unknown.
    public var supportsTRIM: Bool?

    /// Facts of one disk.
    public init(bsdName: String, mediaType: MediaType, vendor: String? = nil, model: String? = nil, connection: String? = nil, bus: String? = nil,
                mediaName: String? = nil, mediaSize: Int64? = nil, isRemovable: Bool = false, isInternal: Bool = false,
                smartStatus: SMARTStatus? = nil, partitionScheme: String? = nil, supportsTRIM: Bool? = nil) {
        self.bsdName = bsdName
        self.mediaType = mediaType
        self.vendor = vendor
        self.model = model
        self.connection = connection
        self.bus = bus
        self.mediaName = mediaName
        self.mediaSize = mediaSize
        self.isRemovable = isRemovable
        self.isInternal = isInternal
        self.smartStatus = smartStatus
        self.partitionScheme = partitionScheme
        self.supportsTRIM = supportsTRIM
    }

    public var id: String { bsdName }

    /// The name of the disk in the Hardware list: the media name, else the model, else the BSD name.
    public var displayName: String {
        for candidate in [mediaName, model] {
            if let candidate, !candidate.isEmpty { return candidate }
        }
        return bsdName
    }
}

/// What `diskutil info -plist <disk>` adds to the DiskArbitration description.
public nonisolated struct DiskutilInfo: Hashable, Sendable {
    /// `SMARTStatus`.
    public var smartStatus: String?
    /// `SolidState`.
    public var isSolidState: Bool?
    /// `BusProtocol` ("USB", "Disk Image", "Apple Fabric").
    public var busProtocol: String?
    /// `Content` of a whole disk: the partition scheme.
    public var content: String?
    /// `MediaName`.
    public var mediaName: String?

    /// Info.
    public init(smartStatus: String? = nil, isSolidState: Bool? = nil, busProtocol: String? = nil, content: String? = nil, mediaName: String? = nil) {
        self.smartStatus = smartStatus
        self.isSolidState = isSolidState
        self.busProtocol = busProtocol
        self.content = content
        self.mediaName = mediaName
    }
}

/// Builds ``VolumeDiskFacts`` from the tools' output. The parsing is pure, so tests feed it
/// recorded output.
public nonisolated enum VolumeHardwareReader {
    /// `diskutil`.
    static let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")
    /// `system_profiler` (TRIM support).
    static let systemProfiler = URL(fileURLWithPath: "/usr/sbin/system_profiler")

    /// Parses `diskutil info -plist` output; `nil` for anything else.
    public static func diskutilInfo(from data: Data) -> DiskutilInfo? {
        guard let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        func text(_ key: String) -> String? {
            guard let value = (object[key] as? String)?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
            return value
        }
        return DiskutilInfo(smartStatus: text("SMARTStatus"), isSolidState: object["SolidState"] as? Bool, busProtocol: text("BusProtocol"),
                            content: text("Content"), mediaName: text("MediaName"))
    }

    /// The TRIM support per BSD name from `system_profiler SPNVMeDataType SPSerialATADataType -json`
    /// (`spnvme_trim_support` / `spsata_trim_support`: "Yes" or "No").
    public static func trimSupport(fromSystemProfilerJSON data: Data) -> [String: Bool] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var result: [String: Bool] = [:]
        func visit(_ value: Any) {
            if let items = value as? [Any] {
                items.forEach(visit)
                return
            }
            guard let item = value as? [String: Any] else { return }
            if let name = item["bsd_name"] as? String {
                let flag = (item["spnvme_trim_support"] ?? item["spsata_trim_support"]) as? String
                if let flag { result[name] = flag.caseInsensitiveCompare("yes") == .orderedSame }
            }
            if let children = item["_items"] { visit(children) }
        }
        for key in ["SPNVMeDataType", "SPSerialATADataType"] {
            if let section = object[key] { visit(section) }
        }
        return result
    }

    /// The whole disk of a partition ("disk4s1" → "disk4").
    public static func wholeDiskName(of bsdName: String) -> String? {
        guard bsdName.hasPrefix("disk") else { return nil }
        let digits = bsdName.dropFirst(4).prefix { $0.isNumber }
        return digits.isEmpty ? nil : "disk" + digits
    }

    /// The facts of one whole disk.
    public static func facts(bsdName: String, description: DiskDescription?, info: DiskutilInfo?, mediumType: MediumType,
                             trim: Bool?) -> VolumeDiskFacts {
        let isImage = description?.isDiskImage == true || info?.busProtocol?.caseInsensitiveCompare("Disk Image") == .orderedSame
        let mediaType: VolumeDiskFacts.MediaType
        if isImage {
            mediaType = .diskImage
        } else if description?.opticalMedia != nil {
            mediaType = .optical
        } else {
            switch mediumType {
            case .solidState: mediaType = .solidState
            case .rotational: mediaType = .hardDisk
            case .unknown:
                switch info?.isSolidState {
                case true?: mediaType = .solidState
                case false?: mediaType = .hardDisk
                case nil: mediaType = .unknown
                }
            }
        }
        var connection = info?.busProtocol ?? description?.deviceProtocol
        if isImage { connection = "Disk Image" }
        let scheme = [info?.content, description?.mediaContent].compactMap { $0 }.first { $0.hasSuffix("_partition_scheme") }
        return VolumeDiskFacts(
            bsdName: bsdName, mediaType: mediaType, vendor: description?.deviceVendor ?? (isImage ? "Apple" : nil),
            model: description?.deviceModel, connection: connection, bus: description?.busName,
            mediaName: description?.mediaName ?? info?.mediaName, mediaSize: description?.mediaSize,
            isRemovable: description?.isRemovable ?? false, isInternal: description?.isInternal ?? false,
            smartStatus: info?.smartStatus.map(VolumeDiskFacts.SMARTStatus.init(diskutilValue:)), partitionScheme: scheme,
            supportsTRIM: isImage ? nil : trim
        )
    }
}

// MARK: - Sharing (Sharing tab)

/// The network sharing state of a folder or volume root (PANE-137, DEV-056).
public nonisolated struct FolderSharingState: Hashable, Sendable {
    /// Whether File Sharing (SMB) is on.
    public var isFileSharingOn: Bool
    /// The share point of the folder, `nil` when it is not shared.
    public var sharePoint: SharePoint?
    /// This Mac's local host name ("Alexs-Mac", without `.local`).
    public var localHostName: String?

    /// A state.
    public init(isFileSharingOn: Bool, sharePoint: SharePoint?, localHostName: String?) {
        self.isFileSharingOn = isFileSharingOn
        self.sharePoint = sharePoint
        self.localHostName = localHostName
    }

    /// Whether the folder is shared.
    public var isShared: Bool { sharePoint != nil }

    /// The network path `smb://<LocalHostName>.local/<share>` of a shared folder.
    public var networkPath: URL? {
        guard let sharePoint, let host = localHostName, !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "smb"
        components.host = host.hasSuffix(".local") ? host : host + ".local"
        components.path = "/" + sharePoint.name
        return components.url
    }
}

// MARK: - Spotlight attributes (Details ▸ More (Spotlight))

/// A raw Spotlight value (`MDItemCopyAttribute`).
public nonisolated enum SpotlightRawValue: Hashable, Sendable {
    case text(String)
    case number(Double)
    case date(Date)
    case flag(Bool)
    case list([SpotlightRawValue])
}

/// One `kMDItem*` attribute of an item (PANE-127: Details ▸ More (Spotlight)).
public nonisolated struct SpotlightAttribute: Hashable, Sendable, Identifiable {
    /// The attribute name ("kMDItemCodecs").
    public var name: String
    /// The value.
    public var value: SpotlightRawValue

    /// An attribute.
    public init(name: String, value: SpotlightRawValue) {
        self.name = name
        self.value = value
    }

    public var id: String { name }
}
