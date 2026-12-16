import Darwin
import ExplorerCore
import Foundation

// MARK: - Ubiquity facts

/// The role of the current user in a shared iCloud item (MAC-G043).
public enum ShareRole: String, Hashable, Sendable, Codable {
    case owner
    case participant
}

/// What the engine knows about an item in iCloud Drive or a File Provider domain
/// (MAC-G041 … MAC-G044, OPS-058).
public struct UbiquityInfo: Hashable, Sendable {
    /// The item is in iCloud Drive (`isUbiquitousItem`, `~/Library/Mobile Documents`, or synced
    /// Desktop & Documents, MAC-G044).
    public var isInICloudDrive: Bool
    /// The item is in any cloud domain (iCloud Drive or a File Provider domain).
    public var isUbiquitous: Bool
    /// `ubiquitousItemIsShared`.
    public var isShared: Bool
    /// `ubiquitousSharedItemCurrentUserRole`.
    public var shareRole: ShareRole?
    /// "Always Keep on This Device" (DEV-064).
    public var isKeptDownloaded: Bool
    /// An online-only placeholder whose data must be downloaded before copying (OPS-058).
    public var isDataless: Bool
    /// The provider's display name ("iCloud Drive", "OneDrive").
    public var providerName: String?
    /// The item is a folder.
    public var isFolder: Bool
    /// The provider whose own name rules apply to items in this domain (OneDrive and
    /// SharePoint, OPS-G027); `nil` for providers without verified rules.
    public var nameRuleProvider: NameValidator.NameRules.CloudProvider?

    public init(
        isInICloudDrive: Bool = false, isUbiquitous: Bool = false, isShared: Bool = false, shareRole: ShareRole? = nil,
        isKeptDownloaded: Bool = false, isDataless: Bool = false, providerName: String? = nil, isFolder: Bool = false,
        nameRuleProvider: NameValidator.NameRules.CloudProvider? = nil
    ) {
        self.isInICloudDrive = isInICloudDrive
        self.isUbiquitous = isUbiquitous || isInICloudDrive
        self.isShared = isShared
        self.shareRole = shareRole
        self.isKeptDownloaded = isKeptDownloaded
        self.isDataless = isDataless
        self.providerName = providerName
        self.isFolder = isFolder
        self.nameRuleProvider = nameRuleProvider
    }

    /// An item outside every cloud domain.
    public static let local = UbiquityInfo()

    /// The extended attribute of items excluded from sync in File Provider domains.
    public static let ignoreAttribute = "com.apple.fileprovider.ignore#P"
}

/// Reads cloud facts about items. Blocking; the engine calls it on a job's private queue.
/// Production uses ``SystemUbiquityInfo``; tests inject fakes (CHECK MAC-G041: "fake ubiquity
/// provider").
public protocol UbiquityInfoProviding: Sendable {
    /// The facts about one item.
    func info(for url: URL) -> UbiquityInfo
    /// The nearest shared ancestor folder of `url` (the share root, MAC-G043 case 4), if any.
    func shareRoot(containing url: URL) -> URL?
    /// Whether a folder contains a shared item (bounded scan that stops at the first hit,
    /// MAC-G043 case 5).
    func containsSharedItem(_ folder: URL) -> Bool
    /// Makes the data of a dataless item local before it is copied (OPS-058). Blocks until the
    /// download finished; throws the provider's error.
    func download(_ url: URL, isCancelled: @escaping @Sendable () -> Bool) throws
    /// The error the provider recorded for the item's last download (`isRead`) or upload
    /// (`ubiquitousItemDownloadingErrorKey` / `…UploadingErrorKey`, read fresh), which usually
    /// holds the real cause behind a bare `EIO` or `EPERM` (OPS-G026).
    func providerError(for url: URL, isRead: Bool) -> NSError?
    /// Whether an item is excluded from sync and stays on this Mac only (OPS-G027): a name
    /// ending in `.nosync`, `ubiquitousItemIsExcludedFromSyncKey`, or the File Provider ignore
    /// attribute that "Exclude from Sync" sets (DEV-064), which copies keep.
    func isExcludedFromSync(_ url: URL) -> Bool
}

public extension UbiquityInfoProviding {
    func isExcludedFromSync(_ url: URL) -> Bool {
        if url.lastPathComponent.lowercased().hasSuffix(".nosync") { return true }
        if getxattr(url.path, UbiquityInfo.ignoreAttribute, nil, 0, 0, XATTR_NOFOLLOW) >= 0 { return true }
        var fresh = url
        defer { fresh.removeAllCachedResourceValues() }
        return (try? fresh.resourceValues(forKeys: [.ubiquitousItemIsExcludedFromSyncKey]))?.ubiquitousItemIsExcludedFromSync == true
    }

