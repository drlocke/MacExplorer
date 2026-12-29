import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation

// MARK: - Anchors

/// Where a dialog appears: as a sheet on a browser window, or app-modal / as its own window.
public nonisolated struct DialogAnchor: Hashable, Sendable {
    /// The browser window the sheet belongs to; `nil` = app-modal alert or a separate window
    /// (the File Operations window for running jobs, Settings, About).
    public var windowID: UUID?
    /// The job whose row a file-operation sheet belongs to (conflicts, errors, questions).
    public var jobID: UUID?

    /// An anchor.
    public init(windowID: UUID? = nil, jobID: UUID? = nil) {
        self.windowID = windowID
        self.jobID = jobID
    }

    /// No window: an app-modal alert or a separate window.
    public static let application = DialogAnchor()

    /// A sheet on the browser window `id`.
    public static func window(_ id: UUID?) -> DialogAnchor { DialogAnchor(windowID: id) }
}

// MARK: - Generic alerts

/// A button of a generic alert.
public nonisolated struct AlertButton: Hashable, Sendable, Identifiable {
    /// The role of a button.
    public enum Role: String, Hashable, Sendable {
        /// The default button (↩).
        case `default`
        /// The cancel button (⎋).
        case cancel
        /// A destructive action (red on macOS 26).
        case destructive
        /// Any other button.
        case normal
    }

    /// The identifier returned in ``AlertResponse/buttonID``.
    public var id: String
    /// The localized title.
    public var title: String
    /// The role.
    public var role: Role

    /// A button.
    public init(id: String, title: String, role: Role = .normal) {
        self.id = id
        self.title = title
        self.role = role
    }

    /// The localized OK button (default).
    public static var ok: AlertButton { AlertButton(id: "ok", title: loc("dialog.button.ok"), role: .default) }
    /// The localized Cancel button.
    public static var cancel: AlertButton { AlertButton(id: "cancel", title: loc("dialog.button.cancel"), role: .cancel) }
}

/// A generic alert (every alert of the specs that has no dedicated method).
public nonisolated struct AlertRequest: Hashable, Sendable {
    /// The alert style.
    public enum Style: String, Hashable, Sendable {
        /// Information.
        case informational
        /// A warning (yellow triangle).
        case warning
        /// A critical problem.
        case critical
    }

    /// The bold first line.
    public var message: String
    /// The informative text below it.
    public var informativeText: String?
    /// The buttons in macOS order (the first is the rightmost).
    public var buttons: [AlertButton]
    /// The alert style.
    public var style: Style
    /// The title of a "Don't ask again" check box, if offered.
    public var suppressionTitle: String?
    /// Plays the user's alert sound (errors, A11Y-G121).
    public var playsAlertSound: Bool

    /// An alert; OK only by default.
    public init(message: String, informativeText: String? = nil, buttons: [AlertButton] = [.ok], style: Style = .informational,
                suppressionTitle: String? = nil, playsAlertSound: Bool = false) {
        self.message = message
        self.informativeText = informativeText
        self.buttons = buttons
        self.style = style
        self.suppressionTitle = suppressionTitle
        self.playsAlertSound = playsAlertSound
    }
}

/// The answer to a generic alert.
public nonisolated struct AlertResponse: Hashable, Sendable {
    /// The identifier of the chosen button (the cancel button's for ⎋ or a dismissed sheet).
    public var buttonID: String
    /// Whether the suppression check box was checked.
    public var suppressesFutureAlerts: Bool

    /// A response.
    public init(buttonID: String, suppressesFutureAlerts: Bool = false) {
        self.buttonID = buttonID
        self.suppressesFutureAlerts = suppressesFutureAlerts
    }
}

// MARK: - Delete

/// The answer to a delete confirmation (OPS-076, OPS-077, DEV-100).
public nonisolated struct DeleteConfirmationResponse: Hashable, Sendable {
    /// Whether the user confirmed.
    public var confirmed: Bool
    /// "Don't ask again" (only when ``DeleteConfirmation/offersSuppression``).
    public var suppressesFutureConfirmations: Bool

    /// A response.
    public init(confirmed: Bool, suppressesFutureConfirmations: Bool = false) {
        self.confirmed = confirmed
        self.suppressesFutureConfirmations = suppressesFutureConfirmations
    }
}

// MARK: - Rename

/// The extension change warning (OPS-088): "If you change a file name extension, the file
/// might become unusable. Are you sure you want to change it?".
public nonisolated struct ExtensionChangeRequest: Hashable, Sendable {
    /// The item being renamed.
    public var item: URL
    /// The old extension without the dot (`nil` = none).
    public var oldExtension: String?
    /// The new extension without the dot (`nil` = removed).
    public var newExtension: String?
    /// The warning (``NameValidator/Issue/extensionChange(from:to:)`` text).
    public var message: String
    /// "Use “.md”" / „„.md“ verwenden“ (or "Remove Extension" when removed).
    public var useTitle: String
    /// "Keep “.txt”" / „„.txt“ beibehalten“ (or "Don’t Add Extension" when there was none).
    public var keepTitle: String

    /// A request.
    public init(item: URL, oldExtension: String?, newExtension: String?, message: String, useTitle: String, keepTitle: String) {
        self.item = item
        self.oldExtension = oldExtension
        self.newExtension = newExtension
        self.message = message
        self.useTitle = useTitle
        self.keepTitle = keepTitle
    }
}

/// The answer to ``ExtensionChangeRequest``.
public nonisolated enum ExtensionChangeChoice: String, Hashable, Sendable {
    /// Use the new extension.
    case useNew
    /// Keep the old extension with the new base name.
    case keepOld
    /// ⎋: return to the editor.
    case cancel
}

/// The dot-name question (OPS-093).
public nonisolated struct LeadingDotRequest: Hashable, Sendable {
    /// The proposed name.
    public var name: String
    /// "Are you sure you want to use a name that begins with a dot “.”? …"
    public var message: String
    /// "The item will be hidden unless hidden items are shown."
    public var informativeText: String?
    /// "Use “.”" / „„.“ verwenden“.
    public var useTitle: String

    /// A request.
    public init(name: String, message: String, informativeText: String?, useTitle: String) {
        self.name = name
        self.message = message
        self.informativeText = informativeText
        self.useTitle = useTitle
    }
}

