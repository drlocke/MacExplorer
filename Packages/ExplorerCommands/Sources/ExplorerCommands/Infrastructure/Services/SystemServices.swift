import AppKit
import CoreText
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// The system integrations of the `tools.*`, `help.*` and related commands: System Settings
// panes and system apps, the Dock, Check Security…, Rosetta, fonts, Folder Actions, the Finder
// sidebar import, Quick Actions and custom actions, the AI actions and the uninstall flow.

// MARK: - System Settings and system apps (DEV-008, CMD-155, PANE-163)

/// Opens System Settings panes and system apps (ExplorerSystem's `SystemLinks`).
public nonisolated protocol SystemLinking: Sendable {
    /// Opens a pane; `false` when System Settings did not accept the link.
    @discardableResult
    func open(_ pane: SystemSettingsPane) async -> Bool
    /// Launches or activates a system app.
    func open(_ app: SystemApp) async throws(ExplorerError)
    /// Opens documents or folders with a system app (Time Machine at a folder, Photos import).
    func open(_ urls: [URL], with app: SystemApp) async throws(ExplorerError)
}

nonisolated extension SystemLinks: SystemLinking {}

// MARK: - Tools (DEV-151, DEV-170, CMD-253, CMD-278, MAC-G030, MAC-G076, MAC-G090)

/// The tool integrations of the Tools menu.
public nonisolated protocol ToolServicing: Sendable {
    /// Adds an app, file or folder to the Dock (D-54; the Dock restarts).
    func addToDock(_ url: URL) async throws(ExplorerError) -> DockIntegration.Outcome
    /// Signature, notarization, Gatekeeper and download origin (Check Security…, DEV-170).
    func assessSecurity(of url: URL) async -> SecurityReport
    /// Launches a universal app under Rosetta (CMD-278).
    func openUsingRosetta(_ application: URL) async throws(ExplorerError)
    /// Whether a file is a font file macOS can install (CMD-253).
    func isValidFont(_ url: URL) async -> Bool
    /// The Folder Actions Setup app (MAC-G090), `nil` when it is not installed.
    var folderActionsSetupURL: URL? { get }
    /// Opens Folder Actions Setup for a folder.
    func openFolderActionsSetup(for folder: URL) async throws(ExplorerError)
    /// The favorites of Finder's sidebar (MAC-G030), `nil` when they cannot be read.
    func finderSidebarFavorites() async -> [FinderFavorite]?
    /// Everything Finder's sidebar import offers (Favorites, Locations, Connect to Server
    /// favourites and recents; MAC-G030, MAC-G031), `nil` when it cannot be read.
    func finderSidebarImport() async -> FinderSidebarImport?
    /// Runs the uninstall steps (MAC-G076, D-70).
    func uninstall(_ options: IntegrationResetOptions) async -> IntegrationResetReport
}

public extension ToolServicing {
    func finderSidebarImport() async -> FinderSidebarImport? {
        await finderSidebarFavorites().map { FinderSidebarImport(favorites: $0) }
    }
}

/// The Spotlight state of volumes (`mdutil -s`, SRCH-100, SRCH-102).
public nonisolated protocol VolumeIndexStatusReading: Sendable {
    /// Whether Spotlight indexes the volume at `mountPoint` (cached per volume).
    func status(ofVolumeAt mountPoint: URL) async -> IndexStatus
    /// Forgets the cached state after a change.
    func invalidate(volumeAt mountPoint: URL) async
}

/// The production ``VolumeIndexStatusReading`` over ExplorerSearch's `IndexStatusService`.
public nonisolated final class LiveVolumeIndexStatus: VolumeIndexStatusReading {
    private let service: IndexStatusService

    /// An adapter over a service (`mdutil -s`, cached, invalidated on mount changes).
    public init(service: IndexStatusService = IndexStatusService()) {
        self.service = service
    }

    public func status(ofVolumeAt mountPoint: URL) async -> IndexStatus { await service.status(ofVolumeAt: mountPoint) }
    public func invalidate(volumeAt mountPoint: URL) async { await service.invalidate(volumeAt: mountPoint) }
}