    func providerError(for url: URL, isRead: Bool) -> NSError? {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let key: URLResourceKey = isRead ? .ubiquitousItemDownloadingErrorKey : .ubiquitousItemUploadingErrorKey
        let values = try? fresh.resourceValues(forKeys: [key])
        let error = isRead ? values?.ubiquitousItemDownloadingError : values?.ubiquitousItemUploadingError
        return error.map { $0 as NSError }
    }
}

/// Cloud facts from the file system: `URLResourceValues` and the iCloud Drive locations
/// (MAC-G041 … MAC-G044).
public struct SystemUbiquityInfo: UbiquityInfoProviding {
    /// The home folder whose `Library/Mobile Documents`, Desktop and Documents count as iCloud Drive.
    public let homeDirectory: URL
    /// Whether `~/Desktop` or `~/Documents` (the URL passed) is stored in iCloud Drive
    /// (Desktop & Documents Folders, DEV-075); tests inject it.
    private let isSyncedHomeFolder: @Sendable (URL) -> Bool

    /// - Parameters:
    ///   - homeDirectory: the home folder.
    ///   - isSyncedHomeFolder: whether Desktop or Documents is stored in iCloud Drive; the
    ///     default reads the folder's `isUbiquitousItemKey`.
    public init(homeDirectory: URL, isSyncedHomeFolder: (@Sendable (URL) -> Bool)? = nil) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.isSyncedHomeFolder = isSyncedHomeFolder ?? Self.readsUbiquity
    }

    /// The production check: the folder's `isUbiquitousItemKey`, read fresh.
    static let readsUbiquity: @Sendable (URL) -> Bool = { folder in
        var fresh = folder
        fresh.removeAllCachedResourceValues()
        return (try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }

    /// iCloud Drive's container (`~/Library/Mobile Documents`).
    public var mobileDocuments: URL { homeDirectory.appending(path: "Library/Mobile Documents", directoryHint: .isDirectory) }

    public func info(for url: URL) -> UbiquityInfo {
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey, .ubiquitousItemIsSharedKey, .ubiquitousSharedItemCurrentUserRoleKey,
            .ubiquitousItemContainerDisplayNameKey, .isDirectoryKey, .ubiquitousItemDownloadingStatusKey,
        ]
        let values = try? url.resourceValues(forKeys: keys)
        let path = url.standardizedFileURL.path
        let inMobileDocuments = path.hasPrefix(mobileDocuments.path + "/")
        let cloudStorage = homeDirectory.appending(path: "Library/CloudStorage").path + "/"
        let inCloudStorage = path.hasPrefix(cloudStorage)
        let domainFolder = inCloudStorage ? path.dropFirst(cloudStorage.count).split(separator: "/").first.map(String.init) : nil
        let isUbiquitous = values?.isUbiquitousItem == true || inMobileDocuments || inCloudStorage
        let inICloud = inMobileDocuments || (values?.isUbiquitousItem == true && !inCloudStorage) || isInSyncedDesktopOrDocuments(url)
        var info = stat()
        let dataless = lstat(path, &info) == 0 && info.isDataless
        let role: ShareRole? = switch values?.ubiquitousSharedItemCurrentUserRole {
        case .some(.owner): .owner
        case .some(.participant): .participant
        default: nil
        }
        return UbiquityInfo(
            isInICloudDrive: inICloud,
            isUbiquitous: isUbiquitous,
            isShared: values?.ubiquitousItemIsShared == true,
            shareRole: role,
            isKeptDownloaded: Self.isPinned(path),
            isDataless: dataless,
            providerName: inCloudStorage ? (values?.ubiquitousItemContainerDisplayName ?? domainFolder.map(Self.providerName(ofDomainFolder:)))
                : (isUbiquitous ? loc("ops.provider.defaultName") : nil),
            isFolder: values?.isDirectory == true,
            nameRuleProvider: domainFolder.flatMap(Self.nameRuleProvider(ofDomainFolder:))
        )
    }

    public func shareRoot(containing url: URL) -> URL? {
        var current = url.standardizedFileURL
        while current.path != "/" {
            if (try? current.resourceValues(forKeys: [.ubiquitousItemIsSharedKey]))?.ubiquitousItemIsShared == true { return current }
            if current.path == mobileDocuments.path { return nil }
            current.deleteLastPathComponent()
        }
        return nil
    }

    public func containsSharedItem(_ folder: URL) -> Bool {
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.ubiquitousItemIsSharedKey], options: [], errorHandler: { _, _ in true }
        ) else { return false }
        var visited = 0
        for case let item as URL in enumerator {
            visited += 1
            if visited > 10_000 { return false }
            if (try? item.resourceValues(forKeys: [.ubiquitousItemIsSharedKey]))?.ubiquitousItemIsShared == true { return true }
        }
        return false
    }

    public func download(_ url: URL, isCancelled: @escaping @Sendable () -> Bool) throws {
        try FileManager.default.startDownloadingUbiquitousItem(at: url)
        while true {
            var info = stat()
            if lstat(url.path, &info) != 0 { throw ExplorerError.posix(errno, url: url) }
            if !info.isDataless { return }
            if let error = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey]))?.ubiquitousItemDownloadingError {
                throw error
            }
            guard blockingSleep(.milliseconds(250), isCancelled: isCancelled) else { throw CancellationError() }
        }
    }

    /// Whether `url` is inside Desktop or Documents while they are stored in iCloud Drive (MAC-G044).
    func isInSyncedDesktopOrDocuments(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        for name in ["Desktop", "Documents"] {
            let folder = homeDirectory.appending(path: name, directoryHint: .isDirectory)
            guard path == folder.path || path.hasPrefix(folder.path + "/") else { continue }
            return isSyncedHomeFolder(folder)
        }
        return false
    }

    /// The provider whose name rules apply in a `~/Library/CloudStorage` folder: "OneDrive-Personal",
    /// "OneDrive-Contoso" and "OneDrive-SharedLibraries-Contoso" (SharePoint) are OneDrive.
    static func nameRuleProvider(ofDomainFolder folder: String) -> NameValidator.NameRules.CloudProvider? {
        folder.lowercased().hasPrefix("onedrive") ? .oneDrive : nil
    }

    /// The provider name from a CloudStorage folder name ("OneDrive-Personal" → "OneDrive").
    static func providerName(ofDomainFolder folder: String) -> String {
        String(folder.split(separator: "-", maxSplits: 1).first ?? Substring(folder))
    }

    /// The File Provider pin attribute ("Always Keep on This Device"); its presence marks a
    /// pinned item.
    static func isPinned(_ path: String) -> Bool {
        getxattr(path, "com.apple.fileprovider.pinned#PX", nil, 0, 0, XATTR_NOFOLLOW) >= 0
            || getxattr(path, "com.apple.fileprovider.pinned", nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }
}