/// A rename onto an existing name (OPS-089).
public nonisolated struct RenameConflictRequest: Hashable, Sendable {
    /// What collides.
    public enum Kind: Hashable, Sendable {
        /// A file onto a file: offer the keep-both name.
        case file(suggestedName: String)
        /// A folder onto a folder: offer Merge.
        case folder
        /// A file onto a folder or the other way round (OPS-063): nothing but Cancel.
        case typeMismatch
    }

    /// The item being renamed.
    public var item: URL
    /// The existing item with the wanted name.
    public var existing: URL
    /// The wanted name.
    public var proposedName: String
    /// What collides.
    public var kind: Kind
    /// The first line ("There is already a file with the same name in this location.").
    public var message: String
    /// The question ("Do you want to rename “a.txt” to “b (2).txt”?").
    public var informativeText: String?
    /// The confirm button ("Rename to “b (2).txt”", "Merge"); `nil` for a type mismatch.
    public var confirmTitle: String?
    /// Size and modification date of both items for the comparison rows.
    public var itemSize: Int64?
    public var itemDateModified: Date?
    public var existingSize: Int64?
    public var existingDateModified: Date?

    /// A request.
    public init(item: URL, existing: URL, proposedName: String, kind: Kind, message: String, informativeText: String?, confirmTitle: String?,
                itemSize: Int64? = nil, itemDateModified: Date? = nil, existingSize: Int64? = nil, existingDateModified: Date? = nil) {
        self.item = item
        self.existing = existing
        self.proposedName = proposedName
        self.kind = kind
        self.message = message
        self.informativeText = informativeText
        self.confirmTitle = confirmTitle
        self.itemSize = itemSize
        self.itemDateModified = itemDateModified
        self.existingSize = existingSize
        self.existingDateModified = existingDateModified
    }
}

/// The answer to ``RenameConflictRequest``.
public nonisolated enum RenameConflictChoice: String, Hashable, Sendable {
    /// Rename to the suggested keep-both name.
    case renameToSuggestion
    /// Merge the folders (move-merge job with the conflict UI).
    case merge
    /// Return to the editor with the text selected.
    case cancel
}

// MARK: - Navigation alerts

/// "Location is not available" (NAV-150).
public nonisolated struct LocationUnavailableRequest: Hashable, Sendable {
    /// The location the user tried to open.
    public var location: Location
    /// "Location is not available" / „Speicherort nicht verfügbar“ (key `location.unavailable.title`).
    public var title: String
    /// The Windows-derived text with the path (key `location.unavailable.message`).
    public var message: String
    /// Whether Reconnect is offered (a known network volume).
    public var offersReconnect: Bool
    /// The share to remount for Reconnect.
    public var remountURL: URL?

    /// A request.
    public init(location: Location, title: String, message: String, offersReconnect: Bool, remountURL: URL?) {
        self.location = location
        self.title = title
        self.message = message
        self.offersReconnect = offersReconnect
        self.remountURL = remountURL
    }
}

/// The answer to ``LocationUnavailableRequest``.
public nonisolated enum LocationUnavailableChoice: String, Hashable, Sendable {
    /// OK: the navigation is rolled back.
    case ok
    /// Try Again: the navigation runs again.
    case tryAgain
    /// Reconnect: remount the share, then navigate.
    case reconnect
}

/// "You don't have permission to access “%@”." with [OK] (NAV-151, NAV-G024).
public nonisolated struct AccessDeniedRequest: Hashable, Sendable {
    /// The folder that blocks the path (an ancestor without search permission).
    public var blockingFolder: URL
    /// The message.
    public var message: String

    /// A request.
    public init(blockingFolder: URL, message: String) {
        self.blockingFolder = blockingFolder
        self.message = message
    }
}

/// The drop-box warning (NAV-G022), one per operation.
public nonisolated struct DropBoxWarningRequest: Hashable, Sendable {
    /// The write-only destination.
    public var destination: URL
    /// "You can put items into “%@”, but you won’t be able to see them. Do you want to continue?"
    public var message: String
    /// The number of items of the operation.
    public var itemCount: Int

    /// A request.
    public init(destination: URL, message: String, itemCount: Int) {
        self.destination = destination
        self.message = message
        self.itemCount = itemCount
    }
}

/// A broken alias or link (DEV-178).
public nonisolated struct BrokenAliasRequest: Hashable, Sendable {
    /// The alias or symbolic link.
    public var alias: URL
    /// The recorded target path, when known.
    public var rawTarget: String?
    /// "The operation can’t be completed because the original item for “X” can’t be found."
    public var message: String
    /// Whether the item is an alias (Fix Alias… is offered) or a symbolic link.
    public var isAlias: Bool

    /// A request.
    public init(alias: URL, rawTarget: String?, message: String, isAlias: Bool) {
        self.alias = alias
        self.rawTarget = rawTarget
        self.message = message
        self.isAlias = isAlias
    }
}

/// The answer to ``BrokenAliasRequest``.
public nonisolated enum BrokenAliasChoice: String, Hashable, Sendable {
    /// Move the alias to the Trash.
    case deleteAlias
    /// Choose a new original (`file.fixAlias`).
    case fixAlias
    /// Close the alert.
    case ok
}

/// A problem found before an undo or redo (OPS-110, DEVICES-G9).
public nonisolated struct UndoProblemRequest: Hashable, Sendable {
    /// What the sheet offers.
    public enum Kind: Hashable, Sendable {
        /// Every item is on a disconnected volume: [OK] keeps the entry, [Skip This Step] discards it.
        case volumeDisconnected
        /// Some items can still be undone: [Undo Remaining] [Cancel].
        case partial
        /// Nothing can be undone: [OK] discards the entry.
        case impossible
        /// Created items changed since: [Move to Trash] [Cancel].
        case needsConfirmation
    }

    /// The kind.
    public var kind: Kind
    /// "Can’t undo “Move to Trash”." and the detail of ``UndoRecord/message(for:)``.
    public var message: String
    /// The action name.
    public var actionName: String
    /// Whether the problem concerns Redo.
    public var isRedo: Bool

    /// A request.
    public init(kind: Kind, message: String, actionName: String, isRedo: Bool) {
        self.kind = kind
        self.message = message
        self.actionName = actionName
        self.isRedo = isRedo
    }
}

/// The answer to ``UndoProblemRequest``.
public nonisolated enum UndoProblemChoice: String, Hashable, Sendable {
    /// Keep the entry (OK).
    case keep
    /// Discard the entry without undoing (Skip This Step; nothing is registered for redo).
    case skipStep
    /// Undo the remaining items (or confirm moving changed items to the Trash).
    case proceed
    /// Cancel: the entry stays.
    case cancel
}