/// The experimental mirroring of new Quick access pins into Finder's sidebar Favorites
/// (MAC-G032, `integrations.finder.addPinsToFinderSidebar`).
public nonisolated protocol FinderSidebarPinning: Sendable {
    /// Inserts and removes a temporary item; `false` when Finder's sidebar cannot be changed.
    func selfTest() async -> Bool
    /// Adds a pinned folder to Finder's Favorites (an existing entry is kept).
    func addPin(_ folder: URL) async throws(ExplorerError)
}

/// The production ``FinderSidebarPinning`` over ExplorerSystem's `FinderSidebarWriter`.
public nonisolated final class LiveFinderSidebarPinning: FinderSidebarPinning {
    private let writer: FinderSidebarWriter

    /// An adapter over a writer (the deprecated shared-file-list API resolved at run time).
    public init(writer: FinderSidebarWriter = FinderSidebarWriter()) {
        self.writer = writer
    }

    public func selfTest() async -> Bool { await writer.selfTest() }
    public func addPin(_ folder: URL) async throws(ExplorerError) { try await writer.addPin(folder) }
}

/// The production ``ToolServicing`` over ExplorerSystem.
public nonisolated final class LiveToolServices: ToolServicing {
    /// Where Folder Actions Setup lives on macOS 26.
    public static let folderActionsSetupPath = "/System/Library/CoreServices/Applications/Folder Actions Setup.app"

    private let dock = DockIntegration()
    private let security = SecurityAssessment()
    private let sidebar: FinderSidebarReader
    private let reset: IntegrationReset
    private let queue = DispatchQueue(label: "de.macexplorer.commands.tools")
    public let folderActionsSetupURL: URL?

    /// The services for the user's home folder. Uninstall's "Also remove my data" removes the
    /// passwords MacExplorer saved in `keychain` itself (D-70: disk image and volume passwords,
    /// never the network passwords shared with Finder).
    public convenience init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
                            folderActionsSetupPath: String = LiveToolServices.folderActionsSetupPath,
                            keychain: MacExplorerKeychain = MacExplorerKeychain()) {
        self.init(homeDirectory: homeDirectory, folderActionsSetupPath: folderActionsSetupPath,
                  reset: IntegrationReset(homeDirectory: homeDirectory, keychainCleaner: keychain.cleaner))
    }

    /// The services with an uninstall reset of their own (tests inject one over fakes).
    init(homeDirectory: URL, folderActionsSetupPath: String, reset: IntegrationReset) {
        sidebar = FinderSidebarReader(homeDirectory: homeDirectory)
        self.reset = reset
        folderActionsSetupURL = FileManager.default.fileExists(atPath: folderActionsSetupPath)
            ? URL(filePath: folderActionsSetupPath, directoryHint: .isDirectory) : nil
    }

    public func addToDock(_ url: URL) async throws(ExplorerError) -> DockIntegration.Outcome {
        try await dock.add(url)
    }

    public func assessSecurity(of url: URL) async -> SecurityReport {
        await security.assess(url)
    }

    public func openUsingRosetta(_ application: URL) async throws(ExplorerError) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.architecture = CPU_TYPE_X86_64
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: application, configuration: configuration)
        } catch {
            throw ExplorerError(error, url: application)
        }
    }

    public func isValidFont(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
                continuation.resume(returning: !(descriptors ?? []).isEmpty)
            }
        }
    }

    public func openFolderActionsSetup(for folder: URL) async throws(ExplorerError) {
        guard let application = folderActionsSetupURL else { throw ExplorerError(.notFound, itemName: "Folder Actions Setup") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open([folder], withApplicationAt: application, configuration: configuration)
        } catch {
            throw ExplorerError(error, url: folder)
        }
    }

    public func finderSidebarFavorites() async -> [FinderFavorite]? {
        await sidebar.read()?.favorites
    }

    public func finderSidebarImport() async -> FinderSidebarImport? {
        await sidebar.read()
    }

    public func uninstall(_ options: IntegrationResetOptions) async -> IntegrationResetReport {
        await reset.run(options)
    }
}

