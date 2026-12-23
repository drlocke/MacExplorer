import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

// The sheets of the command handlers that ExplorerDialogsUI draws and the app injects through
// ``CommandPanelPresenting`` (like the New Disk Image and Import sheets). Each request is a plain
// value; without the app's sheet (`unsupported`) the handlers fall back to an alert or to the
// system app that offers the same choice.

// MARK: - One choice (DEV-149)

/// One question with radio choices.
public nonisolated struct OptionChoiceRequest: Hashable, Sendable {
    /// One choice.
    public struct Option: Hashable, Sendable, Identifiable {
        /// The identifier the answer returns.
        public var id: String
        /// The radio button title.
        public var title: String
        /// The line shown while the choice is selected.
        public var detail: String?

        /// A choice.
        public init(id: String, title: String, detail: String? = nil) {
            self.id = id
            self.title = title
            self.detail = detail
        }
    }

    /// The sheet title ("Add to Music Playlist").
    public var title: String
    /// The label of the group ("Playlist:").
    public var label: String
    /// The choices in order.
    public var options: [Option]
    /// The preselected choice.
    public var selectedID: String
    /// The confirming button ("Add").
    public var confirmTitle: String

    /// A request.
    public init(title: String, label: String, options: [Option], selectedID: String, confirmTitle: String) {
        self.title = title
        self.label = label
        self.options = options
        self.selectedID = selectedID
        self.confirmTitle = confirmTitle
    }
}

/// The answer to an ``OptionChoiceRequest``.
public nonisolated enum OptionChoiceAnswer: Hashable, Sendable {
    /// The identifier of the chosen option.
    case chosen(String)
    /// The user cancelled.
    case cancelled
    /// The app shows no such sheet.
    case unsupported
}

// MARK: - Checklist (MAC-G030, MAC-G031)

/// Groups of check boxes with a title, a message and [Confirm] / [Cancel].
public nonisolated struct ChecklistRequest: Hashable, Sendable {
    /// One check box.
    public struct Row: Hashable, Sendable, Identifiable {
        /// The identifier the answer returns when the row is checked.
        public var id: String
        /// The title ("Programme").
        public var title: String
        /// A second line (a path, a URL), also the row's help text.
        public var detail: String?
        /// The SF Symbol of the row.
        public var symbolName: String?
        /// Whether the row starts checked.
        public var isChecked: Bool

        /// A row.
        public init(id: String, title: String, detail: String? = nil, symbolName: String? = nil, isChecked: Bool = true) {
            self.id = id
            self.title = title
            self.detail = detail
            self.symbolName = symbolName
            self.isChecked = isChecked
        }
    }

    /// A titled group of rows ("Favorites", "Locations", "Server favorites (2)").
    public struct Group: Hashable, Sendable, Identifiable {
        /// The identifier.
        public var id: String
        /// The heading.
        public var title: String
        /// The rows in order.
        public var rows: [Row]

        /// A group.
        public init(id: String, title: String, rows: [Row]) {
            self.id = id
            self.title = title
            self.rows = rows
        }
    }

    /// The bold first line ("Bring your Finder favorites?").
    public var title: String
    /// The text below it.
    public var message: String?
    /// The groups in order; empty groups are left out by the requester.
    public var groups: [Group]
    /// The confirming button ("Import").
    public var confirmTitle: String
    /// The cancelling button ("Skip" in onboarding, "Cancel" otherwise).
    public var cancelTitle: String

    /// A request.
    public init(title: String, message: String?, groups: [Group], confirmTitle: String, cancelTitle: String) {
        self.title = title
        self.message = message
        self.groups = groups
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
    }

    /// Every row.
    public var rows: [Row] { groups.flatMap(\.rows) }
}

/// The answer to a ``ChecklistRequest``.
public nonisolated enum ChecklistAnswer: Hashable, Sendable {
    /// The identifiers of the checked rows (possibly none).
    case chosen(Set<String>)
    /// The user cancelled (or skipped).
    case cancelled
    /// The app shows no such sheet.
    case unsupported
}

// MARK: - Volume passwords (DEV-024)