// MARK: - Warnings

/// A cloud safety warning shown before a move out of iCloud Drive or a delete of iCloud or
/// shared items, once per operation (MAC-G041 … MAC-G044). The texts are MacExplorer's own.
public struct CloudRemovalWarning: Hashable, Sendable {
    /// The situation.
    public enum Kind: Hashable, Sendable {
        /// Moving items out of iCloud Drive (MAC-G041).
        case moveOut
        /// Moving iCloud Drive items to the Trash (MAC-G042).
        case moveToTrash
        /// Deleting iCloud Drive items permanently (MAC-G042; never suppressible).
        case deletePermanently
        /// Trashing or deleting a shared item or folder (MAC-G043 cases 1, 2 and 5).
        case sharedDelete(role: ShareRole, isFolder: Bool)
        /// Moving a shared item out of iCloud Drive (MAC-G043 case 3).
        case sharedMoveOut
        /// Moving a shared item into another shared folder (MAC-G043 case 4).
        case sharedMoveInto(shareRootName: String)
    }

    public var kind: Kind
    /// The display names of the affected items.
    public var names: [String]
    /// The number of affected items.
    public var count: Int
    /// At least one source is kept downloaded (MAC-G041).
    public var includesKeptDownloadedItems: Bool
    /// A moved or deleted folder contains shared items (MAC-G043 case 5).
    public var containsSharedItems: Bool
    /// A Desktop or Documents folder of a Mac at the iCloud Drive root is deleted (MAC-G044).
    public var includesDesktopAndDocumentsFolder: Bool

    public init(
        kind: Kind, names: [String], count: Int? = nil, includesKeptDownloadedItems: Bool = false, containsSharedItems: Bool = false,
        includesDesktopAndDocumentsFolder: Bool = false
    ) {
        self.kind = kind
        self.names = names
        self.count = count ?? names.count
        self.includesKeptDownloadedItems = includesKeptDownloadedItems
        self.containsSharedItems = containsSharedItems
        self.includesDesktopAndDocumentsFolder = includesDesktopAndDocumentsFolder
    }