// MARK: - Quick Actions and custom actions (CMD-195, MAC-G009)

/// Shortcuts, Automator workflows and shell custom actions (ExplorerSystem's `QuickActionService`).
public nonisolated protocol QuickActionServicing: Sendable {
    /// The Quick Actions ▸ items for the selection.
    func menu(for items: [URL], enabledShortcuts: [String]) async -> QuickActionMenu
    /// Runs a Shortcut with the items.
    func runShortcut(named name: String, with items: [URL]) async throws(ExplorerError)
    /// Runs an Automator workflow with the items.
    func runWorkflow(_ workflow: AutomatorWorkflow, with items: [URL]) async throws(ExplorerError)
    /// Runs a shell custom action (`/bin/zsh -lc`, argument array).
    func runCustomCommand(named name: String, executable: URL, arguments: [String], workingDirectory: URL) async throws(ExplorerError)
}

nonisolated extension QuickActionService: QuickActionServicing {}

// MARK: - AI actions (DEV-130 … DEV-137)

/// The on-device AI actions (ExplorerSystem's `AIActions`).
public nonisolated protocol AIServicing: Sendable {
    /// Whether Apple Intelligence is available.
    var availability: AIModelAvailability { get }
    /// Summarize (DEV-135): the events of the summary.
    func summarize(_ url: URL, languageCode: String) -> AsyncThrowingStream<SummaryEvent, any Error>
    /// Answers a question about a document (Create FAQ; the answer streams as cumulative text).
    func answer(_ question: String, about url: URL, languageCode: String) async throws(ExplorerError) -> AsyncThrowingStream<String, any Error>
}

nonisolated extension AIActions: AIServicing {
    public func answer(_ question: String, about url: URL, languageCode: String) async throws(ExplorerError) -> AsyncThrowingStream<String, any Error> {
        let session = try await askSession(for: url, languageCode: languageCode)
        return await session.ask(question)
    }
}

// MARK: - Music (DEV-149)

/// Adds media files to the Music library through Music's `add` Apple Event (the Automation
/// permission is asked by the system on first use).
public nonisolated protocol MusicLibraryAdding: Sendable {
    /// Adds the files; throws `privacyDenied` when Automation for Music is not allowed.
    func addToMusic(_ urls: [URL]) async throws(ExplorerError)
    /// The names of the playlists that take songs (user playlists that are neither smart nor
    /// folders), in Music's order; throws `privacyDenied` without Automation. Default: none.
    func playlists() async throws(ExplorerError) -> [String]
    /// Imports the files into Music and adds them to the playlist `name` (DEV-149).
    func add(_ urls: [URL], toPlaylist name: String) async throws(ExplorerError)
}

public extension MusicLibraryAdding {
    func playlists() async throws(ExplorerError) -> [String] { [] }

    func add(_ urls: [URL], toPlaylist name: String) async throws(ExplorerError) {
        try await addToMusic(urls)
    }
}