/// The password sheet of a volume encryption command.
public nonisolated struct VolumePasswordRequest: Hashable, Sendable {
    /// What the password is for.
    public enum Purpose: String, Hashable, Sendable {
        /// A new password with verification and an optional hint (Encrypt “NAME”…).
        case encrypt
        /// The current password (Decrypt “NAME”…).
        case decrypt
        /// The current password with "Remember this password in my keychain" (Unlock).
        case unlock
        /// The current password, a new password with verification and an optional hint.
        case changePassword
    }

    /// What the password is for.
    public var purpose: Purpose
    /// The volume's display name.
    public var volumeName: String
    /// The sheet title ("Encrypt “KINGSTON”…" without the ellipsis).
    public var title: String
    /// The prompt ("Enter the password to unlock “KINGSTON”.").
    public var message: String
    /// The confirming button ("Encrypt", "Decrypt", "Unlock", "Change Password").
    public var confirmTitle: String
    /// Why the previous attempt failed ("The password is incorrect."), shown in the sheet and
    /// announced; `nil` on the first attempt.
    public var problem: String?

    /// A request.
    public init(purpose: Purpose, volumeName: String, title: String, message: String, confirmTitle: String, problem: String? = nil) {
        self.purpose = purpose
        self.volumeName = volumeName
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.problem = problem
    }

    /// Whether the sheet asks for a new password with verification.
    public var asksForNewPassword: Bool { purpose == .encrypt || purpose == .changePassword }
    /// Whether the sheet asks for the current password.
    public var asksForCurrentPassword: Bool { purpose != .encrypt }
    /// Whether the sheet offers "Remember this password in my keychain".
    public var offersKeychain: Bool { purpose == .unlock }
}

/// What the password sheet returns; the sheet checks that the new password and its verification
/// match before it closes. Passwords never appear in descriptions (``DiskPassword``).
public nonisolated struct VolumePasswordAnswer: Hashable, Sendable {
    /// The current password (Decrypt, Unlock, Change Password).
    public var currentPassword: DiskPassword?
    /// The new password (Encrypt, Change Password).
    public var newPassword: DiskPassword?
    /// The password hint (Encrypt, Change Password).
    public var hint: String?
    /// "Remember this password in my keychain" (Unlock).
    public var remembersInKeychain: Bool

    /// An answer.
    public init(currentPassword: DiskPassword? = nil, newPassword: DiskPassword? = nil, hint: String? = nil, remembersInKeychain: Bool = false) {
        self.currentPassword = currentPassword
        self.newPassword = newPassword
        self.hint = hint
        self.remembersInKeychain = remembersInKeychain
    }
}

/// The answer to a ``VolumePasswordRequest``.
public nonisolated enum VolumePasswordChoice: Hashable, Sendable {
    /// The entered passwords.
    case entered(VolumePasswordAnswer)
    /// The user cancelled.
    case cancelled
    /// The app shows no such sheet (the command continues in Disk Utility).
    case unsupported
}

// MARK: - Progress (NAV-049, DEV-044)

/// The progress sheet of work the user waits for ("Connecting to “nas”…").
public nonisolated struct ProgressSheetRequest: Hashable, Sendable {
    /// The line above the indeterminate bar.
    public var message: String

    /// A request.
    public init(message: String) {
        self.message = message
    }
}

/// A shown progress sheet.
@MainActor
public protocol CommandProgressSheet: AnyObject {
    /// Removes the sheet (the work ended).
    func close()
}

// MARK: - Sheets and panels that do their own work (DEV-021, DEV-068, DEV-132, DEV-135)

/// How a sheet or panel that carries out its own work ended (Clean Up…, Resolve Conflicts…,
/// Blur Background, Summarize).
public nonisolated enum CommandSheetOutcome: Hashable, Sendable {
    /// The sheet did its work, or the panel is showing.
    case completed
    /// The user cancelled.
    case cancelled
    /// The app shows no such sheet: the command falls back to an alert or to System Settings.
    case unsupported
}

// MARK: - Format (DEV-017)

/// The answer of the Format sheet. The sheet asks the destructive confirmation and formats the
/// drive itself; the command only learns how it ended.
public nonisolated enum FormatDriveChoice: Hashable, Sendable {
    /// The drive was formatted with this request.
    case formatted(FormatRequest)
    /// The user cancelled (or the target is the startup disk, which the sheet refuses).
    case cancelled
    /// The app shows no such sheet (the drive is formatted in Disk Utility).
    case unsupported
}

// MARK: - Disk image passwords (DEV-035)

