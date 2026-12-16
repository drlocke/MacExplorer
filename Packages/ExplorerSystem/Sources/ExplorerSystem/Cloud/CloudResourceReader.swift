import Darwin
import ExplorerCore
import Foundation

/// How a paused item resumes syncing (DEV-069).
public enum CloudResumeBehavior: String, Sendable, Hashable, CaseIterable {
    /// Upload the local version; fail when the provider reports a conflict (asks the user).
    case failOnConflict
    /// Keep My Changes.
    case keepLocalChanges
    /// Use the Version in the Cloud.
    case useCloudVersion
}

/// Access to the cloud resource values and actions of items. Production:
/// ``SystemCloudResourceReader``; tests inject fakes that record calls ("fake resource
/// values", DEV-062 … DEV-073).
public protocol CloudResourceAccessing: Sendable {
    /// The resource values of an item, read from a fresh URL (cached values cleared).
    func snapshot(of url: URL, domainRoot: URL?) throws -> CloudResourceSnapshot
    /// Sets or removes the pin xattr `com.apple.fileprovider.pinned#PX` (DEV-064).
    func setPinned(_ pinned: Bool, at url: URL) throws
    /// Whether the item itself (not an ancestor) carries the pin xattr.
    func hasPinAttribute(at url: URL) -> Bool
    /// `FileManager.startDownloadingUbiquitousItem(at:)`.
    func startDownloading(_ url: URL) throws
    /// `FileManager.evictUbiquitousItem(at:)`.
    func evict(_ url: URL) throws
    /// Sets `ubiquitousItemIsExcludedFromSyncKey` (DEV-073).
    func setExcludedFromSync(_ excluded: Bool, at url: URL) throws
    /// `FileManager.pauseSyncForUbiquitousItem(at:)` (macOS 26).
    func pauseSync(_ url: URL) async throws
    /// `FileManager.resumeSyncForUbiquitousItem(at:with:)` (macOS 26).
    func resumeSync(_ url: URL, behavior: CloudResumeBehavior) async throws
}

/// The pin extended attribute of Finder's "Keep Downloaded" (undocumented, verify per provider).
public enum CloudPinAttribute {
    /// The attribute name.
    public static let name = "com.apple.fileprovider.pinned#PX"
    /// The attribute value "1" (0x31).
    public static let value = Data([0x31])
}

/// The production implementation (`URL` resource values, `FileManager`, `setxattr`).
public struct SystemCloudResourceReader: CloudResourceAccessing {
    public init() {}

    static let keys: Set<URLResourceKey> = [
        .nameKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey,
        .ubiquitousItemDownloadRequestedKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
        .ubiquitousItemDownloadingErrorKey, .ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemIsSharedKey,
        .ubiquitousSharedItemCurrentUserRoleKey, .ubiquitousSharedItemCurrentUserPermissionsKey, .ubiquitousSharedItemOwnerNameComponentsKey,
        .ubiquitousSharedItemMostRecentEditorNameComponentsKey, .ubiquitousItemIsExcludedFromSyncKey, .ubiquitousItemContainerDisplayNameKey,
        syncPausedKey, supportedSyncControlsKey,
    ]

    /// `NSURLUbiquitousItemIsSyncPausedKey` (macOS 26).
    static let syncPausedKey = URLResourceKey(rawValue: "NSURLUbiquitousItemIsSyncPausedKey")
    /// `NSURLUbiquitousItemSupportedSyncControlsKey` (macOS 26).
    static let supportedSyncControlsKey = URLResourceKey(rawValue: "NSURLUbiquitousItemSupportedSyncControlsKey")

