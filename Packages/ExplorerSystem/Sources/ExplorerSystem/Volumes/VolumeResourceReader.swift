import ExplorerCore
import Foundation

/// The URL resource values of a volume root that the volume records use.
///
/// They are read once per mount (the record is cached per mount instance), never from timers,
/// so an idle volume receives no calls after the initial load (VIEWS-G260).
public struct VolumeResourceValues: Sendable, Hashable, Codable {
    /// `volumeNameKey`.
    public var name: String?
    /// `volumeLocalizedNameKey`.
    public var localizedName: String?
    /// `volumeLocalizedFormatDescriptionKey` ("APFS (Encrypted)", "MS-DOS (FAT32)").
    public var localizedFormatDescription: String?
    /// `volumeTypeNameKey` ("apfs").
    public var typeName: String?
    /// `volumeUUIDStringKey`.
    public var uuid: String?
    /// `volumeIsInternalKey`.
    public var isInternal: Bool?
    /// `volumeIsRemovableKey`.
    public var isRemovable: Bool?
    /// `volumeIsEjectableKey`.
    public var isEjectable: Bool?
    /// `volumeIsLocalKey`.
    public var isLocal: Bool?
    /// `volumeIsReadOnlyKey`.
    public var isReadOnly: Bool?
    /// `volumeIsRootFileSystemKey`.
    public var isRootFileSystem: Bool?
    /// `volumeIsBrowsableKey`.
    public var isBrowsable: Bool?
    /// `volumeIsEncryptedKey`.
    public var isEncrypted: Bool?
    /// `volumeIsJournalingKey`.
    public var isJournaling: Bool?
    /// `volumeSupportsCaseSensitiveNamesKey`.
    public var supportsCaseSensitiveNames: Bool?
    /// `volumeSupportsHardLinksKey`.
    public var supportsHardLinks: Bool?
    /// `volumeSupportsSymbolicLinksKey`.
    public var supportsSymbolicLinks: Bool?
    /// `volumeSupportsPersistentIDsKey`.
    public var supportsPersistentIDs: Bool?
    /// `volumeSupportsRenamingKey`.
    public var supportsRenaming: Bool?
    /// `volumeMaximumFileSizeKey`.
    public var maximumFileSize: Int64?
    /// `volumeCreationDateKey`.
    public var creationDate: Date?
    /// `volumeURLForRemountingKey` (network volumes).
    public var urlForRemounting: URL?
    /// `_PC_NAME_MAX` of the root in bytes.
    public var maximumNameLength: Int?

    public init(
        name: String? = nil, localizedName: String? = nil, localizedFormatDescription: String? = nil, typeName: String? = nil,
        uuid: String? = nil, isInternal: Bool? = nil, isRemovable: Bool? = nil, isEjectable: Bool? = nil, isLocal: Bool? = nil,
        isReadOnly: Bool? = nil, isRootFileSystem: Bool? = nil, isBrowsable: Bool? = nil, isEncrypted: Bool? = nil,
        isJournaling: Bool? = nil, supportsCaseSensitiveNames: Bool? = nil, supportsHardLinks: Bool? = nil,
        supportsSymbolicLinks: Bool? = nil, supportsPersistentIDs: Bool? = nil, supportsRenaming: Bool? = nil,
        maximumFileSize: Int64? = nil, creationDate: Date? = nil, urlForRemounting: URL? = nil, maximumNameLength: Int? = nil
    ) {
        self.name = name
        self.localizedName = localizedName
        self.localizedFormatDescription = localizedFormatDescription
        self.typeName = typeName
        self.uuid = uuid
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isLocal = isLocal
        self.isReadOnly = isReadOnly
        self.isRootFileSystem = isRootFileSystem
        self.isBrowsable = isBrowsable
        self.isEncrypted = isEncrypted
        self.isJournaling = isJournaling
        self.supportsCaseSensitiveNames = supportsCaseSensitiveNames
        self.supportsHardLinks = supportsHardLinks
        self.supportsSymbolicLinks = supportsSymbolicLinks
        self.supportsPersistentIDs = supportsPersistentIDs
        self.supportsRenaming = supportsRenaming
        self.maximumFileSize = maximumFileSize
        self.creationDate = creationDate
        self.urlForRemounting = urlForRemounting
        self.maximumNameLength = maximumNameLength
    }
}