/// "Sorting by Dimensions needs to read 4,812 files on “server”. Continue?" (VIEWS-G272).
public nonisolated struct MetadataReadConfirmation: Hashable, Sendable {
    /// The property that needs the reads.
    public var property: PropertyKey
    /// The number of files to read.
    public var itemCount: Int
    /// The server or volume name.
    public var volumeName: String
    /// The question.
    public var message: String

    /// A request.
    public init(property: PropertyKey, itemCount: Int, volumeName: String, message: String) {
        self.property = property
        self.itemCount = itemCount
        self.volumeName = volumeName
        self.message = message
    }
}

// MARK: - Dialog windows and sheets

/// The Properties window (DialogsUI, PANE area).
public nonisolated struct PropertiesRequest: Hashable, Sendable {
    /// The tab to show first.
    public enum Tab: String, Hashable, Sendable {
        case general, security, details, previousVersions, customize, alias, volume, sharing, signature
    }

    /// The tabs of a drive's Properties window beyond ``Tab`` (Tools ▸ Check…, Hardware;
    /// PANE-147, PANE-148).
    public enum VolumeTab: String, Hashable, Sendable, CaseIterable {
        /// Tools (Error checking, Optimize).
        case tools
        /// Hardware (the disk's device, bus and TRIM).
        case hardware
    }

    /// The items (one window for one item or a multi-selection).
    public var items: [URL]
    /// A virtual location's properties (This Mac, Trash, a library) instead of items.
    public var location: Location?
    /// The tab to select.
    public var tab: Tab?
    /// The drive tab to select; when set it wins over ``tab``, which then names the fallback
    /// (`.volume`) for presenters that show only the ``Tab`` tabs.
    public var volumeTab: VolumeTab?

    /// A request.
    public init(items: [URL], location: Location? = nil, tab: Tab? = nil) {
        self.items = items
        self.location = location
        self.tab = tab
    }

    /// A request for a drive tab (Tools, Hardware) of a volume's Properties window; ``tab`` is
    /// `.volume`.
    public init(volume: URL, volumeTab: VolumeTab) {
        self.init(items: [volume], tab: .volume)
        self.volumeTab = volumeTab
    }
}

/// Choose Details (VIEW-020): a checkable, reorderable property list with widths.
public nonisolated struct ChooseDetailsRequest: Hashable, Sendable {
    /// The location whose columns change.
    public var location: Location
    /// The current columns in order.
    public var columns: [ColumnSetting]
    /// What else decides the offered columns (DEV-125): inside iCloud Drive or a File Provider
    /// domain the cloud columns, inside a Git repository the Git columns, like the column
    /// header menu (``TabModel/propertyLocationContext``).
    public var locationContext: PropertyCatalog.LocationContext

    /// A request.
    public init(location: Location, columns: [ColumnSetting], locationContext: PropertyCatalog.LocationContext = PropertyCatalog.LocationContext()) {
        self.location = location
        self.columns = columns
        self.locationContext = locationContext
    }
}

/// Batch rename (OPS-094): the sheet computes the preview with ``RenamePlan``.
public nonisolated struct BulkRenameRequest: Hashable, Sendable {
    /// The items in view order.
    public var items: [FileItem]
    /// The rules used last time (`ui.batchRename.lastRules`).
    public var lastRules: [SettingValue]

    /// A request.
    public init(items: [FileItem], lastRules: [SettingValue]) {
        self.items = items
        self.lastRules = lastRules
    }
}

/// One rename of a batch.
public nonisolated struct BatchRenameEntry: Hashable, Sendable {
    /// The item.
    public var url: URL
    /// The new display name.
    public var newName: String

    /// An entry.
    public init(url: URL, newName: String) {
        self.url = url
        self.newName = newName
    }
}

/// The result of the batch rename sheet.
public nonisolated struct BulkRenameResult: Hashable, Sendable {
    /// The renames to perform (one undo step "Batch Rename").
    public var renames: [BatchRenameEntry]
    /// The rules to remember.
    public var rules: [SettingValue]

    /// A result.
    public init(renames: [BatchRenameEntry], rules: [SettingValue]) {
        self.renames = renames
        self.rules = rules
    }
}

/// Create Archive… (DEV-084).
public nonisolated struct CreateArchiveRequest: Hashable, Sendable {
    /// The items to compress.
    public var items: [URL]
    /// Where the archive is created.
    public var destinationFolder: URL
    /// The proposed base name.
    public var suggestedBaseName: String
    /// The options used last time.
    public var lastOptions: AppSettings.CreateArchiveOptions

    /// A request.
    public init(items: [URL], destinationFolder: URL, suggestedBaseName: String, lastOptions: AppSettings.CreateArchiveOptions) {
        self.items = items
        self.destinationFolder = destinationFolder
        self.suggestedBaseName = suggestedBaseName
        self.lastOptions = lastOptions
    }
}

/// The result of Create Archive….
public nonisolated struct CreateArchiveResult: Hashable, Sendable {
    /// The base name without extension.
    public var baseName: String
    /// The chosen options.
    public var options: AppSettings.CreateArchiveOptions
    /// The password (ZIP encryption, 7z), passed to tools only through standard input.
    public var password: ArchivePassword?
    /// Whether the macOS metadata (AppleDouble) is included.
    public var includesMacMetadata: Bool

    /// A result.
    public init(baseName: String, options: AppSettings.CreateArchiveOptions, password: ArchivePassword?, includesMacMetadata: Bool) {
        self.baseName = baseName
        self.options = options
        self.password = password
        self.includesMacMetadata = includesMacMetadata
    }
}

/// Extract All… (DEV-083).
public nonisolated struct ExtractArchiveRequest: Hashable, Sendable {
    /// The archive.
    public var archive: URL
    /// The proposed destination (a folder named after the archive).
    public var suggestedDestination: URL
    /// `ui.extractArchive.showWhenComplete`.
    public var showsFilesWhenComplete: Bool

    /// A request.
    public init(archive: URL, suggestedDestination: URL, showsFilesWhenComplete: Bool) {
        self.archive = archive
        self.suggestedDestination = suggestedDestination
        self.showsFilesWhenComplete = showsFilesWhenComplete
    }
}

