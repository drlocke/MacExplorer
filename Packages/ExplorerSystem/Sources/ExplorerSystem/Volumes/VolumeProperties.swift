import ExplorerCore
import Foundation

extension VolumeRecord {
    /// The property values of the This Mac Details columns and the details pane (DEV-004,
    /// Appendix C §C.1.18), from the cached record and capacity (no I/O).
    ///
    /// - Parameters:
    /// - Parameter capacity: The cached capacity (``VolumeCapacityCache``), else the listing's values.
    public func propertyValues(capacity: VolumeCapacity? = nil) -> [PropertyKey: PropertyValue] {
        var values: [PropertyKey: PropertyValue] = [
            .type: .string(VolumeNaming.propertiesType(for: self)),
            .mountPoint: .string(mountPoint.path),
            .isReadOnly: .bool(isReadOnly),
            .encryptionStatus: .string(isEncrypted ? "encrypted" : "notEncrypted"),
            .thisMacGroup: .string(isNetworkVolume ? "networkLocations" : "devicesAndDrives"),
        ]
        if let format = VolumeNaming.formatName(of: self) { values[.fileSystem] = .string(format) }
        if let device = bsdName { values[.device] = .string(device) }
        if let name = VolumeNaming.protocolName(of: self) { values[.protocol] = .string(name) }
        if let uuid { values[.volumeUUID] = .string(uuid) }
        if let capacity = capacity ?? self.capacity, capacity.total > 0 {
            values[.totalSize] = .size(capacity.total)
            values[.freeSpace] = .size(capacity.free)
            values[.percentFull] = .number(capacity.fractionUsed)
            if let purgeable = capacity.purgeable { values[.purgeableSpace] = .size(purgeable) }
        }
        return values
    }
}

extension VolumeCapacity {
    /// Below this fraction of free space the bar turns red (DEV-002).
    public static let lowSpaceFraction = 0.10

    /// Whether free space is below 10 % of the capacity (the bar uses `systemRed`).
    public var isLowOnSpace: Bool { total > 0 && Double(free) / Double(total) < Self.lowSpaceFraction }

    /// "N GB free of M GB" in the given units (D-02).
    public func freeOfTotalText(units: SizeFormatter.Units = .binary) -> String {
        SizeFormatter(units: units, locale: LocalizationOverride.formattingLocale).capacityString(free: free, total: total)
    }

    /// The tooltip lines: "N GB free of M GB", "12.3 GB available" (strictly free),
    /// "12.3 GB purgeable" (when known), and "Updated 7 minutes ago" for stale values.
    public func tooltipLines(units: SizeFormatter.Units = .binary, updated: Date? = nil, now: Date = Date()) -> [String] {
        let formatter = SizeFormatter(units: units, locale: LocalizationOverride.formattingLocale)
        var lines = [freeOfTotalText(units: units), loc("capacity.available \(formatter.string(fromByteCount: available))")]
        if let purgeable, purgeable > 0 { lines.append(loc("capacity.purgeable \(formatter.string(fromByteCount: purgeable))")) }
        if let updated, let text = CachedCapacity(total: total, available: available, availableForImportantUsage: availableForImportantUsage,
                                                  updated: updated).updatedText(now: now) {
            lines.append(text)
        }
        return lines
    }

    /// The accessibility value of the bar ("73 percent used").
    public var accessibilityValue: String {
        loc("capacity.percentUsed \(Int((fractionUsed * 100).rounded()))")
    }
}

extension DiscoveredHost {
    /// The property values of the Network Details columns and details pane (DEV-041,
    /// Appendix C: `networkCategory`, `workgroup`, `networkLocation`, `discoveryMethod`,
    /// `ipAddress`, `model`, `services`).
    public func propertyValues(style: AppSettings.NetworkPathStyle = .url) -> [PropertyKey: PropertyValue] {
        var values: [PropertyKey: PropertyValue] = [
            .networkCategory: .string(category.rawValue),
            .networkLocation: .string(networkLocation(style: style)),
            .discoveryMethod: .strings(discoveryMethods.sorted { $0.rawValue < $1.rawValue }.map(\.localizedTitle)),
            .services: .strings(serviceTypes),
        ]
        if let workgroup { values[.workgroup] = .string(workgroup) }
        if let address = addresses.sorted().first(where: { !$0.contains(":") }) ?? addresses.sorted().first { values[.ipAddress] = .string(address) }
        if let model { values[.model] = .string(model) }
        return values
    }
}

extension CloudItemState {
    /// The property values of cloud items (`cloudStatus`, `availabilityStatus`,
    /// `sharingStatus`, `sharedBy`, `lastEditedBy`, DEV-062, DEV-063, DEV-070).
    public var propertyValues: [PropertyKey: PropertyValue] {
        var values: [PropertyKey: PropertyValue] = [.cloudStatus: propertyValue, .availabilityStatus: propertyValue]
        if let sharing {
            values[.sharingStatus] = .string(sharing.sharingStatusID)
            if let by = sharing.sharedByText { values[.sharedBy] = .string(by) }
            if let editor = sharing.lastEditedByText { values[.lastEditedBy] = .string(editor) }
        }
        return values
    }
}