/// The answer of the password sheet of an encrypted disk image ("Enter a password to access
/// “NAME”.", [ ] Remember password in my keychain). The password reaches `hdiutil` on standard
/// input only and never appears in descriptions (``DiskPassword``).
public nonisolated enum DiskImagePasswordChoice: Hashable, Sendable {
    /// The typed password and whether it is saved in the keychain after a successful mount.
    case entered(DiskPassword, remembersPassword: Bool)
    /// The user cancelled.
    case cancelled
    /// The app shows no such sheet.
    case unsupported
}

// MARK: - Burn Disc Image (DEV-037)

/// The answer of the Burn Disc Image sheet (burner pop-up, [x] Verify disc after burning,
/// [x] Eject when done).
public nonisolated enum BurnOptionsChoice: Hashable, Sendable {
    /// Burn on this drive with these options.
    case burn(OpticalDrive, BurnOptions)
    /// The user cancelled.
    case cancelled
    /// The app shows no such sheet (a confirmation with the default options instead).
    case unsupported
}

// MARK: - New Alias wizard (OPS-102)

/// What the New Alias wizard creates (OPS-102, File ▸ New ▸ Alias…), the command panels' copy
/// of the Model's `NewAliasResult.Target`.
public nonisolated enum NewAliasTarget: Hashable, Sendable {
    /// A file, folder, app or volume: an alias (OPS-101; a symbolic link with
    /// `files.aliasKind = symbolicLink`).
    case item(URL)
    /// An `http`, `https` or `mailto` address: an internet shortcut (OPS-103, `.webloc` or `.url`
    /// per `files.internetShortcutFormat`).
    case internetShortcut(URL)
    /// A server address (`smb`, `afp`, `ftp`, `vnc` …): a location file (`.inetloc`, `.afploc` …).
    case locationFile(URL)

    /// The same target as the Model's wizard answer.
    var wizardTarget: NewAliasResult.Target {
        switch self {
        case .item(let url): .item(url)
        case .internetShortcut(let url): .internetShortcut(url)
        case .locationFile(let url): .locationFile(url)
        }
    }
}

/// The answer of a host's own New Alias wizard: step 1 chose the target, step 2 the name.
public nonisolated enum NewAliasWizardChoice: Hashable, Sendable {
    /// Create this target with the typed name.
    case create(NewAliasTarget, name: String)
    /// The user cancelled at either step.
    case cancelled
    /// The host has no wizard of its own: the dialog presenter's `DialogPresenting.newAlias`
    /// runs it.
    case unsupported
}

public extension CommandPanelPresenting {
    func chooseOption(_ request: OptionChoiceRequest, anchor: DialogAnchor) async -> OptionChoiceAnswer { .unsupported }
    func chooseChecklist(_ request: ChecklistRequest, anchor: DialogAnchor) async -> ChecklistAnswer { .unsupported }
    func askVolumePassword(_ request: VolumePasswordRequest, anchor: DialogAnchor) async -> VolumePasswordChoice { .unsupported }
    func showProgress(_ request: ProgressSheetRequest, anchor: DialogAnchor, onCancel: @escaping @MainActor () -> Void) -> (any CommandProgressSheet)? {
        nil
    }
    func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async -> CommandSheetOutcome { .unsupported }
    func formatDrive(_ target: FormatTarget, anchor: DialogAnchor) async -> FormatDriveChoice { .unsupported }
    func askDiskImagePassword(imageName: String, isRetry: Bool, anchor: DialogAnchor) async -> DiskImagePasswordChoice { .unsupported }
    func chooseBurnOptions(imageName: String, burners: [OpticalDrive], anchor: DialogAnchor) async -> BurnOptionsChoice { .unsupported }
    func resolveCloudConflicts(of item: URL, anchor: DialogAnchor) async -> CommandSheetOutcome { .unsupported }
    func freeUpSpace(in cloud: CloudProvider, anchor: DialogAnchor) async -> CommandSheetOutcome { .unsupported }
    func blurBackground(_ image: URL, anchor: DialogAnchor) async -> CommandSheetOutcome { .unsupported }
    func summarize(_ document: URL, anchor: DialogAnchor) async -> CommandSheetOutcome { .unsupported }
    func newAliasWizard(in folder: URL, anchor: DialogAnchor) async -> NewAliasWizardChoice { .unsupported }
}
