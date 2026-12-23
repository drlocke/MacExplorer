import ExplorerCore
import Foundation

/// The cloud services MacExplorer knows by name (OPS-G023, DEV-061).
public enum CloudProviderKind: String, Sendable, Hashable, Codable, CaseIterable {
    case iCloudDrive
    case oneDrive
    case dropbox
    case googleDrive
    case box
    case nextcloud
    case protonDrive
    case synologyDrive
    case egnyte
    case other

    /// The app that owns the provider ("Open %@", DEV-071); `nil` for iCloud Drive (System
    /// Settings) and unknown providers.
    public var appBundleIdentifier: String? {
        switch self {
        case .iCloudDrive, .other: nil
        case .oneDrive: "com.microsoft.OneDrive"
        case .dropbox: "com.getdropbox.dropbox"
        case .googleDrive: "com.google.drivefs"
        case .box: "com.box.desktop"
        case .nextcloud: "com.nextcloud.desktopclient"
        case .protonDrive: "ch.protonmail.drive"
        case .synologyDrive: "com.synology.CloudStationUI"
        case .egnyte: "com.egnyte.DesktopApp"
        }
    }

    /// The provider from the prefix of a `~/Library/CloudStorage` folder name. Only names and
    /// bundle identifiers that the makers document are listed (DEV-213); every other cloud works
    /// as ``other``, just without "Open %@".
    init(folderPrefix: String) {
        switch folderPrefix.lowercased().replacingOccurrences(of: " ", with: "") {
        case "onedrive": self = .oneDrive
        case "dropbox": self = .dropbox
        case "googledrive": self = .googleDrive
        case "box": self = .box
        case "nextcloud": self = .nextcloud
        case "protondrive": self = .protonDrive
        case "synologydrive": self = .synologyDrive
        case "egnyte": self = .egnyte
        default: self = .other
        }
    }
}

/// iCloud Drive or one File Provider domain (OPS-G023, DEV-061, PANE-005).
public struct CloudProvider: Sendable, Hashable, Identifiable {
    /// The folder name ("OneDrive-Personal"), "iCloudDrive" for iCloud Drive.
    public var id: String
    /// The known provider, or `other`.
    public var kind: CloudProviderKind
    /// The provider name used in messages ("OneDrive", "iCloud Drive", "Google Drive").
    public var providerName: String
    /// The account part of the folder name ("Personal", "alex@example.com"), if any.
    public var accountName: String?
    /// The root folder.
    public var rootURL: URL

    public init(id: String, kind: CloudProviderKind, providerName: String, accountName: String?, rootURL: URL) {
        self.id = id
        self.kind = kind
        self.providerName = providerName
        self.accountName = accountName
        self.rootURL = rootURL
    }

    /// The node label: "iCloud Drive", "OneDrive – Personal" (with an en dash, PANE-005).
    public var displayName: String {
        guard let accountName, !accountName.isEmpty else { return providerName }
        return "\(providerName) \u{2013} \(accountName)"
    }

    /// The provider app ("Open OneDrive").
    public var appBundleIdentifier: String? { kind.appBundleIdentifier }

    /// The cloud root for Core's ``Location/VolumeSnapshot``.
    public var cloudRoot: Location.VolumeSnapshot.CloudRoot {
        Location.VolumeSnapshot.CloudRoot(path: rootURL.path, name: displayName)
    }

    /// "Downloading 3 items from iCloud Drive…" (the download phase of copies, DEV-066).
    public func downloadPhaseText(itemCount: Int) -> String { loc("cloud.downloadPhase \(itemCount) \(providerName)") }

    /// "Downloading from OneDrive…" (OPS-058).
    public var downloadingText: String { loc("cloud.downloadingFrom \(providerName)") }

    /// "Open OneDrive" (`cloud.openProviderApp`).
    public var openAppTitle: String { loc("cloud.openProviderApp \(providerName)") }
}

/// The home folders that iCloud Drive's "Desktop & Documents Folders" option stores in iCloud
/// Drive (DEV-075, Windows' Known Folder Backup).
public enum ICloudHomeFolder: String, Sendable, Hashable, CaseIterable {
    /// `~/Desktop`.
    case desktop = "Desktop"
    /// `~/Documents`.
    case documents = "Documents"
}