/// The production ``MusicLibraryAdding`` over ExplorerSystem's `AppleEventsClient`.
public nonisolated final class LiveMusicLibrary: MusicLibraryAdding {
    /// Music's bundle identifier.
    public static let musicBundleIdentifier = "com.apple.Music"
    private let client: AppleEventsClient

    /// A library adder over an Apple Events client.
    public init(client: AppleEventsClient = AppleEventsClient()) {
        self.client = client
    }

    /// `add <files>` (`hookAdd `).
    public static func request(for urls: [URL]) -> AppleEventRequest {
        AppleEventRequest(targetBundleIdentifier: musicBundleIdentifier, eventClass: "hook", eventID: "Add ", directObject: .files(urls),
                          launchesTarget: true, timeout: .seconds(60))
    }

    public func addToMusic(_ urls: [URL]) async throws(ExplorerError) {
        try await client.send(Self.request(for: urls))
    }

    // MARK: Playlists (DEV-149)

    /// The one queue on which this process runs Music's scripts (`NSAppleScript` is not safe for
    /// concurrent use).
    private static let scriptQueue = DispatchQueue(label: "de.macexplorer.commands.music")

    /// `name of every user playlist whose smart is false and special kind is none`.
    public static var playlistsScript: String {
        "tell application id \(quoted(musicBundleIdentifier)) to get name of every user playlist whose smart is false and special kind is none"
    }

    /// `add {POSIX file "…", …} to user playlist "<name>"`.
    public static func addScript(for urls: [URL], playlist name: String) -> String {
        let files = urls.map { "POSIX file " + quoted($0.path(percentEncoded: false)) }.joined(separator: ", ")
        return "tell application id \(quoted(musicBundleIdentifier)) to add {\(files)} to user playlist \(quoted(name))"
    }

    /// An AppleScript string literal: backslashes and quotes escaped, so no name can change the
    /// script.
    public static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    public func playlists() async throws(ExplorerError) -> [String] {
        let result = await Self.run(Self.playlistsScript)
        switch result {
        case .success(let names): return names
        case .failure(let error): throw error
        }
    }

    public func add(_ urls: [URL], toPlaylist name: String) async throws(ExplorerError) {
        guard !urls.isEmpty else { return }
        if case .failure(let error) = await Self.run(Self.addScript(for: urls, playlist: name)) { throw error }
    }

    /// Runs a script on ``scriptQueue``; returns the strings of its result list. Error −1743
    /// (Automation not allowed) becomes `privacyDenied`.
    private static func run(_ source: String) async -> Result<[String], ExplorerError> {
        await withCheckedContinuation { continuation in
            scriptQueue.async {
                guard let script = NSAppleScript(source: source) else {
                    continuation.resume(returning: .failure(ExplorerError(.underlying, domain: "NSAppleScript", underlyingDescription: "script not created")))
                    return
                }
                var errorInfo: NSDictionary?
                let descriptor = script.executeAndReturnError(&errorInfo)
                if let errorInfo {
                    let number = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
                    let message = errorInfo[NSAppleScript.errorMessage] as? String
                    let kind: ExplorerError.Kind = number == -1743 || number == -1744 ? .privacyDenied : .underlying
                    continuation.resume(returning: .failure(ExplorerError(kind, itemName: "Music", domain: NSOSStatusErrorDomain, code: number,
                                                                          underlyingDescription: message)))
                    return
                }
                var names: [String] = []
                if descriptor.numberOfItems > 0 {
                    for index in 1...descriptor.numberOfItems {
                        if let name = descriptor.atIndex(index)?.stringValue { names.append(name) }
                    }
                } else if let single = descriptor.stringValue {
                    names.append(single)
                }
                continuation.resume(returning: .success(names))
            }
        }
    }
}

// MARK: - Slide Show (DEV-146, MAC-G006)

/// Shows images full screen (ExplorerPreview's `SlideShowWindowController`).
public protocol SlideShowPresenting: AnyObject {
    /// Starts a slide show of `items` at `startIndex`.
    func startSlideShow(of items: [URL], startIndex: Int)
}

/// The production ``SlideShowPresenting``: one slide show at a time on the main screen.
public final class LiveSlideShow: SlideShowPresenting {
    private var controller: SlideShowWindowController?

    /// A presenter.
    public init() {}

    public func startSlideShow(of items: [URL], startIndex: Int) {
        controller?.exit()
        let controller = SlideShowWindowController(model: SlideShowModel(items: items, startIndex: startIndex))
        controller.onClose = { [weak self] in self?.controller = nil }
        self.controller = controller
        controller.start()
    }
}

// MARK: - Panels without a DialogPresenting method yet

