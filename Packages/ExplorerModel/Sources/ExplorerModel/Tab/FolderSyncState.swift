import ExplorerCore
import ExplorerSystem
import Foundation

/// The sync state of a folder inside iCloud Drive or a File Provider domain, as the address bar's
/// cloud indicator shows it (NAV-021): a symbol at the trailing end of the address bar, a popover
/// with the state text and, for iCloud Drive, "Manage iCloud Storage…".
public nonisolated struct FolderSyncState: Hashable, Sendable {
    /// The four states of the indicator.
    public enum Kind: String, Hashable, Sendable, CaseIterable {
        /// Everything is synced (also paused, excluded and online-only folders: nothing moves).
        case upToDate
        /// Items are uploading.
        case uploading
        /// Items are downloading.
        case downloading
        /// The provider reports an error or a conflict.
        case error
    }

    /// The indicator state.
    public var kind: Kind
    /// The state text of the popover (the Availability wording, "Sync pending (45 %)").
    public var text: String
    /// The provider's error message, if any.
    public var errorMessage: String?
    /// The provider ("iCloud Drive", "OneDrive"), when known.
    public var providerName: String?
    /// Whether the popover offers "Manage iCloud Storage…" (iCloud Drive only).
    public var offersICloudStorage: Bool

    /// A state.
    public init(kind: Kind, text: String, errorMessage: String? = nil, providerName: String? = nil, offersICloudStorage: Bool = false) {
        self.kind = kind
        self.text = text
        self.errorMessage = errorMessage
        self.providerName = providerName
        self.offersICloudStorage = offersICloudStorage
    }

    /// The state of a folder from its cloud item state.
    public init(state: CloudItemState, providerName: String?, isICloudDrive: Bool) {
        let kind: Kind = switch state.availability {
        case .error, .conflict: .error
        case .syncing: state.isUploading && !state.isDownloading ? .uploading : .downloading
        case .pinned, .available, .cloudOnly, .paused, .excluded: state.isUploading ? .uploading : (state.isDownloading ? .downloading : .upToDate)
        }
        self.init(kind: kind, text: state.localizedText, errorMessage: state.errorMessage, providerName: providerName, offersICloudStorage: isICloudDrive)
    }

    /// The SF Symbol of the indicator.
    public var symbolName: String {
        switch kind {
        case .upToDate: "icloud"
        case .uploading: "icloud.and.arrow.up"
        case .downloading: "icloud.and.arrow.down"
        case .error: "exclamationmark.icloud"
        }
    }

    /// "Sync status: Available on this device" / „Synchronisierungsstatus: …“ (VoiceOver).
    public var accessibilityLabel: String { loc("status.syncStatus \(text)") }

    /// The popover's full text: the state, plus the provider's error.
    public var detailText: String {
        guard let errorMessage, !errorMessage.isEmpty, kind == .error else { return text }
        return text + "\n" + errorMessage
    }

    /// "Manage iCloud Storage…" / „iCloud-Speicher verwalten …“.
    public static var manageICloudStorageTitle: String { loc("status.manageICloudStorage") }

    /// The System Settings pane of the Apple Account storage (the storage link of NAV-021).
    public static let iCloudStorageSettingsURL = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")
}

extension TabModel {
    /// The debounce of sync-state reads after changes in the folder.
    static let syncStateRefreshDelay: TimeInterval = 1

    /// Reads the sync state of the tab's folder again (after a navigation, after changes and
    /// when the tab becomes visible); `nil` outside cloud folders. Never touches the file system
    /// on the main actor. File Provider queries run only for a foreground tab: a background
    /// tab reads the state when it is shown (TABS-G12).
    public func refreshFolderSyncState() {
        guard let url = folderURL, app.isCloudFolder(url), let cloud = app.services.cloud else {
            needsSyncStateRefresh = false
            setFolderSyncState(nil)
            return
        }
        guard activityTier == .foreground else {
            needsSyncStateRefresh = true
            return
        }
        needsSyncStateRefresh = false
        let home = app.homeDirectory.modelPath
        let isICloudDrive = url.modelPath.hasPrefix(home + "/Library/Mobile Documents")
        let target = location
        Task { [weak self] in
            async let state = cloud.syncState(of: url)
            async let provider = cloud.providerName(for: url)
            let (itemState, providerName) = await (state, provider)
            guard let self, self.location.isSameLocation(as: target) else { return }
            self.setFolderSyncState(itemState.map { FolderSyncState(state: $0, providerName: providerName, isICloudDrive: isICloudDrive) })
        }
    }
}