    public func snapshot(of url: URL, domainRoot: URL?) throws -> CloudResourceSnapshot {
        var fresh = URL(fileURLWithPath: url.path)
        fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: Self.keys)
        let all = values.allValues
        let status: CloudResourceSnapshot.DownloadingStatus? = switch values.ubiquitousItemDownloadingStatus {
        case .some(.notDownloaded): .notDownloaded
        case .some(.downloaded): .downloaded
        case .some(.current): .current
        default: nil
        }
        var sharing: CloudSharingInfo?
        if values.ubiquitousItemIsShared == true {
            let role: CloudSharingInfo.Role = values.ubiquitousSharedItemCurrentUserRole == .owner ? .owner : .participant
            let permissions: CloudSharingInfo.Permissions = values.ubiquitousSharedItemCurrentUserPermissions == .readWrite
                ? .readWrite : .readOnly
            sharing = CloudSharingInfo(role: role, permissions: permissions, owner: values.ubiquitousSharedItemOwnerNameComponents,
                                       mostRecentEditor: values.ubiquitousSharedItemMostRecentEditorNameComponents)
        }
        let controls = (all[Self.supportedSyncControlsKey] as? NSNumber)?.uintValue ?? 0
        return CloudResourceSnapshot(
            name: values.name ?? url.lastPathComponent, isUbiquitous: values.isUbiquitousItem ?? false, downloadingStatus: status,
            isDownloading: values.ubiquitousItemIsDownloading ?? false, downloadRequested: values.ubiquitousItemDownloadRequested ?? false,
            isUploaded: values.ubiquitousItemIsUploaded ?? true, isUploading: values.ubiquitousItemIsUploading ?? false,
            uploadingError: values.ubiquitousItemUploadingError?.localizedDescription,
            downloadingError: values.ubiquitousItemDownloadingError?.localizedDescription,
            uploadingErrorCode: values.ubiquitousItemUploadingError?.code,
            hasUnresolvedConflicts: values.ubiquitousItemHasUnresolvedConflicts ?? false,
            isExcludedFromSync: values.ubiquitousItemIsExcludedFromSync ?? false,
            isSyncPaused: (all[Self.syncPausedKey] as? Bool) ?? ((all[Self.syncPausedKey] as? NSNumber)?.boolValue ?? false),
            supportsPauseSync: controls & 1 != 0, supportsFailUploadOnConflict: controls & 2 != 0,
            isPinned: isPinned(url, domainRoot: domainRoot), sharing: sharing, containerDisplayName: values.ubiquitousItemContainerDisplayName
        )
    }

    /// Whether the item or an ancestor up to the domain root carries the pin xattr.
    func isPinned(_ url: URL, domainRoot: URL?) -> Bool {
        var current = url.standardizedFileURL
        let root = domainRoot.map(DeviceSupport.normalizedPath)
        for _ in 0..<64 {
            if hasPinAttribute(at: current) { return true }
            let path = DeviceSupport.normalizedPath(current)
            if path == "/" || path == root { return false }
            if let root, !DeviceSupport.isPath(path, inside: root) { return false }
            current.deleteLastPathComponent()
        }
        return false
    }

    public func hasPinAttribute(at url: URL) -> Bool {
        getxattr(url.path, CloudPinAttribute.name, nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    public func setPinned(_ pinned: Bool, at url: URL) throws {
        let result: Int32 = if pinned {
            CloudPinAttribute.value.withUnsafeBytes { bytes in
                setxattr(url.path, CloudPinAttribute.name, bytes.baseAddress, bytes.count, 0, XATTR_NOFOLLOW)
            }
        } else {
            removexattr(url.path, CloudPinAttribute.name, XATTR_NOFOLLOW)
        }
        if result != 0, !(pinned == false && errno == ENOATTR) {
            throw ExplorerError.posix(errno, url: url)
        }
    }

    public func startDownloading(_ url: URL) throws {
        do { try FileManager.default.startDownloadingUbiquitousItem(at: url) } catch { throw ExplorerError(error, url: url) }
    }

    public func evict(_ url: URL) throws {
        do { try FileManager.default.evictUbiquitousItem(at: url) } catch { throw ExplorerError(error, url: url) }
    }

    public func setExcludedFromSync(_ excluded: Bool, at url: URL) throws {
        var target = url
        var values = URLResourceValues()
        values.ubiquitousItemIsExcludedFromSync = excluded
        do { try target.setResourceValues(values) } catch { throw ExplorerError(error, url: url) }
    }

    public func pauseSync(_ url: URL) async throws {
        do { try await FileManager.default.pauseSyncForUbiquitousItem(at: url) } catch { throw ExplorerError(error, url: url) }
    }

    public func resumeSync(_ url: URL, behavior: CloudResumeBehavior) async throws {
        let mode: NSFileManagerResumeSyncBehavior = switch behavior {
        case .failOnConflict: .afterUploadWithFailOnConflict
        case .keepLocalChanges: .preserveLocalChanges
        case .useCloudVersion: .dropLocalChanges
        }
        do {
            try await FileManager.default.resumeSyncForUbiquitousItem(at: url, with: mode)
        } catch {
            if Self.isConflict(error) { throw CloudSyncConflict(url: url) }
            throw ExplorerError(error, url: url)
        }
    }

    /// Whether an error is `NSFileProviderError.localVersionConflictingWithServer` (−1006).
    static func isConflict(_ error: any Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == "NSFileProviderErrorDomain", nsError.code == -1006 { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return underlying.domain == "NSFileProviderErrorDomain" && underlying.code == -1006
        }
        return false
    }
}

/// Resuming a paused item found a conflict with the server version (DEV-069): the user chooses
/// Keep My Changes, Use the Version in the Cloud or Cancel.
public struct CloudSyncConflict: Error, Sendable, Hashable {
    /// The item whose resume found the conflict.
    public var url: URL
}