    /// Whether the warning is about shared items (always shown, MAC-G043).
    public var isSharedItemWarning: Bool {
        switch kind {
        case .sharedDelete, .sharedMoveOut, .sharedMoveInto: true
        default: false
        }
    }

    /// Whether "Don't ask again" is offered (MAC-G040): not for shared items and permanent deletes.
    public var isSuppressible: Bool {
        switch kind {
        case .moveOut, .moveToTrash: true
        default: false
        }
    }

    /// Whether the confirm button deletes (drawn destructive).
    public var isDestructive: Bool {
        switch kind {
        case .moveToTrash, .deletePermanently, .sharedDelete: true
        default: false
        }
    }

    /// The confirm button.
    public var confirmChoice: OperationChoice {
        switch kind {
        case .moveOut: .move
        case .moveToTrash, .deletePermanently, .sharedDelete: .delete
        case .sharedMoveOut, .sharedMoveInto: .moveAnyway
        }
    }

    private var singleName: String? { count == 1 ? names.first : nil }

    /// The alert title.
    public var title: String {
        switch kind {
        case .moveOut:
            if let name = singleName { return loc("ops.cloud.moveOut.title.one \(name)") }
            return loc("ops.cloud.moveOut.title.many \(count)")
        case .moveToTrash, .deletePermanently:
            if let name = singleName { return loc("ops.cloud.delete.title.one \(name)") }
            return loc("ops.cloud.delete.title.many \(count)")
        case .sharedDelete(_, let isFolder):
            return isFolder ? loc("ops.cloud.shared.deleteFolder.title") : loc("ops.cloud.shared.deleteItem.title")
        case .sharedMoveOut, .sharedMoveInto:
            return loc("ops.cloud.shared.move.title")
        }
    }

    /// The alert text.
    public var message: String {
        let one = count == 1
        var text: String
        switch kind {
        case .moveOut:
            text = one ? loc("ops.cloud.moveOut.text.one") : loc("ops.cloud.moveOut.text.many")
            if includesKeptDownloadedItems {
                text += " " + (one ? loc("ops.cloud.moveOut.keptDownloaded.one") : loc("ops.cloud.moveOut.keptDownloaded.many"))
            }
        case .moveToTrash:
            text = one ? loc("ops.cloud.trash.text.one") : loc("ops.cloud.trash.text.many")
        case .deletePermanently:
            text = one ? loc("ops.cloud.deletePermanently.text.one") : loc("ops.cloud.deletePermanently.text.many")
        case .sharedDelete(let role, _):
            text = role == .owner ? loc("ops.cloud.shared.delete.owner") : loc("ops.cloud.shared.delete.participant")
        case .sharedMoveOut:
            text = loc("ops.cloud.shared.moveOut")
        case .sharedMoveInto(let root):
            text = loc("ops.cloud.shared.moveInto \(root)")
        }
        if containsSharedItems { text += " " + loc("ops.cloud.shared.containsShared") } // lint:allow appends a complete sentence
        if includesDesktopAndDocumentsFolder { text += " " + loc("ops.cloud.desktopDocuments") } // lint:allow appends a complete sentence
        return text
    }

    /// The names of shared items (at most 5 plus "and N more", MAC-G043); `nil` otherwise.
    public var informativeText: String? {
        guard isSharedItemWarning, !names.isEmpty else { return nil }
        return OperationQuestion.nameList(names, total: count)
    }
}

// MARK: - Check

/// The planner check of MAC-G041 … MAC-G044: once per operation, before any file is touched.
public enum CloudRemovalCheck {
    /// The operation being checked.
    public enum Operation: Hashable, Sendable {
        /// A move (cut and paste, drag-move, Move to…) into `destination`.
        case move(destination: URL)
        case moveToTrash
        case deletePermanently
    }