/// Maps URLs to cloud providers by their path (OPS-G023): `~/Library/Mobile Documents/
/// com~apple~CloudDocs` and app containers in `~/Library/Mobile Documents` are iCloud Drive,
/// `~/Library/CloudStorage/<Provider>-<Account>` are File Provider domains, and `~/Desktop` and
/// `~/Documents` are iCloud Drive while iCloud Desktop & Documents stores them there
/// (``syncedHomeFolders``, DEV-075). Pure except ``providers()``, which lists the CloudStorage
/// folder, and ``probeSyncedHomeFolders(reportsUbiquitousItem:)``.
public struct CloudProviderDetector: Sendable {
    /// The home folder that holds `Library/Mobile Documents` and `Library/CloudStorage`.
    public let homeDirectory: URL
    /// The home folders known to be stored in iCloud Drive (iCloud Desktop & Documents); they
    /// and their contents count as iCloud Drive items.
    public var syncedHomeFolders: Set<ICloudHomeFolder>

    /// - Parameters:
    ///   - homeDirectory: the user's home folder (tests pass a fixture home).
    ///   - syncedHomeFolders: the home folders stored in iCloud Drive, from
    ///     ``probeSyncedHomeFolders(reportsUbiquitousItem:)``.
    public init(homeDirectory: URL, syncedHomeFolders: Set<ICloudHomeFolder> = []) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.syncedHomeFolders = syncedHomeFolders
    }

    // MARK: iCloud Desktop & Documents (DEV-075)

    /// `~/Desktop` or `~/Documents`.
    public func url(of folder: ICloudHomeFolder) -> URL {
        homeDirectory.appendingPathComponent(folder.rawValue, isDirectory: true) // posix-name: fixed home folder name (Desktop, Documents)
    }

    /// The home folder (`~/Desktop`, `~/Documents`) that is or contains `url`, whether it is
    /// synced or not (a path comparison).
    public func homeFolder(containing url: URL) -> ICloudHomeFolder? {
        let path = DeviceSupport.normalizedPath(url)
        return ICloudHomeFolder.allCases.first { DeviceSupport.isPath(path, inside: DeviceSupport.normalizedPath(self.url(of: $0))) }
    }

    /// The home folders that report `isUbiquitousItem` now, i.e. are stored in iCloud Drive by
    /// iCloud Desktop & Documents. Blocking (resource values): call it off the main thread and
    /// off the cooperative pool.
    public func probeSyncedHomeFolders(reportsUbiquitousItem: (URL) -> Bool = CloudProviderDetector.reportsUbiquitousItem) -> Set<ICloudHomeFolder> {
        Set(ICloudHomeFolder.allCases.filter { reportsUbiquitousItem(url(of: $0)) })
    }

    /// The detector with the synced home folders replaced.
    public func with(syncedHomeFolders folders: Set<ICloudHomeFolder>) -> CloudProviderDetector {
        var copy = self
        copy.syncedHomeFolders = folders
        return copy
    }

    /// Whether a folder reports `isUbiquitousItem` (read from a fresh URL, no cached value).
    /// Blocking; a missing folder is not ubiquitous.
    public static func reportsUbiquitousItem(_ url: URL) -> Bool {
        var fresh = URL(fileURLWithPath: url.path, isDirectory: true)
        fresh.removeAllCachedResourceValues()
        return (try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }

    /// The synced home folder that is or contains `url`, `nil` when the folder is not synced.
    func syncedHomeFolder(containing url: URL) -> ICloudHomeFolder? {
        guard !syncedHomeFolders.isEmpty, let folder = homeFolder(containing: url), syncedHomeFolders.contains(folder) else { return nil }
        return folder
    }

    /// `~/Library/Mobile Documents`.
    public var mobileDocumentsURL: URL {
        homeDirectory.appendingPathComponent("Library/Mobile Documents", isDirectory: true)
    }

    /// iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs`).
    public var iCloudDriveURL: URL { mobileDocumentsURL.appendingPathComponent("com~apple~CloudDocs", isDirectory: true) }

    /// `~/Library/CloudStorage`.
    public var cloudStorageURL: URL { homeDirectory.appendingPathComponent("Library/CloudStorage", isDirectory: true) }

    /// The iCloud Drive provider.
    public var iCloudDrive: CloudProvider {
        CloudProvider(id: "iCloudDrive", kind: .iCloudDrive, providerName: loc("cloud.provider.iCloudDrive"), accountName: nil,
                      rootURL: iCloudDriveURL)
    }

    /// The provider of a URL, `nil` outside cloud folders.
    public func provider(for url: URL) -> CloudProvider? {
        let path = DeviceSupport.normalizedPath(url)
        if DeviceSupport.isPath(path, inside: mobileDocumentsURL.path) { return iCloudDrive }
        if syncedHomeFolder(containing: url) != nil { return iCloudDrive }
        let storage = DeviceSupport.normalizedPath(cloudStorageURL)
        guard path.hasPrefix(storage + "/") else { return nil }
        let folder = String(path.dropFirst(storage.count + 1)).split(separator: "/").first.map(String.init) ?? ""
        guard !folder.isEmpty else { return nil }
        return Self.provider(folderName: folder, root: cloudStorageURL.appendingPathComponent(folder, isDirectory: true)) // posix-name: component read from the item's POSIX path
    }

    /// The root folder of the provider that holds `url`.
    public func root(for url: URL) -> URL? {
        let path = DeviceSupport.normalizedPath(url)
        if DeviceSupport.isPath(path, inside: iCloudDriveURL.path) { return iCloudDriveURL }
        if DeviceSupport.isPath(path, inside: mobileDocumentsURL.path) {
            // App containers: "~/Library/Mobile Documents/<container>".
            let relative = String(path.dropFirst(DeviceSupport.normalizedPath(mobileDocumentsURL).count + 1))
            guard let container = relative.split(separator: "/").first else { return mobileDocumentsURL }
            return mobileDocumentsURL.appendingPathComponent(String(container), isDirectory: true) // posix-name: component read from the item's POSIX path
        }
        // iCloud Desktop & Documents: the synced folder is the root of its items (pins stop there).
        if let folder = syncedHomeFolder(containing: url) { return self.url(of: folder) }
        return provider(for: url)?.rootURL
    }

    /// Whether `url` is inside iCloud Drive or a File Provider domain.
    public func isCloudItem(_ url: URL) -> Bool { provider(for: url) != nil }

    /// A provider from a CloudStorage folder name ("OneDrive-Personal", "GoogleDrive-alex@example.com",
    /// "Dropbox").
    public static func provider(folderName: String, root: URL) -> CloudProvider {
        let parts = folderName.split(separator: "-", maxSplits: 1).map(String.init)
        let prefix = parts.first ?? folderName
        let kind = CloudProviderKind(folderPrefix: prefix)
        let name: String = switch kind {
        case .oneDrive: "OneDrive"
        case .dropbox: "Dropbox"
        case .googleDrive: "Google Drive"
        case .box: "Box"
        case .nextcloud: "Nextcloud"
        case .protonDrive: "Proton Drive"
        case .synologyDrive: "Synology Drive"
        case .egnyte: "Egnyte"
        case .iCloudDrive, .other: prefix
        }
        let account = parts.count > 1 ? parts[1] : nil
        return CloudProvider(id: folderName, kind: kind, providerName: name, accountName: account, rootURL: root)
    }

    /// iCloud Drive (when its folder exists) and every File Provider domain, iCloud Drive first,
    /// then by display name (PANE-002).
    public func providers() -> [CloudProvider] {
        var result: [CloudProvider] = []
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: iCloudDriveURL.path, isDirectory: &isDirectory), isDirectory.boolValue { result.append(iCloudDrive) }
        let folders = (try? manager.contentsOfDirectory(at: cloudStorageURL, includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles])) ?? []
        let domains = folders
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { Self.provider(folderName: $0.lastPathComponent, root: $0) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return result + domains
    }
}
