import Darwin
import ExplorerCore
import Foundation

/// The T2 details of an item (VIEWS-G271, Appendix C §C.0.3): one cheap per-item read each,
/// loaded for visible rows only and never during the enumeration itself.
public struct ItemDetailKeys: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// Localized display names of system folders, `.localized` bundles and apps (NAV-003,
    /// DEV-115). Never on network volumes.
    public static let localizedName = ItemDetailKeys(rawValue: 1 << 0)
    /// Finder tags (`com.apple.metadata:_kMDItemUserTags`).
    public static let tags = ItemDetailKeys(rawValue: 1 << 1)
    /// The quarantine flag (attribute letter Q) and its properties (DEV-169).
    public static let quarantine = ItemDetailKeys(rawValue: 1 << 2)
    /// "Where from" (`kMDItemWhereFroms`, DEV-169).
    public static let whereFrom = ItemDetailKeys(rawValue: 1 << 3)
    /// Extended attributes beyond the standard ones (attribute letter X, DEV-172).
    public static let extendedAttributes = ItemDetailKeys(rawValue: 1 << 4)
    /// ACL presence ("+" in the permissions column, DEV-157).
    public static let accessControlList = ItemDetailKeys(rawValue: 1 << 5)
    /// Symbolic link and alias targets and the link status (DEV-176, DEV-179). Local volumes
    /// only unless the caller forces it; aliases resolve without UI and without mounting.
    public static let linkTarget = ItemDetailKeys(rawValue: 1 << 6)
    /// iCloud Drive / File Provider status (Appendix C `cloudStatus`).
    public static let cloudStatus = ItemDetailKeys(rawValue: 1 << 7)
    /// Excluded from Time Machine (attribute letter E).
    public static let excludedFromBackup = ItemDetailKeys(rawValue: 1 << 8)
    /// The `com.apple.rootless` probe of "protected operating system files" (VIEW-110), local only.
    public static let protectedAttribute = ItemDetailKeys(rawValue: 1 << 9)
    /// The address of an internet shortcut (Appendix C `url`, DEV-180).
    public static let internetShortcut = ItemDetailKeys(rawValue: 1 << 10)
    /// Partial downloads: the Safari bundle's recorded progress (MAC-G052).
    public static let partialDownload = ItemDetailKeys(rawValue: 1 << 11)

    /// Every detail.
    public static let all: ItemDetailKeys = [
        .localizedName, .tags, .quarantine, .whereFrom, .extendedAttributes, .accessControlList, .linkTarget, .cloudStatus,
        .excludedFromBackup, .protectedAttribute, .internetShortcut, .partialDownload,
    ]

    /// The details that the network and slow-volume policy never loads implicitly
    /// (VIEWS-G271 rules: display names are file names, links resolve when opened).
    public static let localOnly: ItemDetailKeys = [.localizedName, .linkTarget, .protectedAttribute]

    /// The details a column or badge needs (Appendix C sources of the T2 properties).
    public static func keys(for properties: Set<PropertyKey>) -> ItemDetailKeys {
        var keys: ItemDetailKeys = []
        for property in properties {
            switch property {
            case .name: keys.insert(.localizedName)
            case .tags: keys.insert(.tags)
            case .whereFrom: keys.formUnion([.whereFrom, .quarantine])
            case .dateDownloaded: keys.insert(.quarantine)
            case .attributes: keys.formUnion([.quarantine, .extendedAttributes, .excludedFromBackup, .cloudStatus])
            case .permissions: keys.insert(.accessControlList)
            case .linkTarget, .linkStatus: keys.insert(.linkTarget)
            // The Status column also shows "Incomplete download" with a Safari bundle's
            // progress (MAC-G052); the read is skipped for every other item.
            case .cloudStatus, .availabilityStatus: keys.formUnion([.cloudStatus, .partialDownload])
            case .url: keys.insert(.internetShortcut)
            default: break
            }
        }
        return keys
    }
}

