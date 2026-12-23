import ExplorerCore
import Foundation

/// The availability states of cloud items in their declared order, which sorting, grouping and
/// filtering use (DEV-062, DEV-063). The raw values are the value IDs of Core's `cloudStatus`
/// property enumeration.
public enum CloudAvailability: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
    case pinned
    case available
    case cloudOnly
    case syncing
    case paused
    case error
    case conflict
    case excluded

    public static func < (lhs: CloudAvailability, rhs: CloudAvailability) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }

    /// The SF Symbol of the status badge.
    public var symbolName: String {
        switch self {
        case .pinned: "checkmark.circle.fill"
        case .available: "checkmark.circle"
        case .cloudOnly: "icloud"
        case .syncing: "arrow.triangle.2.circlepath"
        case .paused: "pause.circle"
        case .error: "xmark.circle.fill"
        case .conflict: "exclamationmark.triangle.fill"
        case .excluded: "icloud.slash"
        }
    }

    /// The Availability status text of Appendix C §C.1.16 ("Always available on this device" …),
    /// from Core's property enumeration.
    public var localizedText: String {
        PropertyEnumeration.enumeration(.cloudStatus).label(for: rawValue) ?? rawValue
    }
}

/// Sharing information of a cloud item (DEV-070).
public struct CloudSharingInfo: Sendable, Hashable {
    /// The current user's role.
    public enum Role: String, Sendable, Hashable {
        case owner
        case participant
    }

    /// The current user's permissions.
    public enum Permissions: String, Sendable, Hashable {
        case readOnly
        case readWrite
    }

    /// Whether the current user owns the item or participates.
    public var role: Role
    /// Whether the current user may change the item.
    public var permissions: Permissions
    /// The owner's name (`ubiquitousSharedItemOwnerNameComponentsKey`).
    public var owner: PersonNameComponents?
    /// The last editor (`ubiquitousSharedItemMostRecentEditorNameComponentsKey`).
    public var mostRecentEditor: PersonNameComponents?

    public init(role: Role, permissions: Permissions, owner: PersonNameComponents? = nil, mostRecentEditor: PersonNameComponents? = nil) {
        self.role = role
        self.permissions = permissions
        self.owner = owner
        self.mostRecentEditor = mostRecentEditor
    }

    /// The `sharingStatus` value ID ("shared" for own items, "sharedWithYou" otherwise).
    public var sharingStatusID: String { role == .owner ? "shared" : "sharedWithYou" }

    /// "Shared" / "Shared with you" (Core's enumeration labels).
    public var sharingStatusText: String {
        PropertyEnumeration.enumeration(.sharingStatus).label(for: sharingStatusID) ?? sharingStatusID
    }

    /// The `sharedBy` value: the owner's formatted name, "You" for own items.
    public var sharedByText: String? {
        if role == .owner { return loc("cloud.sharing.you") }
        return owner.map(Self.format)
    }

    /// The `lastEditedBy` value.
    public var lastEditedByText: String? { mostRecentEditor.map(Self.format) }

    /// The details-pane line: "Shared by Anna Müller · You can make changes" / "View only";
    /// own items "Shared by you".
    public var detailsLine: String {
        if role == .owner { return loc("cloud.sharing.sharedByYou") }
        let name = owner.map(Self.format) ?? loc("cloud.sharing.unknownOwner")
        let access = permissions == .readWrite ? loc("cloud.sharing.canMakeChanges") : loc("cloud.sharing.viewOnly")
        return loc("cloud.sharing.sharedByLine \(name) \(access)")
    }

    /// Formats a name in the forced language's locale.
    static func format(_ components: PersonNameComponents) -> String {
        components.formatted(.name(style: .medium).locale(LocalizationOverride.formattingLocale))
    }
}

/// The raw cloud-related resource values of one item (read from a fresh URL; pure input of
/// ``CloudStatusEvaluator``).
public struct CloudResourceSnapshot: Sendable, Hashable {
    /// The download state (`ubiquitousItemDownloadingStatusKey`).
    public enum DownloadingStatus: String, Sendable, Hashable {
        case notDownloaded
        case downloaded
        case current
    }