/// The result of Extract All….
public nonisolated struct ExtractArchiveResult: Hashable, Sendable {
    /// The destination folder.
    public var destination: URL
    /// "Show extracted files when complete".
    public var showsFilesWhenComplete: Bool

    /// A result.
    public init(destination: URL, showsFilesWhenComplete: Bool) {
        self.destination = destination
        self.showsFilesWhenComplete = showsFilesWhenComplete
    }
}

/// Connect to Server (DEV-044, "Map network drive").
public nonisolated struct ConnectToServerRequest: Hashable, Sendable {
    /// The address to prefill.
    public var initialAddress: String?
    /// Recent servers (newest first).
    public var recentServers: [URL]
    /// Favorite servers.
    public var favoriteServers: [URL]

    /// A request.
    public init(initialAddress: String? = nil, recentServers: [URL] = [], favoriteServers: [URL] = []) {
        self.initialAddress = initialAddress
        self.recentServers = recentServers
        self.favoriteServers = favoriteServers
    }
}

/// The result of Connect to Server.
public nonisolated struct ConnectToServerResult: Hashable, Sendable {
    /// The server URL (`smb://server/share`).
    public var url: URL
    /// "Reconnect at login".
    public var reconnectsAtLogin: Bool
    /// "Connect using different credentials".
    public var usesOtherCredentials: Bool
    /// The drive letter chosen in the Windows-style option, if any.
    public var driveLetter: String?
    /// "Keep in the server list" (SRV-009).
    public var keepsAsServer: Bool

    /// A result.
    public init(url: URL, reconnectsAtLogin: Bool, usesOtherCredentials: Bool, driveLetter: String? = nil, keepsAsServer: Bool = false) {
        self.url = url
        self.reconnectsAtLogin = reconnectsAtLogin
        self.usesOtherCredentials = usesOtherCredentials
        self.driveLetter = driveLetter
        self.keepsAsServer = keepsAsServer
    }
}

/// The sheet for a server (SRV-006).
public nonisolated struct ServerEditorRequest: Hashable, Sendable {
    /// The server to edit; for a new one the values to start with.
    public var server: ServerEntry
    /// Whether the server is new.
    public var isNew: Bool
    /// The names of the groups.
    public var groups: [String]
    /// The name of the server's group, empty without one.
    public var groupName: String
    /// The logins with a saved password (SRV-011).
    public var savedPasswords: Set<ServerPasswordKey>

    /// A request.
    public init(server: ServerEntry, isNew: Bool, groups: [String] = [], groupName: String = "", savedPasswords: Set<ServerPasswordKey> = []) {
        self.savedPasswords = savedPasswords
        self.server = server
        self.isNew = isNew
        self.groups = groups
        self.groupName = groupName
    }
}

/// The saved server.
public nonisolated struct ServerEditorResult: Hashable, Sendable {
    /// The server; its ``ServerEntry/groupID`` is the one of the request.
    public var server: ServerEntry
    /// The group chosen or typed, empty for none. A new name makes a new group.
    public var groupName: String
    /// The passwords to save and to delete (SRV-011).
    public var passwordChanges: [ServerPasswordKey: ServerPasswordChange]

    /// A result.
    public init(server: ServerEntry, groupName: String = "", passwordChanges: [ServerPasswordKey: ServerPasswordChange] = [:]) {
        self.passwordChanges = passwordChanges
        self.server = server
        self.groupName = groupName
    }
}

/// The checklist of the SSH import (SRV-009).
public nonisolated struct SSHImportRequest: Hashable, Sendable {
    /// The hosts of `~/.ssh/config`.
    public var hosts: [SSHConfigHost]
    /// The names whose servers exist already; they start unchecked.
    public var existing: Set<String>
    /// The names of the groups.
    public var groups: [String]

    /// A request.
    public init(hosts: [SSHConfigHost], existing: Set<String> = [], groups: [String] = []) {
        self.hosts = hosts
        self.existing = existing
        self.groups = groups
    }
}

/// The hosts to import.
public nonisolated struct SSHImportResult: Hashable, Sendable {
    /// The checked hosts.
    public var hosts: [SSHConfigHost]
    /// The group for them, empty for none.
    public var groupName: String

    /// A result.
    public init(hosts: [SSHConfigHost], groupName: String = "") {
        self.hosts = hosts
        self.groupName = groupName
    }
}

/// The result of Add a Network Location (DEV-049).
public nonisolated struct AddNetworkLocationResult: Hashable, Sendable {
    /// The address.
    public var url: URL
    /// The display name.
    public var name: String
    /// "Open this network location when I click Finish" (DEV-049): the new location opens in
    /// the active tab after it was added.
    public var opensWhenDone: Bool

    /// A result.
    public init(url: URL, name: String, opensWhenDone: Bool = false) {
        self.url = url
        self.name = name
        self.opensWhenDone = opensWhenDone
    }
}

/// Open With ▸ Choose Application… (DEV-185, D-68).
public nonisolated struct ChooseApplicationRequest: Hashable, Sendable {
    /// The items to open.
    public var items: [URL]
    /// The applications Launch Services suggests.
    public var list: OpenWithList?

    /// A request.
    public init(items: [URL], list: OpenWithList?) {
        self.items = items
        self.list = list
    }
}

/// The result of Choose Application.
public nonisolated struct ChooseApplicationResult: Hashable, Sendable {
    /// The chosen app.
    public var applicationURL: URL
    /// *Always* (type-wide default) instead of *Just Once* (D-68).
    public var always: Bool

    /// A result.
    public init(applicationURL: URL, always: Bool) {
        self.applicationURL = applicationURL
        self.always = always
    }
}