/// Loaded T2 details; ``apply(to:)`` merges them into a ``FileItem`` snapshot.
public struct ItemDetails: Sendable, Hashable {
    /// The keys that were requested and attempted.
    public var loadedKeys: ItemDetailKeys = []
    /// The localized display name, when the item has one.
    public var localizedDisplayName: String?
    public var tags: [FinderTag]?
    public var isQuarantined: Bool?
    public var quarantine: QuarantineInfo?
    public var whereFrom: [String]?
    /// Extended attribute names beyond ``ExtendedAttributes/standardNames``.
    public var customAttributeNames: [String]?
    public var hasACL: Bool?
    /// The raw `readlink` value of a symbolic link.
    public var linkDestination: String?
    /// The resolved absolute target of a symbolic link or alias.
    public var linkTarget: URL?
    /// The target does not resolve (broken symlink or alias, DEV-178).
    public var isLinkBroken: Bool?
    /// Whether the (resolved) link target is a folder.
    public var linkTargetIsDirectory: Bool?
    public var cloudStatus: CloudItemStatus?
    public var isExcludedFromBackup: Bool?
    public var isProtected: Bool?
    public var internetShortcutURL: URL?
    public var partialDownload: PartialDownloadDetector.BundleProgress?

    public init() {}

    /// Applies the loaded values to `item`; values that were not loaded keep the item's state.
    public func apply(to item: inout FileItem) {
        if let localizedDisplayName { item.displayName = localizedDisplayName }
        if let tags { item.tags = tags }
        if let isQuarantined { item.flags.set(.quarantined, isQuarantined) }
        if let quarantine {
            if let date = quarantine.timestamp { item.extra[.dateDownloaded] = .date(date) }
        }
        if let whereFrom {
            item.extra[.whereFrom] = whereFrom.isEmpty ? PropertyValue.none : .strings(whereFrom)
        }
        if let customAttributeNames { item.flags.set(.hasExtendedAttributes, !customAttributeNames.isEmpty) }
        if let hasACL {
            item.flags.set(.hasACL, hasACL)
            if case .string(let permissions) = item.extra[.permissions] ?? .none {
                let base = permissions.hasSuffix("+") ? String(permissions.dropLast()) : permissions
                item.extra[.permissions] = .string(hasACL ? base + "+" : base)
            }
        }
        if let linkTarget { item.linkTarget = linkTarget }
        if let linkDestination { item.extra[.linkTarget] = .string(linkDestination) }
        if let isLinkBroken { item.extra[.linkStatus] = isLinkBroken ? .string("broken") : PropertyValue.none }
        if let linkTargetIsDirectory, item.kind == .symlink { item.flags.set(.linkTargetIsDirectory, linkTargetIsDirectory) }
        if let cloudStatus { item.cloudStatus = cloudStatus }
        if let isExcludedFromBackup { item.flags.set(.excludedFromBackup, isExcludedFromBackup) }
        if let isProtected, isProtected { item.flags.insert(.system) }
        if let internetShortcutURL { item.extra[.url] = .string(internetShortcutURL.absoluteString) }
        if loadedKeys.contains(.internetShortcut), internetShortcutURL == nil, item.extra[.url] == nil { item.extra[.url] = PropertyValue.none }
        if partialDownload != nil || (loadedKeys.contains(.partialDownload) && PartialDownloadDetector.kind(of: item) == .safariBundle) {
            PartialDownloadDetector.record(partialDownload, in: &item)
        }
    }
}

extension ItemFlags {
    mutating func set(_ flag: ItemFlags, _ on: Bool) {
        if on { insert(flag) } else { remove(flag) }
    }
}

/// Loads T2 details for single items (blocking; run on an ``IOScheduler`` queue).
///
/// Every read touches the item itself only: extended attributes (`getxattr`), `readlink`,
/// alias bookmarks (`.withoutUI`, `.withoutMounting`), URL resource values (removed from the
/// URL cache right after the read), a `.localized` marker `lstat`, small files (shortcuts,
/// Safari `Info.plist`). Nothing materializes dataless files: the scheduler runs this with
/// ``DatalessIOPolicy/doNotMaterialize`` and content reads skip `SF_DATALESS` items.
public struct ItemDetailsLoader: Sendable {
    public init() {}