/// Windows and panels the command handlers open that the Model's ``DialogPresenting``
/// contract has no method for yet (the app implements them, forwarding to DialogsUI and its
/// own windows). A missing presenter disables the commands that need it.
public protocol CommandPanelPresenting: AnyObject {
    /// MacExplorer Help, optionally at an anchor (MAC-G084).
    func showHelp(anchor: String?)
    /// The Keyboard Shortcuts window (MENUS-G2, MENUS-G12).
    func showKeyboardShortcuts()
    /// Coming from Windows (MENUS-G5, MENUS-G21).
    func showComingFromWindows()
    /// What's New in MacExplorer.
    func showWhatsNew()
    /// Collect Diagnostics… (MAC-G072).
    func showCollectDiagnostics()
    /// The tag editor of Tags… for items (MAC-G023, MAC-G026).
    func editTags(of items: [URL], anchor: DialogAnchor)
    /// Ask About This File… (DEV-136).
    func askAboutFile(_ url: URL, anchor: DialogAnchor)
    /// Visual Look Up in the image viewer (DEV-131).
    func showVisualLookUp(for image: URL)
    /// Customize Home… (PANE-040).
    func customizeHome(anchor: DialogAnchor)
    /// Manage Collection… of the Gallery (PANE-058, PANE-059).
    func manageGalleryCollection(anchor: DialogAnchor)
    /// Add Phone Photos… of the Gallery (PANE-064).
    func addPhonePhotos(anchor: DialogAnchor)
    /// Default Apps… (DEV-188).
    func showDefaultApps()
    /// The Attach Files sheet of Mail Recipient (DEV-141): the chosen picture size, `nil` when
    /// cancelled.
    func chooseMailPictureSize(_ request: AttachFilesRequest, anchor: DialogAnchor) async -> MailPictureSize?
    /// Whether the performance HUD is shown (VIEWS-G285).
    var isPerformanceHUDVisible: Bool { get }
    /// Shows or hides the performance HUD.
    func setPerformanceHUDVisible(_ visible: Bool)
    /// The New Disk Image sheet of New Disk Image from “Folder”… (DEV-039): name, format,
    /// encryption with the password fields and destination, preset from the request.
    func chooseDiskImageOptions(_ request: NewDiskImageRequest, anchor: DialogAnchor) async -> NewDiskImageChoice
    /// The Import Pictures and Videos sheet (DEV-031): destination, subfolder naming and
    /// "Delete from device after importing", preset from the request.
    func chooseImportOptions(_ request: ImportPicturesRequest, anchor: DialogAnchor) async -> ImportPicturesChoice
    /// A sheet with one question and radio choices (ExplorerDialogsUI's `ChoiceSheet`): the
    /// playlist of Add to Music Playlist… (DEV-149).
    func chooseOption(_ request: OptionChoiceRequest, anchor: DialogAnchor) async -> OptionChoiceAnswer
    /// A sheet with groups of check boxes (Import Finder Sidebar Favorites…, MAC-G030,
    /// MAC-G031): the identifiers of the checked rows.
    func chooseChecklist(_ request: ChecklistRequest, anchor: DialogAnchor) async -> ChecklistAnswer
    /// The password sheet of the volume encryption commands (DEV-024): Encrypt (password,
    /// verification, hint), Decrypt, Unlock (with "Remember this password in my keychain") and
    /// Change Password (old and new password with verification).
    func askVolumePassword(_ request: VolumePasswordRequest, anchor: DialogAnchor) async -> VolumePasswordChoice
    /// The progress sheet "Connecting to “server”…" with an indeterminate bar and [Cancel]
    /// (NAV-049, DEV-044); `onCancel` runs once when the user cancels (⎋ and ⌘. too). The
    /// returned sheet is closed with ``CommandProgressSheet/close()`` when the work ends; `nil`
    /// when the app shows no such sheet.
    func showProgress(_ request: ProgressSheetRequest, anchor: DialogAnchor, onCancel: @escaping @MainActor () -> Void) -> (any CommandProgressSheet)?
    /// Clean Up… of a local volume (DEV-021, PANE-145): the checklist sheet with the sizes of
    /// the Trash, large files, old Downloads and MacExplorer's caches; the checked categories
    /// run as ordinary file operations. Without it System Settings ▸ Storage opens.
    func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async -> CommandSheetOutcome
    /// The Format sheet of Format… (DEV-017): capacity, file system, allocation unit size,
    /// [Restore Device Defaults], volume label, scheme, Quick Format and the APFS (Encrypted)
    /// password; [Start] asks the destructive confirmation and formats. Without it the drive is
    /// formatted in Disk Utility.
    func formatDrive(_ target: FormatTarget, anchor: DialogAnchor) async -> FormatDriveChoice
    /// The password sheet of an encrypted disk image (DEV-035); `isRetry` after a wrong password
    /// ("The password is incorrect.").
    func askDiskImagePassword(imageName: String, isRetry: Bool, anchor: DialogAnchor) async -> DiskImagePasswordChoice
    /// The Burn Disc Image sheet (DEV-037): the burner pop-up with `burners`, Verify disc after
    /// burning and Eject when done (both checked).
    func chooseBurnOptions(imageName: String, burners: [OpticalDrive], anchor: DialogAnchor) async -> BurnOptionsChoice
    /// Resolve Conflicts… (DEV-068): the sheet that lists the current and the conflicting
    /// versions of a cloud item with Keep This Version, Keep Both and Keep All; it resolves the
    /// conflict itself.
    func resolveCloudConflicts(of item: URL, anchor: DialogAnchor) async -> CommandSheetOutcome
    /// Free Up Space in a cloud (DEV-212): the sheet that says how much of the cloud is on this Mac
    /// and what can be freed, frees it and sums up. `completed` when files were freed.
    func freeUpSpace(in cloud: CloudProvider, anchor: DialogAnchor) async -> CommandSheetOutcome
    /// Blur Background (DEV-132): the sheet with the preview and the intensity; it saves the
    /// copy, or replaces the original after a confirmation and registers Edit ▸ Undo.
    func blurBackground(_ image: URL, anchor: DialogAnchor) async -> CommandSheetOutcome
    /// Summarize (DEV-135): the panel that offers the download of a cloud-only document first,
    /// then streams the summary, with [Copy] and [Save as Text…]. `completed` while the panel is
    /// shown, `cancelled` when the download was declined.
    func summarize(_ document: URL, anchor: DialogAnchor) async -> CommandSheetOutcome
    /// A host's own New Alias wizard for File ▸ New ▸ Alias… (OPS-102): step 1 "What item would
    /// you like to create an alias for?" with the location field and [Browse…], step 2 the name
    /// prefilled with the target's display name (the host for addresses). Relative locations
    /// resolve against `folder`. The default `.unsupported` runs the dialog presenter's wizard
    /// (`DialogPresenting.newAlias`), which is all a host needs to provide.
    func newAliasWizard(in folder: URL, anchor: DialogAnchor) async -> NewAliasWizardChoice
}