    /// The item's file name (names ending in `.nosync` are excluded from iCloud sync).
    public var name: String
    /// `isUbiquitousItemKey`: the item is in iCloud Drive or a File Provider domain.
    public var isUbiquitous: Bool
    /// `ubiquitousItemDownloadingStatusKey`, `nil` when unknown.
    public var downloadingStatus: DownloadingStatus?
    /// `ubiquitousItemIsDownloadingKey`.
    public var isDownloading: Bool
    /// `ubiquitousItemDownloadRequestedKey`: a download was requested and has not started.
    public var downloadRequested: Bool
    /// `ubiquitousItemIsUploadedKey`.
    public var isUploaded: Bool
    /// `ubiquitousItemIsUploadingKey`.
    public var isUploading: Bool
    /// The provider's `localizedDescription` of an upload error.
    public var uploadingError: String?
    /// The provider's `localizedDescription` of a download error.
    public var downloadingError: String?
    /// The code of the upload error (quota errors offer [Manage Storage…]).
    public var uploadingErrorCode: Int?
    /// `ubiquitousItemHasUnresolvedConflictsKey`.
    public var hasUnresolvedConflicts: Bool
    /// `ubiquitousItemIsExcludedFromSyncKey`.
    public var isExcludedFromSync: Bool
    /// `ubiquitousItemIsSyncPausedKey` (macOS 26).
    public var isSyncPaused: Bool
    /// `ubiquitousItemSupportedSyncControlsKey` includes "pause sync".
    public var supportsPauseSync: Bool
    /// `ubiquitousItemSupportedSyncControlsKey` includes "fail upload on conflict".
    public var supportsFailUploadOnConflict: Bool
    /// The pin xattr is set on the item or an ancestor up to the domain root.
    public var isPinned: Bool
    /// Sharing information of shared items, `nil` for items that are not shared.
    public var sharing: CloudSharingInfo?
    /// A transfer progress published for the item (0…1), when known.
    public var transferProgress: Double?
    /// `ubiquitousItemContainerDisplayName`.
    public var containerDisplayName: String?

    public init(
        name: String, isUbiquitous: Bool = true, downloadingStatus: DownloadingStatus? = .current, isDownloading: Bool = false,
        downloadRequested: Bool = false, isUploaded: Bool = true, isUploading: Bool = false, uploadingError: String? = nil,
        downloadingError: String? = nil, uploadingErrorCode: Int? = nil, hasUnresolvedConflicts: Bool = false,
        isExcludedFromSync: Bool = false, isSyncPaused: Bool = false, supportsPauseSync: Bool = false,
        supportsFailUploadOnConflict: Bool = false, isPinned: Bool = false, sharing: CloudSharingInfo? = nil,
        transferProgress: Double? = nil, containerDisplayName: String? = nil
    ) {
        self.name = name
        self.isUbiquitous = isUbiquitous
        self.downloadingStatus = downloadingStatus
        self.isDownloading = isDownloading
        self.downloadRequested = downloadRequested
        self.isUploaded = isUploaded
        self.isUploading = isUploading
        self.uploadingError = uploadingError
        self.downloadingError = downloadingError
        self.uploadingErrorCode = uploadingErrorCode
        self.hasUnresolvedConflicts = hasUnresolvedConflicts
        self.isExcludedFromSync = isExcludedFromSync
        self.isSyncPaused = isSyncPaused
        self.supportsPauseSync = supportsPauseSync
        self.supportsFailUploadOnConflict = supportsFailUploadOnConflict
        self.isPinned = isPinned
        self.sharing = sharing
        self.transferProgress = transferProgress
        self.containerDisplayName = containerDisplayName
    }
}

/// The cloud state of an item as the views show it (DEV-062, DEV-063, DEV-068 … DEV-070,
/// DEV-073).
public struct CloudItemState: Sendable, Hashable {
    /// The availability state (badge, Status column, sorting).
    public var availability: CloudAvailability
    /// The transfer progress 0…1 while syncing, when known.
    public var progress: Double?
    /// A download is running or requested.
    public var isDownloading: Bool
    /// The item has local changes the provider has not uploaded yet: an upload is running or the
    /// item waits for one (``isWaitingToUpload``).
    public var isUploading: Bool
    /// The item is not uploaded yet and no upload is running (offline, or the provider has not
    /// started it): a "Sync pending" item whose badge reads Finder's "Waiting to Upload"
    /// (DEV-062, OPS-G024).
    public var isWaitingToUpload: Bool
    /// The provider's error text (tooltip of the error badge).
    public var errorMessage: String?
    /// The item is shared (people overlay).
    public var isShared: Bool
    /// Owner, permissions and last editor of a shared item.
    public var sharing: CloudSharingInfo?
    /// Pause Syncing is offered (DEV-069).
    public var supportsSyncControls: Bool
    /// Syncing is paused (the command reads Resume Syncing).
    public var isSyncPaused: Bool
    /// Always Keep on This Device is checked (DEV-064).
    public var isPinned: Bool
    /// Don't Sync This Item is checked (also for names ending in `.nosync`).
    public var isExcludedFromSync: Bool

    public init(availability: CloudAvailability, progress: Double? = nil, isDownloading: Bool = false, isUploading: Bool = false,
                isWaitingToUpload: Bool = false, errorMessage: String? = nil, isShared: Bool = false, sharing: CloudSharingInfo? = nil,
                supportsSyncControls: Bool = false, isSyncPaused: Bool = false, isPinned: Bool = false, isExcludedFromSync: Bool = false) {
        self.availability = availability
        self.progress = progress
        self.isDownloading = isDownloading
        self.isUploading = isUploading || isWaitingToUpload
        self.isWaitingToUpload = isWaitingToUpload
        self.errorMessage = errorMessage
        self.isShared = isShared
        self.sharing = sharing
        self.supportsSyncControls = supportsSyncControls
        self.isSyncPaused = isSyncPaused
        self.isPinned = isPinned
        self.isExcludedFromSync = isExcludedFromSync
    }

    /// The badge symbol.
    public var symbolName: String { availability.symbolName }