    /// Loads `keys` for `item`. `usesNetworkPolicy` drops ``ItemDetailKeys/localOnly`` unless
    /// `forcesLocalOnlyKeys` is set (for example when the user opens an item).
    public func details(for item: FileItem, keys: ItemDetailKeys, usesNetworkPolicy: Bool, forcesLocalOnlyKeys: Bool = false) -> ItemDetails {
        BlockingCallGuard.check()
        var keys = keys
        if usesNetworkPolicy, !forcesLocalOnlyKeys { keys.subtract(.localOnly) }
        var details = ItemDetails()
        details.loadedKeys = keys
        let path = POSIX.path(item.url)

        if keys.contains(.localizedName) { details.localizedDisplayName = LocalizedNames.displayName(of: item) }
        if keys.contains(.tags) { details.tags = (try? TagReader.tags(at: item.url)) ?? [] }
        if keys.contains(.quarantine) {
            let quarantined = ExtendedAttributes.exists(QuarantineInfo.attributeName, atPath: path)
            details.isQuarantined = quarantined
            if quarantined { details.quarantine = try? QuarantineInfo.read(at: item.url) }
        }
        if keys.contains(.whereFrom) { details.whereFrom = (try? WhereFrom.sources(at: item.url)) ?? [] }
        if keys.contains(.extendedAttributes) {
            let names = (try? ExtendedAttributes.names(atPath: path)) ?? []
            details.customAttributeNames = names.filter { !ExtendedAttributes.standardNames.contains($0) && !ExtendedAttributes.isStandardName($0) }
        }
        if keys.contains(.accessControlList) { details.hasACL = AccessControlList.hasExtendedEntries(atPath: path) }
        if keys.contains(.linkTarget) { loadLinkTarget(of: item, path: path, into: &details) }
        if keys.contains(.cloudStatus) { details.cloudStatus = CloudStatusReader.status(of: item) }
        if keys.contains(.excludedFromBackup) {
            var url = item.url
            details.isExcludedFromBackup = (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup ?? false
            url.removeAllCachedResourceValues()
        }
        if keys.contains(.protectedAttribute) { details.isProtected = ProtectedItems.hasRootlessAttribute(atPath: path) }
        if keys.contains(.internetShortcut), item.kind == .file, InternetShortcutReader.isInternetShortcut(name: item.name),
           !item.flags.contains(.dataless) {
            details.internetShortcutURL = try? InternetShortcutReader.read(at: item.url).url
        }
        if keys.contains(.partialDownload), PartialDownloadDetector.kind(of: item) == .safariBundle {
            details.partialDownload = PartialDownloadDetector.bundleProgress(ofBundleAt: item.url)
        }
        return details
    }

    private func loadLinkTarget(of item: FileItem, path: String, into details: inout ItemDetails) {
        switch item.kind {
        case .symlink:
            guard let destination = try? POSIX.readLink(path) else {
                details.isLinkBroken = true
                return
            }
            details.linkDestination = destination
            let absolute = LinkResolver.absoluteDestination(destination, ofLinkAt: path)
            details.linkTarget = URL(filePath: absolute)
            var target = stat()
            if systemStat(path, &target) == 0 {
                details.isLinkBroken = false
                details.linkTargetIsDirectory = target.st_mode & S_IFMT == S_IFDIR
            } else {
                details.isLinkBroken = true
                details.linkTargetIsDirectory = false
            }
        case .alias:
            switch LinkResolver().resolveAliasForDisplay(at: item.url) {
            case .resolved(let target, _):
                details.linkTarget = target
                details.isLinkBroken = false
            case .needsMount(let info):
                details.linkTarget = info.targetPath.map { URL(filePath: $0) }
                details.isLinkBroken = false
            case .broken:
                details.isLinkBroken = true
            }
        default:
            break
        }
    }
}

/// Localized display names (NAV-003, DEV-115).
///
/// `URLResourceValues.localizedName` is used only for localized system folders (folders that
/// contain a `.localized` marker, like `~/Desktop` and `/Applications`), `.localized` bundles
/// and apps, never on network volumes (the caller decides) and never for other items, so a
/// file's display name is always its on-disk name through the colon codec. The system resolves
/// system folder names against the app bundle's localizations (the app ships `de.lproj`,
/// NAV-G001 rule 5). App names keep their extension so the view hides it only when
/// `view.showFileNameExtensions` is off (D-08). Localized names are display strings and do not
/// pass through the colon codec.
public enum LocalizedNames {
    /// The marker file that makes a folder a localized system folder.
    public static let markerName = ".localized"