/// A folder picker (Move To, Copy To, Extract To, Choose Folder…, start location Other…, Fix Alias…).
public nonisolated struct FolderPickerRequest: Hashable, Sendable {
    /// What the picker is for (title and button).
    public enum Purpose: String, Hashable, Sendable {
        case moveTo, copyTo, extractTo, chooseFolder, startLocation, fixAlias, newLibraryLocation, gitRepository
    }

    /// What the picker is for.
    public var purpose: Purpose
    /// The number of items the operation concerns.
    public var itemCount: Int
    /// Recent destinations (OPS-019), enabled ones first.
    public var recentDestinations: [URL]
    /// The folder shown first.
    public var initialFolder: URL?
    /// Whether files may be chosen (Fix Alias… chooses any item).
    public var allowsFiles: Bool
    /// The name of the one item the operation concerns: "Select the place where you want to move
    /// “a.txt”" (OPS-017, OPS-018); `nil` for several items (the count is used).
    public var itemName: String?
    /// Whether several folders may be chosen (Search Again In ▸ Custom…, SRCH-013); the result
    /// comes from ``DialogPresenting/chooseFolders(_:anchor:)``.
    public var allowsMultipleSelection: Bool

    /// A request.
    public init(purpose: Purpose, itemCount: Int = 0, recentDestinations: [URL] = [], initialFolder: URL? = nil, allowsFiles: Bool = false,
                itemName: String? = nil, allowsMultipleSelection: Bool = false) {
        self.purpose = purpose
        self.itemCount = itemCount
        self.recentDestinations = recentDestinations
        self.initialFolder = initialFolder
        self.allowsFiles = allowsFiles
        self.itemName = itemName
        self.allowsMultipleSelection = allowsMultipleSelection
    }
}

/// Go to Folder (D-35).
public nonisolated struct GoToFolderRequest: Hashable, Sendable {
    /// The text to prefill.
    public var initialText: String
    /// The address history (newest first).
    public var history: [String]
    /// The folder relative input resolves against.
    public var currentLocation: Location

    /// A request.
    public init(initialText: String, history: [String], currentLocation: Location) {
        self.initialText = initialText
        self.history = history
        self.currentLocation = currentLocation
    }
}

/// New ▸ from a template (D-44).
public nonisolated struct NewFromTemplateRequest: Hashable, Sendable {
    /// The folder the item is created in.
    public var destination: URL
    /// The templates to offer.
    public var templates: [NewItemTemplate]

    /// A request.
    public init(destination: URL, templates: [NewItemTemplate]) {
        self.destination = destination
        self.templates = templates
    }
}

/// The result of the template sheet.
public nonisolated struct NewFromTemplateResult: Hashable, Sendable {
    /// The chosen template.
    public var template: NewItemTemplate
    /// The name to use (empty = the template's default name).
    public var name: String

    /// A result.
    public init(template: NewItemTemplate, name: String) {
        self.template = template
        self.name = name
    }
}

/// File ▸ New ▸ Alias… (OPS-102): the folder the new alias is created in.
public nonisolated struct NewAliasRequest: Hashable, Sendable {
    /// The folder of the new alias (typed relative locations are resolved against it).
    public var folder: URL

    /// A request.
    public init(folder: URL) {
        self.folder = folder
    }
}

/// The answer of the New Alias wizard (OPS-102): what to create and its name (step 2).
public nonisolated struct NewAliasResult: Hashable, Sendable {
    /// What the new item points to.
    public enum Target: Hashable, Sendable {
        /// A file, folder, app or volume: an alias (OPS-101, `files.aliasKind`).
        case item(URL)
        /// An `http`, `https` or `mailto` address: an internet shortcut (OPS-103).
        case internetShortcut(URL)
        /// A server address (`smb`, `afp`, `ftp`, `vnc` …): a location file (`.inetloc`).
        case locationFile(URL)
    }

    /// The target.
    public var target: Target
    /// The name typed on step 2.
    public var name: String

    /// A result.
    public init(target: Target, name: String) {
        self.target = target
        self.name = name
    }
}

/// Save Search (SRCH-089).
public nonisolated struct SaveSearchRequest: Hashable, Sendable {
    /// The search.
    public var request: SearchRequest
    /// The proposed file name.
    public var suggestedName: String
    /// The proposed folder (`~/Library/Saved Searches`).
    public var suggestedFolder: URL

    /// A request.
    public init(request: SearchRequest, suggestedName: String, suggestedFolder: URL) {
        self.request = request
        self.suggestedName = suggestedName
        self.suggestedFolder = suggestedFolder
    }
}

/// The result of Save Search.
public nonisolated struct SaveSearchResult: Hashable, Sendable {
    /// Where the `.savedSearch` file goes.
    public var url: URL
    /// "Add to Quick access" (D-59).
    public var addsToQuickAccess: Bool
    /// The tags entered in the save panel, set on the `.savedSearch` file (SRCH-089).
    public var tags: [String]

    /// A result.
    public init(url: URL, addsToQuickAccess: Bool, tags: [String] = []) {
        self.url = url
        self.addsToQuickAccess = addsToQuickAccess
        self.tags = tags
    }
}

// MARK: - Opening many items and network drives

/// What a confirmation before opening many items does (`files.confirmOpeningMoreThan` applies to
/// Open, Print and Edit, CMD-196, D-68).
public nonisolated enum OpeningVerb: String, Hashable, Sendable, CaseIterable {
    /// Open (File ▸ Open, ↩, double-click).
    case open
    /// Print (File ▸ Print).
    case print
    /// Edit (Edit with <app>, DEV-150).
    case edit
}

/// Disconnect Network Drive… (DEV-048): the mounted shares and saved mappings the user chooses
/// from with check boxes.
public nonisolated struct DisconnectNetworkDrivesRequest: Hashable, Sendable {
    /// One mounted share or saved mapping.
    public struct Drive: Hashable, Sendable, Identifiable {
        /// The identity returned in the result (the mount point path of a mounted share, the
        /// mapping's identity for a saved mapping without mounted share).
        public var id: String
        /// The label ("Projects on nas (Z:)").
        public var title: String
        /// The share (`smb://nas/Projects`), when known.
        public var url: URL?
        /// Whether the share is mounted now (otherwise only the saved mapping is removed).
        public var isMounted: Bool
        /// Whether the drive is saved as a mapping ("Reconnect at sign-in").
        public var isMapping: Bool
        /// Whether its check box starts checked.
        public var isChecked: Bool

        /// A drive.
        public init(id: String, title: String, url: URL? = nil, isMounted: Bool, isMapping: Bool, isChecked: Bool = true) {
            self.id = id
            self.title = title
            self.url = url
            self.isMounted = isMounted
            self.isMapping = isMapping
            self.isChecked = isChecked
        }
    }

    /// The drives in list order.
    public var drives: [Drive]

    /// A request.
    public init(drives: [Drive]) {
        self.drives = drives
    }

    /// "Disconnect 3 network drives?" / „3 Netzlaufwerke trennen?“.
    public var question: String { loc("dialog.disconnectDrives.question \(drives.count)") }
}