    /// The people overlay of shared items.
    public var overlaySymbolName: String? { isShared ? "person.2.fill" : nil }

    /// The Availability status text; syncing with a known percentage reads "Sync pending (45 %)".
    public var localizedText: String {
        if availability == .syncing, let percent = percent { return loc("cloud.status.syncingPercent \(percent)") }
        return availability.localizedText
    }

    /// The tooltip of the badge: the status text, plus the provider's error for errors; an item
    /// waiting for its upload shows Finder's badge term "Waiting to Upload".
    public var tooltip: String {
        if let errorMessage, !errorMessage.isEmpty, availability == .error { return loc("cloud.status.errorTooltip \(localizedText) \(errorMessage)") }
        if availability == .pinned { return loc("cloud.status.pinnedTooltip \(localizedText)") }
        if isWaitingToUpload, availability == .syncing { return Self.waitingToUploadText }
        if availability == .cloudOnly { return loc("cloud.status.cloudOnlyTooltip \(localizedText)") }
        return localizedText
    }

    /// "Waiting to Upload" / „Auf Upload warten“: Finder's badge term for an item that is not
    /// uploaded yet while no upload runs (DEV-062, OPS-G024).
    public static var waitingToUploadText: String { loc("cloud.status.waitingToUpload") }

    /// The accessibility text (identical to the Availability status wording).
    public var accessibilityText: String {
        var text = localizedText
        if let sharing { text = loc("cloud.status.a11yShared \(text) \(sharing.sharingStatusText)") }
        return text
    }

    /// The percentage while syncing.
    public var percent: Int? { progress.map { Int((min(max($0, 0), 1) * 100).rounded()) } }

    /// The Core value of `FileItem.cloudStatus`.
    public var coreStatus: CloudItemStatus {
        switch availability {
        case .pinned: .pinned
        case .available: .downloaded
        case .cloudOnly: .cloudOnly
        case .syncing:
            if isWaitingToUpload, !isDownloading { .waitingToUpload }
            else if isUploading, !isDownloading { .uploading(progress: progress) }
            else { .downloading(progress: progress) }
        case .paused: .paused
        case .error, .conflict: .error(message: errorMessage ?? availability.localizedText)
        case .excluded: .excluded
        }
    }

    /// The `cloudStatus`/`availabilityStatus` property value (the enumeration value ID).
    public var propertyValue: PropertyValue { .string(availability.rawValue) }

    /// Whether the item counts as a sync issue in the status bar (DEV-068).
    public var isSyncIssue: Bool { availability == .error || availability == .conflict }
}

/// Maps resource values to the availability state (DEV-062). Priority: excluded (also names
/// ending in `.nosync`), conflict, error, paused, syncing, online-only, pinned, available. An
/// item that is not uploaded yet counts as syncing ("Sync pending") even while no upload runs;
/// its badge then reads "Waiting to Upload".
public enum CloudStatusEvaluator {
    /// The state of an item's resource values.
    public static func state(_ snapshot: CloudResourceSnapshot) -> CloudItemState {
        let excluded = snapshot.isExcludedFromSync || snapshot.name.lowercased().hasSuffix(".nosync")
        let error = snapshot.uploadingError ?? snapshot.downloadingError
        // A cloud-only placeholder is in the cloud by definition, whatever the upload key says.
        let notUploaded = snapshot.isUbiquitous && !snapshot.isUploaded && !snapshot.isUploading
            && snapshot.downloadingStatus != .notDownloaded
        let syncing = snapshot.isDownloading || snapshot.isUploading || notUploaded
            || (snapshot.downloadRequested && snapshot.downloadingStatus == .notDownloaded)
        let availability: CloudAvailability
        if excluded { availability = .excluded }
        else if snapshot.hasUnresolvedConflicts { availability = .conflict }
        else if error != nil { availability = .error }
        else if snapshot.isSyncPaused { availability = .paused }
        else if syncing { availability = .syncing }
        else if snapshot.downloadingStatus == .notDownloaded { availability = .cloudOnly }
        else if snapshot.isPinned { availability = .pinned }
        else { availability = .available }
        // Waiting only while nothing else is shown: a download, an error or a pause wins.
        let isDownloading = snapshot.isDownloading || (snapshot.downloadRequested && snapshot.downloadingStatus == .notDownloaded)
        let waitingToUpload = availability == .syncing && notUploaded && !isDownloading
        return CloudItemState(
            availability: availability, progress: availability == .syncing ? snapshot.transferProgress : nil,
            isDownloading: isDownloading, isUploading: snapshot.isUploading, isWaitingToUpload: waitingToUpload, errorMessage: error,
            isShared: snapshot.sharing != nil, sharing: snapshot.sharing,
            supportsSyncControls: snapshot.supportsPauseSync, isSyncPaused: snapshot.isSyncPaused, isPinned: snapshot.isPinned,
            isExcludedFromSync: excluded
        )
    }

    /// "1 sync issue" / „1 Synchronisierungsproblem“ (plural) for the status bar (DEV-068).
    public static func syncIssuesText(count: Int) -> String { loc("cloud.syncIssues \(count)") }
}