    /// The warning for an operation, `nil` when none applies. Shared-item warnings win over the
    /// plain iCloud warnings and ignore `files.iCloud.warnBeforeRemoving`; permanent deletes of
    /// iCloud items always warn (D-10); undoing a move never warns (the caller does not ask).
    public static func warning(
        for sources: [URL],
        operation: Operation,
        settings: AppSettings,
        provider: any UbiquityInfoProviding
    ) -> CloudRemovalWarning? {
        let infos = sources.map { (url: $0, info: provider.info(for: $0)) }
        let warnSetting = settings.files.iCloudWarnBeforeRemoving
        switch operation {
        case .move(let destination):
            let destinationInfo = provider.info(for: destination)
            let destinationRoot = destinationInfo.isInICloudDrive ? provider.shareRoot(containing: destination) : nil
            // Shared items first (MAC-G043 cases 3 and 4).
            let shared = infos.filter { $0.info.isInICloudDrive && $0.info.isShared }
            let foldersWithShared = infos.filter { $0.info.isInICloudDrive && !$0.info.isShared && $0.info.isFolder && provider.containsSharedItem($0.url) }
            if !destinationInfo.isInICloudDrive {
                if !shared.isEmpty || !foldersWithShared.isEmpty {
                    let affected = shared + foldersWithShared
                    return CloudRemovalWarning(
                        kind: .sharedMoveOut, names: affected.map { FileNameCodec.displayName(of: $0.url) },
                        containsSharedItems: !foldersWithShared.isEmpty
                    )
                }
                let leaving = infos.filter(\.info.isInICloudDrive)
                guard warnSetting, !leaving.isEmpty else { return nil }
                return CloudRemovalWarning(
                    kind: .moveOut, names: leaving.map { FileNameCodec.displayName(of: $0.url) },
                    includesKeptDownloadedItems: leaving.contains { $0.info.isKeptDownloaded }
                )
            }
            if let destinationRoot {
                let moving = shared.filter { provider.shareRoot(containing: $0.url.deletingLastPathComponent()) != destinationRoot }
                if !moving.isEmpty {
                    return CloudRemovalWarning(
                        kind: .sharedMoveInto(shareRootName: FileNameCodec.displayName(of: destinationRoot)),
                        names: moving.map { FileNameCodec.displayName(of: $0.url) }
                    )
                }
            }
            return nil
        case .moveToTrash, .deletePermanently:
            let shared = infos.filter { $0.info.isShared }
            let foldersWithShared = infos.filter { !$0.info.isShared && $0.info.isFolder && $0.info.isInICloudDrive && provider.containsSharedItem($0.url) }
            if let first = shared.first {
                let role = first.info.shareRole ?? .owner
                return CloudRemovalWarning(
                    kind: .sharedDelete(role: role, isFolder: first.info.isFolder),
                    names: shared.map { FileNameCodec.displayName(of: $0.url) },
                    containsSharedItems: !foldersWithShared.isEmpty
                )
            }
            if let first = foldersWithShared.first {
                return CloudRemovalWarning(
                    kind: .sharedDelete(role: .owner, isFolder: first.info.isFolder),
                    names: foldersWithShared.map { FileNameCodec.displayName(of: $0.url) }, containsSharedItems: true
                )
            }
            let inCloud = infos.filter(\.info.isInICloudDrive)
            guard !inCloud.isEmpty else { return nil }
            let desktopFolder = inCloud.contains { isDesktopOrDocumentsFolderAtICloudRoot($0.url, provider: provider) }
            if operation == .deletePermanently {
                return CloudRemovalWarning(kind: .deletePermanently, names: inCloud.map { FileNameCodec.displayName(of: $0.url) },
                                           includesDesktopAndDocumentsFolder: desktopFolder)
            }
            guard warnSetting else { return nil }
            return CloudRemovalWarning(kind: .moveToTrash, names: inCloud.map { FileNameCodec.displayName(of: $0.url) },
                                       includesDesktopAndDocumentsFolder: desktopFolder)
        }
    }

    /// Whether `url` is a folder "Desktop", "Documents", "Desktop - <Mac>" or
    /// "Documents - <Mac>" at the iCloud Drive root (MAC-G044).
    public static func isDesktopOrDocumentsFolderAtICloudRoot(_ url: URL, provider: any UbiquityInfoProviding) -> Bool {
        let name = url.lastPathComponent
        let matchesName = name == "Desktop" || name == "Documents" || name.hasPrefix("Desktop - ") || name.hasPrefix("Documents - ")
        guard matchesName else { return false }
        let parent = url.deletingLastPathComponent()
        let parentPath = parent.standardizedFileURL.path
        if parentPath.hasSuffix("/Library/Mobile Documents/com~apple~CloudDocs") { return true }
        // A root that the provider reports: the parent is in iCloud Drive and has no iCloud parent.
        let parentInfo = provider.info(for: parent)
        let grandparentInfo = provider.info(for: parent.deletingLastPathComponent())
        return parentInfo.isInICloudDrive && !grandparentInfo.isInICloudDrive
    }
}