/// A step of the onboarding (DEV-199, MAC-G030).
public nonisolated enum OnboardingStep: String, Hashable, Sendable, CaseIterable {
    case welcome, fullDiskAccess, finderSidebarImport, defaultFileViewer, launchAtLogin, globalShortcut
}

/// The onboarding window.
public nonisolated struct OnboardingRequest: Hashable, Sendable {
    /// The steps to show, in order.
    public var steps: [OnboardingStep]
    /// The current Full Disk Access state.
    public var fullDiskAccess: PrivacyAccessStatus?

    /// A request.
    public init(steps: [OnboardingStep], fullDiskAccess: PrivacyAccessStatus? = nil) {
        self.steps = steps
        self.fullDiskAccess = fullDiskAccess
    }
}

/// The result of the onboarding.
public nonisolated struct OnboardingResult: Hashable, Sendable {
    /// The steps the user completed (stored in `ui.onboarding.completedSteps`).
    public var completedSteps: [OnboardingStep]

    /// A result.
    public init(completedSteps: [OnboardingStep]) {
        self.completedSteps = completedSteps
    }
}

// MARK: - The contract

/// Every dialog the specification requires. Implemented by ExplorerDialogsUI and injected into
/// ``AppModel/dialogs`` by the app; the model, the operation center and the command handlers
/// only talk to this protocol (they never import a UI package).
///
/// Methods are `async` and return typed results; a dismissed sheet returns the cancel answer.
/// Sheets for running jobs (conflicts, errors, questions) must end when the calling task is
/// cancelled (the user cancelled the job from its row). `RecordingDialogPresenter` (ExplorerModelTestSupport) is the
/// scriptable test double.
public protocol DialogPresenting: AnyObject {
    // File operations (the engine's delegates, bridged by FileOperationCenter).

    /// "Replace or Skip Files" and the detailed "File Conflicts" dialog, including folder merges
    /// (OPS-059 … OPS-063, D-41). Rows that are not checked are skipped.
    func resolveConflicts(_ conflicts: [FileConflict], job: OperationProgress, anchor: DialogAnchor) async -> ConflictAnswer
    /// The error sheets with Try Again / Skip / Cancel and "Continue as Administrator" (OPS-065 … OPS-074).
    func recover(from failure: OperationFailure, job: OperationProgress, anchor: DialogAnchor) async -> ErrorRecoveryDecision
    /// A question of a running job (locked items, cloud warnings, zip bombs, free space …).
    func answer(_ question: OperationQuestion, job: OperationProgress, anchor: DialogAnchor) async -> OperationAnswer
    /// The one delete confirmation of an operation (OPS-076, OPS-077, DEV-100, MAC-G041 …).
    func confirmDelete(_ confirmation: DeleteConfirmation, anchor: DialogAnchor) async -> DeleteConfirmationResponse
    /// Shows the File Operations window (a click on the status bar activity item, PANE-104).
    func showFileOperations()

    // Rename.

    /// The extension change warning (OPS-088).
    func confirmExtensionChange(_ request: ExtensionChangeRequest, anchor: DialogAnchor) async -> ExtensionChangeChoice
    /// The dot-name question (OPS-093); `true` = Use “.”.
    func confirmLeadingDot(_ request: LeadingDotRequest, anchor: DialogAnchor) async -> Bool
    /// A rename onto an existing name (OPS-089).
    func resolveRenameConflict(_ request: RenameConflictRequest, anchor: DialogAnchor) async -> RenameConflictChoice
    /// Batch rename (OPS-094); `nil` = cancelled.
    func bulkRename(_ request: BulkRenameRequest, anchor: DialogAnchor) async -> BulkRenameResult?

    // Navigation and opening.

    /// "Location is not available" (NAV-150).
    func showLocationUnavailable(_ request: LocationUnavailableRequest, anchor: DialogAnchor) async -> LocationUnavailableChoice
    /// A typed path blocked by an ancestor (NAV-151).
    func showAccessDenied(_ request: AccessDeniedRequest, anchor: DialogAnchor) async
    /// The drop-box warning (NAV-G022); `true` = OK.
    func confirmDropBox(_ request: DropBoxWarningRequest, anchor: DialogAnchor) async -> Bool
    /// A broken alias or link (DEV-178).
    func showBrokenAlias(_ request: BrokenAliasRequest, anchor: DialogAnchor) async -> BrokenAliasChoice
    /// "Connect to “server” to open “X”?" (DEV-176); `true` = Connect.
    func confirmConnect(server: String, itemName: String, anchor: DialogAnchor) async -> Bool
    /// Opening more than `files.confirmOpeningMoreThan` items (D-68); `true` = open.
    func confirmOpeningMany(count: Int, anchor: DialogAnchor) async -> Bool
    /// Choose Application… (DEV-185); `nil` = cancelled.
    func chooseApplication(_ request: ChooseApplicationRequest, anchor: DialogAnchor) async -> ChooseApplicationResult?
    /// Go to Folder (D-35); returns the typed text or `nil`.
    func goToFolder(_ request: GoToFolderRequest, anchor: DialogAnchor) async -> String?

    // Undo.

    /// A problem found before an undo or redo (OPS-110, DEVICES-G9).
    func showUndoProblem(_ request: UndoProblemRequest, anchor: DialogAnchor) async -> UndoProblemChoice

    // Views.

    /// The VIEWS-G272 confirmation before reading metadata of many network files; `true` = Continue.
    func confirmMetadataRead(_ request: MetadataReadConfirmation, anchor: DialogAnchor) async -> Bool
    /// Choose Details (VIEW-020); `nil` = cancelled.
    func chooseDetails(_ request: ChooseDetailsRequest, anchor: DialogAnchor) async -> [ColumnSetting]?
    /// Customize Command Bar… (D-17).
    func customizeCommandBar(anchor: DialogAnchor)

    // Item dialogs.