/// Reads volume resource values and the important-usage capacity. Production:
/// ``SystemVolumeResourceReader``; tests inject counting fakes.
public protocol VolumeResourceReading: Sendable {
    /// The resource values of a mounted volume's root.
    func values(forVolumeAt mountPoint: URL) throws -> VolumeResourceValues
    /// `volumeAvailableCapacityForImportantUsageKey` (16–26 ms per call on APFS; local volumes only).
    func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64?
    /// Renames a volume through `setResourceValues` (`volumeNameKey` is settable).
    func setVolumeName(_ name: String, ofVolumeAt mountPoint: URL) throws
}

/// The production reader (`URL.resourceValues(forKeys:)` on fresh URLs).
public struct SystemVolumeResourceReader: VolumeResourceReading {
    public init() {}

    static let keys: Set<URLResourceKey> = [
        .volumeNameKey, .volumeLocalizedNameKey, .volumeLocalizedFormatDescriptionKey, .volumeTypeNameKey, .volumeUUIDStringKey,
        .volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey, .volumeIsReadOnlyKey,
        .volumeIsRootFileSystemKey, .volumeIsBrowsableKey, .volumeIsEncryptedKey, .volumeIsJournalingKey,
        .volumeSupportsCaseSensitiveNamesKey, .volumeSupportsHardLinksKey, .volumeSupportsSymbolicLinksKey,
        .volumeSupportsPersistentIDsKey, .volumeSupportsRenamingKey, .volumeMaximumFileSizeKey, .volumeCreationDateKey,
        .volumeURLForRemountingKey,
    ]

    public func values(forVolumeAt mountPoint: URL) throws -> VolumeResourceValues {
        let url = URL(fileURLWithPath: mountPoint.path, isDirectory: true)
        let values = try url.resourceValues(forKeys: Self.keys)
        let nameMax = pathconf(url.path, _PC_NAME_MAX)
        return VolumeResourceValues(
            name: values.volumeName, localizedName: values.volumeLocalizedName,
            localizedFormatDescription: values.volumeLocalizedFormatDescription, typeName: values.volumeTypeName,
            uuid: values.volumeUUIDString, isInternal: values.volumeIsInternal, isRemovable: values.volumeIsRemovable,
            isEjectable: values.volumeIsEjectable, isLocal: values.volumeIsLocal, isReadOnly: values.volumeIsReadOnly,
            isRootFileSystem: values.volumeIsRootFileSystem, isBrowsable: values.volumeIsBrowsable,
            isEncrypted: values.volumeIsEncrypted, isJournaling: values.volumeIsJournaling,
            supportsCaseSensitiveNames: values.volumeSupportsCaseSensitiveNames, supportsHardLinks: values.volumeSupportsHardLinks,
            supportsSymbolicLinks: values.volumeSupportsSymbolicLinks, supportsPersistentIDs: values.volumeSupportsPersistentIDs,
            supportsRenaming: values.volumeSupportsRenaming, maximumFileSize: values.volumeMaximumFileSize.map(Int64.init),
            creationDate: values.volumeCreationDate, urlForRemounting: values.volumeURLForRemounting,
            maximumNameLength: nameMax > 0 ? nameMax : nil
        )
    }

    public func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? {
        let url = URL(fileURLWithPath: mountPoint.path, isDirectory: true)
        return try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    public func setVolumeName(_ name: String, ofVolumeAt mountPoint: URL) throws {
        var url = URL(fileURLWithPath: mountPoint.path, isDirectory: true)
        var values = URLResourceValues()
        values.volumeName = name
        try url.setResourceValues(values)
    }
}