public extension CommandPanelPresenting {
    /// Without the sheet the image is created with the request's defaults; an encrypted image
    /// needs the sheet's password (``NewDiskImageChoice/unsupported``).
    func chooseDiskImageOptions(_ request: NewDiskImageRequest, anchor: DialogAnchor) async -> NewDiskImageChoice {
        .unsupported
    }

    /// Without the sheet the import runs with the request's defaults.
    func chooseImportOptions(_ request: ImportPicturesRequest, anchor: DialogAnchor) async -> ImportPicturesChoice {
        .unsupported
    }
}

// MARK: - Import Pictures and Videos (DEV-031)

/// The choices of an import (DEV-031).
public nonisolated struct ImportPicturesOptions: Hashable, Sendable {
    /// The folder the pictures and videos go into (default `~/Pictures`).
    public var destination: URL
    /// The subfolder naming (default "Year-Month").
    public var subfolders: ImportJob.Subfolders
    /// Delete from device after importing (moves the files of a card).
    public var deletesAfterImport: Bool

    /// Options.
    public init(destination: URL, subfolders: ImportJob.Subfolders = .yearMonth, deletesAfterImport: Bool = false) {
        self.destination = destination
        self.subfolders = subfolders
        self.deletesAfterImport = deletesAfterImport
    }
}

/// What the Import sheet starts with (DEV-031).
public nonisolated struct ImportPicturesRequest: Hashable, Sendable {
    /// The camera, phone or card the items come from ("Alex’s iPhone", "NO NAME").
    public var sourceName: String
    /// The preset options.
    public var options: ImportPicturesOptions

    /// A request.
    public init(sourceName: String, options: ImportPicturesOptions) {
        self.sourceName = sourceName
        self.options = options
    }
}