    /// Whether the item qualifies for a localized name without reading anything except the
    /// `.localized` marker of folders.
    public static func qualifies(_ item: FileItem) -> Bool {
        let lowerExtension = (item.name as NSString).pathExtension.lowercased()
        switch item.kind {
        case .package:
            return lowerExtension == "app" || lowerExtension == "localized"
        case .folder:
            if lowerExtension == "localized" { return true }
            return POSIX.exists(POSIX.child(POSIX.path(item.url), markerName))
        default:
            return false
        }
    }

    /// The localized display name of `item`, `nil` when it has none (the display name is then
    /// the codec form of the on-disk name).
    public static func displayName(of item: FileItem) -> String? {
        guard qualifies(item) else { return nil }
        var url = item.url
        defer { url.removeAllCachedResourceValues() }
        guard let localized = (try? url.resourceValues(forKeys: [.localizedNameKey]))?.localizedName, !localized.isEmpty else {
            return nil
        }
        var name = localized
        let fileExtension = (item.name as NSString).pathExtension
        if item.kind == .package, fileExtension.lowercased() == "app",
           (name as NSString).pathExtension.lowercased() != fileExtension.lowercased() {
            name += "." + fileExtension
        }
        // The system's localized name is already a display string ("Benutzer:innen" is the
        // German name of /Users), so the colon codec is not applied to it.
        return name == item.displayName ? nil : name
    }
}

/// Reads the iCloud Drive / File Provider status of an item (Appendix C `cloudStatus`).
enum CloudStatusReader {
    static let pinnedAttributeName = "com.apple.fileprovider.pinned#PX"

    /// The ubiquity resource values the status is derived from.
    struct Values: Sendable, Hashable {
        var isUbiquitous = false
        var downloadingStatus: URLUbiquitousItemDownloadingStatus?
        var isDownloading = false
        var isUploading = false
        /// `ubiquitousItemIsUploaded`; `nil` when the provider does not report it.
        var isUploaded: Bool?
        var errorMessage: String?
        var isExcludedFromSync = false
    }

    static func status(of item: FileItem) -> CloudItemStatus? {
        var url = item.url
        defer { url.removeAllCachedResourceValues() }
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemIsUploadingKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemDownloadingErrorKey,
            .ubiquitousItemUploadingErrorKey, .ubiquitousItemIsExcludedFromSyncKey,
        ]
        guard let resourceValues = try? url.resourceValues(forKeys: keys), resourceValues.isUbiquitousItem == true else {
            return status(Values(), isPinned: false, isDataless: item.flags.contains(.dataless))
        }
        let values = Values(
            isUbiquitous: true, downloadingStatus: resourceValues.ubiquitousItemDownloadingStatus,
            isDownloading: resourceValues.ubiquitousItemIsDownloading == true, isUploading: resourceValues.ubiquitousItemIsUploading == true,
            isUploaded: resourceValues.ubiquitousItemIsUploaded,
            errorMessage: (resourceValues.ubiquitousItemDownloadingError ?? resourceValues.ubiquitousItemUploadingError)?.localizedDescription,
            isExcludedFromSync: resourceValues.ubiquitousItemIsExcludedFromSync == true
        )
        let isPinned = ExtendedAttributes.exists(pinnedAttributeName, atPath: POSIX.path(item.url))
        return status(values, isPinned: isPinned, isDataless: item.flags.contains(.dataless))
    }

    /// The status for read values (pure). Order: error, excluded, downloading, uploading,
    /// waiting to upload, pinned, then the downloading status.
    static func status(_ values: Values, isPinned: Bool, isDataless: Bool) -> CloudItemStatus? {
        guard values.isUbiquitous else { return isDataless ? .cloudOnly : nil }
        if let message = values.errorMessage { return .error(message: message) }
        if values.isExcludedFromSync { return .excluded }
        if values.isDownloading { return .downloading(progress: nil) }
        if values.isUploading { return .uploading(progress: nil) }
        // Changed here and not uploaded yet while no upload runs (offline or queued): Finder's
        // "Waiting to Upload" (DEV-062, OPS-G024). A placeholder that is not downloaded has
        // nothing to upload; it stays cloud-only.
        if values.isUploaded == false, values.downloadingStatus != .notDownloaded, !isDataless { return .waitingToUpload }
        if isPinned { return .pinned }
        switch values.downloadingStatus {
        case .notDownloaded?: return .cloudOnly
        case .current?, .downloaded?: return .downloaded
        default: return isDataless ? .cloudOnly : .downloaded
        }
    }
}