    /// Opens a Properties window.
    func showProperties(_ request: PropertiesRequest)
    /// Create Archive…; `nil` = cancelled.
    func createArchive(_ request: CreateArchiveRequest, anchor: DialogAnchor) async -> CreateArchiveResult?
    /// Extract All…; `nil` = cancelled.
    func extractArchive(_ request: ExtractArchiveRequest, anchor: DialogAnchor) async -> ExtractArchiveResult?
    /// A folder picker (Move To, Copy To …); `nil` = cancelled.
    func chooseFolder(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> URL?
    /// New ▸ from a template; `nil` = cancelled.
    func newFromTemplate(_ request: NewFromTemplateRequest, anchor: DialogAnchor) async -> NewFromTemplateResult?
    /// Save Search; `nil` = cancelled.
    func saveSearch(_ request: SaveSearchRequest, anchor: DialogAnchor) async -> SaveSearchResult?
    /// The New Alias wizard (OPS-102): the target and its name; `nil` = cancelled.
    func newAlias(_ request: NewAliasRequest, anchor: DialogAnchor) async -> NewAliasResult?

    // Network.

    /// Connect to Server; `nil` = cancelled.
    func connectToServer(_ request: ConnectToServerRequest, anchor: DialogAnchor) async -> ConnectToServerResult?
    /// Add a Network Location; `nil` = cancelled.
    func addNetworkLocation(anchor: DialogAnchor) async -> AddNetworkLocationResult?

    // App windows.

    /// Opens the Settings window (`nil` = the last selected tab).
    func showSettings(tab: SettingsTab?)
    /// Opens Help ▸ Shortcut Diagnostics… (MENUS-G3).
    func showShortcutDiagnostics()
    /// The onboarding.
    func showOnboarding(_ request: OnboardingRequest) async -> OnboardingResult
    /// About MacExplorer.
    func showAbout()
    /// A generic alert.
    func showAlert(_ request: AlertRequest, anchor: DialogAnchor) async -> AlertResponse

    // Additions of wave 4 round 3. Each has a default implementation (below) that falls back to
    // the methods above, so presenters written before them keep working.

    /// The delete confirmation with the items it concerns: for one item the sheet shows its
    /// icon, type, size and date (OPS-076). Default: ``confirmDelete(_:anchor:)``.
    func confirmDelete(_ confirmation: DeleteConfirmation, items: [URL], anchor: DialogAnchor) async -> DeleteConfirmationResponse
    /// The confirmation before opening, printing or editing more than
    /// `files.confirmOpeningMoreThan` items (CMD-196, D-68); `true` = go on. Default:
    /// ``confirmOpeningMany(count:anchor:)``.
    func confirmOpeningMany(count: Int, verb: OpeningVerb, anchor: DialogAnchor) async -> Bool
    /// "MacExplorer can’t find “xyz”." with the hint and [Go to “…”] when a close match exists
    /// (NAV-052); `true` = go to the suggestion. Default: a generic alert with the same texts.
    func showCantFind(_ notFound: AddressResolution.NotFound, anchor: DialogAnchor) async -> Bool
    /// Whether the File Operations window is shown (the check mark of Window ▸ File Operations,
    /// OPS-041). Default: `false`.
    var isFileOperationsShown: Bool { get }
    /// Hides the File Operations window (Window ▸ File Operations while it is shown). Default:
    /// nothing.
    func hideFileOperations()
    /// A folder picker that returns several folders (``FolderPickerRequest/allowsMultipleSelection``,
    /// Search Again In ▸ Custom…, SRCH-013); `nil` = cancelled. Default: the single-folder
    /// picker.
    func chooseFolders(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> [URL]?
    /// Disconnect Network Drive… (DEV-048): the identities of the checked drives, `nil` =
    /// cancelled. Default: an alert that lists every drive and disconnects all of them.
    func chooseNetworkDrivesToDisconnect(_ request: DisconnectNetworkDrivesRequest, anchor: DialogAnchor) async -> [String]?
    /// Whether the presenter has a clipboard window (Edit ▸ Show Clipboard is disabled
    /// otherwise, CMD-502). Default: `false`.
    var canShowClipboard: Bool { get }
    /// Edit ▸ Show Clipboard (CMD-502): shows the clipboard window with the pasteboard's contents
    /// (like Finder). Default: nothing (``canShowClipboard`` is `false`).
    func showClipboard()
    /// Tools ▸ Automatic Rules (RULE-001): shows the window with the rules. With a folder it
    /// offers a new rule for it (Create Rule for This Folder…, RULE-003). Default: nothing.
    func showAutomaticRules(newRuleFor folder: URL?)

    // Additions of wave 4 round 4 (with defaults, like the round-3 additions).

    /// Opens the Settings window on a tab and scrolls to a section of it (`section` is the
    /// section identifier of Appendix B, e.g. `"tabs"` on General; VIEW-097 deep links).
    /// Default: ``showSettings(tab:)``.
    func showSettings(tab: SettingsTab?, section: String?)

    // Additions of security round 2 (with defaults).

    /// "Password needed" for an encrypted archive entry that is opened or previewed (DEV-085):
    /// the password and "Remember for this session", `nil` = cancelled. Extract and update jobs
    /// ask through ``recover(from:job:anchor:)`` instead. Default: `nil`.
    func askArchivePassword(_ request: ArchivePasswordRequest, anchor: DialogAnchor) async -> ArchivePasswordAnswer?

    /// What copying items of a comparison to the other side changes (CMP-008); `true` = Copy.
    /// Default: `false`, so a presenter without the sheet never copies unseen.
    func confirmComparisonCopy(_ request: ComparisonCopyRequest, anchor: DialogAnchor) async -> Bool

    /// The sheet for a new server or an existing one (SRV-006); `nil` = cancelled. Default: `nil`.
    func editServer(_ request: ServerEditorRequest, anchor: DialogAnchor) async -> ServerEditorResult?
    /// The checklist of the hosts found in the SSH configuration (SRV-009); `nil` = cancelled.
    /// Default: `nil`.
    func chooseSSHHosts(_ request: SSHImportRequest, anchor: DialogAnchor) async -> SSHImportResult?

    /// Every setting Find Command or Folder… can jump to, in the order of the Settings window
    /// (PAL-005). Default: none.
    func settingsDestinations() -> [SettingsDestination]
    /// Opens the Settings window at a setting, scrolled into view and marked, or the page of
    /// System Settings the destination names (PAL-005). Default: ``showSettings(tab:section:)``.
    func showSettings(_ destination: SettingsDestination)
}

/// A setting Find Command or Folder… can jump to (PAL-005).
public nonisolated struct SettingsDestination: Identifiable, Hashable, Sendable {
    /// Where the setting is.
    public enum Target: Hashable, Sendable {
        /// A section of the Settings window, and the row in it when there is one for the setting.
        case settings(SettingsTab, section: String, row: String?)
        /// A page of System Settings, for what macOS decides (light or dark appearance).
        case systemSettings(URL)
    }

    /// The identity ("tabs.newTabPosition"); it stays the same in every language.
    public var id: String
    /// Where the setting is.
    public var target: Target
    /// The name of the setting.
    public var title: String
    /// Where it is, as text ("General ▸ Tabs").
    public var path: String
    /// The symbol of its tab.
    public var symbolName: String
    /// The name in the other languages.
    public var otherTitles: [String]
    /// Further words it is found by (its choices, terms from Windows).
    public var keywords: [String]

    /// A destination.
    public init(id: String, target: Target, title: String, path: String, symbolName: String, otherTitles: [String] = [], keywords: [String] = []) {
        self.id = id
        self.target = target
        self.title = title
        self.path = path
        self.symbolName = symbolName
        self.otherTitles = otherTitles
        self.keywords = keywords
    }
}

/// The preview of a copy between the sides of a comparison (CMP-008).
public nonisolated struct ComparisonCopyRequest: Hashable, Sendable {
    /// What is copied and replaced.
    public var plan: ComparisonCopyPlan
    /// The compared folder (or file) the items come from.
    public var source: URL
    /// The compared folder (or file) they go to.
    public var target: URL

    /// A request.
    public init(plan: ComparisonCopyPlan, source: URL, target: URL) {
        self.plan = plan
        self.source = source
        self.target = target
    }
}

/// The "Password needed" prompt of an encrypted archive (DEV-085).
public nonisolated struct ArchivePasswordRequest: Hashable, Sendable {
    /// The archive file.
    public var archive: URL
    /// The name in "The file “X” is password protected.": the entry's, else the archive's.
    public var fileName: String
    /// Whether the last password was wrong ("The password is incorrect.").
    public var isRetry: Bool

    /// A request.
    public init(archive: URL, fileName: String, isRetry: Bool = false) {
        self.archive = archive
        self.fileName = fileName
        self.isRetry = isRetry
    }
}

/// The answer of the "Password needed" prompt (DEV-085). ``ArchivePassword`` never shows its
/// text in descriptions.
public nonisolated struct ArchivePasswordAnswer: Hashable, Sendable {
    /// The typed password.
    public var password: ArchivePassword
    /// [x] Remember for this session.
    public var remembersForSession: Bool

    /// An answer.
    public init(password: ArchivePassword, remembersForSession: Bool) {
        self.password = password
        self.remembersForSession = remembersForSession
    }
}

public extension DialogPresenting {
    /// Presenters without the wizard create nothing.
    func newAlias(_ request: NewAliasRequest, anchor: DialogAnchor) async -> NewAliasResult? { nil }

    func confirmDelete(_ confirmation: DeleteConfirmation, items: [URL], anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        await confirmDelete(confirmation, anchor: anchor)
    }

    func confirmOpeningMany(count: Int, verb: OpeningVerb, anchor: DialogAnchor) async -> Bool {
        await confirmOpeningMany(count: count, anchor: anchor)
    }

    func showCantFind(_ notFound: AddressResolution.NotFound, anchor: DialogAnchor) async -> Bool {
        await showAlert(DialogFallbacks.cantFind(notFound), anchor: anchor).buttonID == DialogFallbacks.goToButtonID
    }

    var isFileOperationsShown: Bool { false }

    func hideFileOperations() {}

    var canShowClipboard: Bool { false }

    func showClipboard() {}

    func showAutomaticRules(newRuleFor folder: URL?) {}

    func showSettings(tab: SettingsTab?, section: String?) {
        showSettings(tab: tab)
    }

    func askArchivePassword(_ request: ArchivePasswordRequest, anchor: DialogAnchor) async -> ArchivePasswordAnswer? { nil }

    func editServer(_ request: ServerEditorRequest, anchor: DialogAnchor) async -> ServerEditorResult? { nil }

    func chooseSSHHosts(_ request: SSHImportRequest, anchor: DialogAnchor) async -> SSHImportResult? { nil }

    func confirmComparisonCopy(_ request: ComparisonCopyRequest, anchor: DialogAnchor) async -> Bool { false }

    func settingsDestinations() -> [SettingsDestination] { [] }

    func showSettings(_ destination: SettingsDestination) {
        guard case .settings(let tab, let section, _) = destination.target else { return }
        showSettings(tab: tab, section: section)
    }

    func chooseFolders(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> [URL]? {
        var single = request
        single.allowsMultipleSelection = false
        return await chooseFolder(single, anchor: anchor).map { [$0] }
    }

    func chooseNetworkDrivesToDisconnect(_ request: DisconnectNetworkDrivesRequest, anchor: DialogAnchor) async -> [String]? {
        guard !request.drives.isEmpty else { return [] }
        let response = await showAlert(DialogFallbacks.disconnectDrives(request), anchor: anchor)
        return response.buttonID == DialogFallbacks.disconnectButtonID ? request.drives.map(\.id) : nil
    }
}

/// The generic alerts the default implementations of the newer ``DialogPresenting`` methods show
/// (the same texts as the dedicated sheets of ExplorerDialogsUI).
public nonisolated enum DialogFallbacks {
    /// The button identity of [Go to “…”].
    public static let goToButtonID = "goTo"
    /// The button identity of [Disconnect].
    public static let disconnectButtonID = "disconnect"

    /// "MacExplorer can’t find “xyz”." [OK] (↩) and [Go to “…”] when a close match exists (NAV-052).
    public static func cantFind(_ notFound: AddressResolution.NotFound) -> AlertRequest {
        var buttons: [AlertButton] = [.ok]
        if let suggestion = notFound.suggestion {
            buttons.append(AlertButton(id: goToButtonID, title: loc("dialog.cantFind.goTo \(suggestion.displayName)")))
        }
        let informative = [notFound.localizedHint, loc("dialog.cantFind.informative")].compactMap { $0 }.joined(separator: " ")
        return AlertRequest(message: loc("dialog.cantFind.message \(notFound.input)"), informativeText: informative, buttons: buttons,
                            style: .warning, playsAlertSound: true)
    }

    /// "Disconnect 3 network drives?" with the list of drives, [Disconnect] (↩) [Cancel] (DEV-048).
    public static func disconnectDrives(_ request: DisconnectNetworkDrivesRequest) -> AlertRequest {
        AlertRequest(message: request.question, informativeText: request.drives.map { "• " + $0.title }.joined(separator: "\n"),
                     buttons: [AlertButton(id: disconnectButtonID, title: NetworkMounter.disconnectButtonTitle, role: .default), .cancel],
                     style: .warning)
    }
}