/// The answer of the Import sheet.
public nonisolated enum ImportPicturesChoice: Hashable, Sendable {
    /// Import with these options.
    case importItems(ImportPicturesOptions)
    /// The user cancelled.
    case cancelled
    /// The presenter has no sheet (the defaults apply).
    case unsupported
}

// MARK: - New Disk Image (DEV-039, PANE-117)

/// What the New Disk Image sheet starts with (DEV-039).
public nonisolated struct NewDiskImageRequest: Hashable, Sendable {
    /// The folder the image is made from.
    public var folder: URL
    /// The preset options: name = the folder name, compressed format, the encryption (AES-256
    /// for Properties ▸ Advanced ▸ Create Encrypted Disk Image…, PANE-117), no password, the
    /// folder's parent as destination.
    public var options: DiskImageCreationOptions
    /// The formats offered, the default first.
    public var formats: [DiskImageCreationFormat]
    /// The encryptions offered.
    public var encryptions: [DiskImageEncryption]

    /// A request with the standard choices.
    public init(folder: URL, options: DiskImageCreationOptions, formats: [DiskImageCreationFormat] = DiskImageCreationFormat.allCases,
                encryptions: [DiskImageEncryption] = DiskImageEncryption.allCases) {
        self.folder = folder
        self.options = options
        self.formats = formats
        self.encryptions = encryptions
    }
}

/// The answer of the New Disk Image sheet.
public nonisolated enum NewDiskImageChoice: Hashable, Sendable {
    /// Create the image with these options (an encrypted image carries its password).
    case create(DiskImageCreationOptions)
    /// The user cancelled.
    case cancelled
    /// The presenter has no sheet.
    case unsupported
}

// MARK: - Previous versions (PANE-131)

/// Whether an item has previous versions: the probe behind the enabled state of Restore
/// Previous Versions….
public nonisolated protocol PreviousVersionProbing: Sendable {
    /// Whether versions exist (or may exist, when the backups cannot be read).
    func hasPreviousVersions(_ url: URL) async -> Bool
}

/// The production ``PreviousVersionProbing`` over ExplorerSystem's `FileVersionService`:
/// document versions, Time Machine backups and local snapshots; a list with notes (Full Disk
/// Access or the helper missing) counts as "may have versions".
public nonisolated final class LivePreviousVersionProbe: PreviousVersionProbing {
    private let service: FileVersionService

    /// A probe over a version service.
    public init(service: FileVersionService = FileVersionService()) {
        self.service = service
    }

    public func hasPreviousVersions(_ url: URL) async -> Bool {
        let list = await service.versions(of: url)
        return !list.versions.isEmpty || !list.notes.isEmpty
    }
}

// MARK: - Editors (DEV-150)

/// Finds the editor of a file type: `integrations.editors` (the most specific configured type),
/// else the type's default app; `nil` when the configured app is not installed.
public nonisolated protocol EditorResolving: Sendable {
    /// The editor's app and its display name.
    func editor(for type: UTType, settings: AppSettings) async -> (url: URL, name: String)?
}

/// The production ``EditorResolving`` over ExplorerStores' `PreferredApplications` and Launch
/// Services (on a private queue).
public nonisolated final class LiveEditorResolver: EditorResolving {
    private let preferred = PreferredApplications()
    private let queue = DispatchQueue(label: "de.macexplorer.commands.editors")

    /// A resolver.
    public init() {}

    public func editor(for type: UTType, settings: AppSettings) async -> (url: URL, name: String)? {
        let preferred = preferred
        return await withCheckedContinuation { continuation in
            queue.async {
                let choice = preferred.editor(for: type, settings: settings)
                if choice.configuredBundleIdentifier != nil, choice.applicationURL == nil {
                    continuation.resume(returning: nil)
                    return
                }
                guard let url = choice.applicationURL ?? NSWorkspace.shared.urlForApplication(toOpen: type) else {
                    continuation.resume(returning: nil)
                    return
                }
                let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                continuation.resume(returning: (url, name))
            }
        }
    }
}
