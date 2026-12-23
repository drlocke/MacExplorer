import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import ExplorerSystem
import Foundation

/// ExplorerCommands' `CommandPanelPresenting`: the windows and panels of commands that the
/// Model's `DialogPresenting` has no method for.
///
/// - Help ▸ MacExplorer Help, Coming from Windows and What's New open the bundled help window
///   (MAC-G084) at their topics; Help ▸ Keyboard Shortcuts opens the live shortcut table
///   (CMD-520); Help ▸ Collect Diagnostics… the diagnostics window (MAC-G072).
/// - Tags… edits the items' tags in Properties ▸ General (the tag editor of PANE-119, MAC-G026).
/// - Customize Home… opens its section of Settings ▸ Navigation, which reorders and hides the
///   Home sections (PANE-040); the Gallery's Manage Collection… opens ExplorerDialogsUI's Manage
///   Collection sheet on the window (PANE-059).
/// - Add Phone Photos… asks where the photos come from (PANE-064): the Photos library in the
///   Gallery, an import from a connected iPhone or camera into `~/Pictures/Imported`, or a photo
///   taken with Continuity Camera into the same folder.
/// - Mail Recipient's Attach Files asks for the picture size (DEV-141).
/// - Debug ▸ Performance HUD toggles the performance overlay (VIEWS-G285).
/// - The device sheets of ExplorerDialogsUI: Import Pictures and Videos (DEV-031) and New Disk
///   Image (DEV-039, with AES-256 and its password); the one-question choice sheet answers the
///   playlist of Add to Music Playlist… (DEV-149).
/// - Visual Look Up opens ExplorerPreview's image viewer with the Look Up overlay (DEV-131), Ask
///   About This File… the Ask panel (DEV-136) and Default Apps… its window (DEV-188).
/// - File ▸ New ▸ Alias… runs ExplorerDialogsUI's New Alias wizard (OPS-102).
/// - The sheets that do their own work: Format… (DEV-017, with the destructive confirmation),
///   Clean Up… (DEV-021), the password of an encrypted disk image (DEV-035), Burn Disc Image…
///   (DEV-037), Resolve Conflicts… (DEV-068), Blur Background (DEV-132) and the Summarize panel
///   (DEV-135); the checklist of Import Finder Sidebar Favorites… (MAC-G030, MAC-G031), the
///   volume password sheet (DEV-024) and the progress sheet (NAV-049, DEV-044).
final class AppCommandPanels: CommandPanelPresenting {
    private weak var environment: AppEnvironment?
    /// The help window (created when first shown).
    private(set) var helpWindow: HelpWindowController?
    /// The Keyboard Shortcuts window (created when first shown).
    private(set) var shortcutsWindow: KeyboardShortcutsWindowController?
    /// The Collect Diagnostics… window (created when first shown).
    private(set) var diagnosticsWindow: DiagnosticsWindowController?
    /// The performance HUD while it is shown.
    private(set) var performanceHUD: PerformanceHUDController?
    /// The help library the windows use.
    let helpLibrary: HelpLibrary
    /// Whether windows are ordered on screen (tests assemble them without showing).
    var showsWindows = true
    /// The Visual Look Up viewers by image while they are open (DEV-131).
    private(set) var visualLookUpWindows: [URL: VisualLookUpWindowController] = [:]
    /// The analysis behind Visual Look Up (tests inject a fake; production: VisionKit).
    var makeImageLookUpAnalyzer: () -> any ImageLookUpAnalyzing = { VisionKitImageLookUp() }
    /// The Default Apps… window's Launch Services provider (tests inject a fake).
    var defaultAppsProvider: () -> any DefaultAppsProviding = { ApplicationService() }
    /// Opens Image Capture or Photos for the Import sheet's buttons (tests record).
    var openSystemApplication: (String) -> Void = { bundleIdentifier in AppCommandPanels.openApplication(bundleIdentifier: bundleIdentifier) }
    /// The on-device AI actions of Summarize and Ask About This File… (shared with the command
    /// handlers; tests inject actions over a scripted model).
    lazy var aiActions: AIActions = (environment?.commandEnvironment.ai as? AIActions) ?? AIActions()
    /// The versions behind Resolve Conflicts… (tests inject a scripted version store).
    var makeConflictResolver: () -> CloudConflictResolver = { CloudConflictResolver() }
    /// The subject mask and the Trash behind Blur Background: the system Trash in the running app,
    /// the environment's stand-in Trash folder in snapshots and tests.
    lazy var makeBackgroundActions: () -> BackgroundActions = { [trashFolder = environment?.configuration.trashFolder] in
        guard let trashFolder else { return BackgroundActions() }
        return BackgroundActions(trash: FolderItemTrash(folder: trashFolder))
    }

    /// The help topics the Help menu commands open.
    enum HelpTopicID {
        /// Help ▸ Coming from Windows.
        static let comingFromWindows = "coming-from-windows"
        /// Help ▸ What's New.
        static let whatsNew = "whats-new"
    }

    /// Panels for an environment.
    init(environment: AppEnvironment) {
        self.environment = environment
        helpLibrary = environment.configuration.helpDirectory.map(HelpLibrary.init(root:)) ?? .bundled
    }

    private var app: AppModel? { environment?.app }

    // MARK: Help (MAC-G084, CMD-520)

    func showHelp(anchor: String?) {
        let window = helpWindow ?? makeHelpWindow()
        helpWindow = window
        if showsWindows {
            window.show(anchor: anchor)
        } else {
            window.prepare(anchor: anchor)
        }
    }

    /// Shows a topic of the help index (the Help menu search).
    func showHelp(topic: HelpLibrary.Topic) {
        let window = helpWindow ?? makeHelpWindow()
        helpWindow = window
        window.show(topic)
    }

    private func makeHelpWindow() -> HelpWindowController {
        let window = HelpWindowController(library: helpLibrary)
        window.autosavesFrame = environment?.configuration.purpose == .production
        window.generatedContent = { [weak self] in self?.app.map(HelpGeneratedContent.make(for:)) }
        return window
    }

    func showKeyboardShortcuts() {
        guard let app else { return }
        let window = shortcutsWindow ?? KeyboardShortcutsWindowController(app: app)
        shortcutsWindow = window
        if showsWindows { window.show() } else { window.reload() }
    }

    func showComingFromWindows() {
        showHelp(anchor: HelpTopicID.comingFromWindows)
    }

    func showWhatsNew() {
        showHelp(anchor: HelpTopicID.whatsNew)
    }

    // MARK: Diagnostics (MAC-G072)

    func showCollectDiagnostics() {
        guard let environment else { return }
        let window = diagnosticsWindow ?? DiagnosticsWindowController(collector: DiagnosticsCollector(environment: environment))
        diagnosticsWindow = window
        if showsWindows { window.show() }
    }

    // MARK: Items and pages

    func editTags(of items: [URL], anchor: DialogAnchor) {
        guard !items.isEmpty else { return }
        app?.dialogs?.showProperties(PropertiesRequest(items: items, tab: .general))
    }

    func customizeHome(anchor: DialogAnchor) {
        showSettings(section: "navigation.home")
    }

    /// Manage Collection… of the Gallery (PANE-059): the sheet on the anchor's window; without the
    /// dialog coordinator (a recording presenter) its section of Settings ▸ Navigation.
    func manageGalleryCollection(anchor: DialogAnchor) {
        guard let coordinator = app?.dialogs as? DialogCoordinator else {
            showSettings(section: "navigation.gallery")
            return
        }
        Task { await coordinator.manageGalleryCollection(anchor: anchor) }
    }

    private func showSettings(section: String) {
        guard let dialogs = app?.dialogs else { return }
        if let coordinator = dialogs as? DialogCoordinator {
            coordinator.showSettings(tab: .navigation, section: section)
        } else {
            dialogs.showSettings(tab: .navigation)
        }
    }

    /// The choices of Add Phone Photos… (PANE-064).
    enum PhonePhotosChoice: String, CaseIterable {
        /// Show the Photos Library (iCloud Photos) in the Gallery.
        case photosLibrary
        /// Import the photos and videos of a connected iPhone or camera into
        /// `~/Pictures/Imported`.
        case connectedDevice
        /// Take a photo with a nearby iPhone (Continuity Camera); it is saved into
        /// `~/Pictures/Imported`.
        case takePhoto

        var title: String {
            switch self {
            case .photosLibrary: loc("phonePhotos.photosLibrary")
            case .connectedDevice: loc("phonePhotos.connectedDevice")
            case .takePhoto: loc("phonePhotos.takePhoto")
            }
        }

        var detail: String {
            switch self {
            case .photosLibrary: loc("phonePhotos.photosLibrary.detail")
            case .connectedDevice: loc("phonePhotos.connectedDevice.detail")
            case .takePhoto: loc("phonePhotos.takePhoto.detail")
            }
        }
    }

    /// What Add Phone Photos… needs from the system (tests replace it).
    struct PhonePhotosServices {
        /// The source of a connected camera's or phone's photos and videos (`nil` = no device
        /// access).
        var importSource: (CaptureDevice, AppModel) -> (any VirtualFileSource)?
        /// Picks one of several connected devices (`nil` = cancelled).
        var chooseDevice: ([CaptureDevice], DialogAnchor) async -> CaptureDevice?
        /// Shows the system's Continuity Camera menu (Take Photo, Scan Documents …) on a tab's
        /// item view; returns whether it was shown.
        var showContinuityCamera: (NSMenu, TabModel) -> Bool

        /// The live services of an environment: ImageCaptureCore through the device browser, the
        /// choice sheet, and the menu presenter of the chrome.
        static func live(_ environment: AppEnvironment?) -> PhonePhotosServices {
            PhonePhotosServices(
                importSource: { device, app in
                    guard let live = app.services.locations.devices as? LiveDeviceBrowsing else { return nil }
                    return LiveDeviceContent(browser: live.browser).importSource(for: device.id, named: device.displayName, files: [], folders: [""])
                },
                chooseDevice: { [weak environment] devices, anchor in
                    guard let coordinator = environment?.app.dialogs as? DialogCoordinator, let first = devices.first else { return devices.first }
                    let content = ChoiceSheetContent(title: loc("phonePhotos.title"), label: loc("phonePhotos.chooseDevice"),
                                                     choices: devices.map { ChoiceSheetContent.Choice(id: $0.id.rawValue, title: $0.displayName, detail: nil) },
                                                     selectedID: first.id.rawValue, confirmTitle: loc("phonePhotos.import"))
                    guard let answer = await coordinator.choose(content, anchor: anchor) else { return nil }
                    return devices.first { $0.id.rawValue == answer }
                },
                showContinuityCamera: { [weak environment] menu, tab in
                    guard let environment, let browser = environment.browserEnvironment.viewCache.cachedController(for: tab.id) else { return false }
                    // The item view must be the requestor that receives the photo (it inserts
                    // into its folder), so it takes the focus first.
                    browser.focusItemList()
                    let view = browser.view
                    environment.chromeDependencies.menuPopper.popUp(menu, at: NSPoint(x: view.bounds.midX, y: view.bounds.midY), in: view,
                                                                    highlightsFirstItem: true)
                    return true
                }
            )
        }
    }

    /// The services of Add Phone Photos… (tests replace them).
    lazy var phonePhotos = PhonePhotosServices.live(environment)

    /// The folder phone photos are imported into: `~/Pictures/Imported` (in the Gallery's
    /// collection, PANE-058).
    static func importedPhotosFolder(home: URL) -> URL {
        home.appending(components: "Pictures", "Imported", directoryHint: .isDirectory)
    }

    /// The menu that carries the system's Continuity Camera items (AppKit fills it with the
    /// nearby devices' Take Photo, Scan Documents and Add Sketch).
    static func continuityCameraMenu() -> NSMenu {
        let menu = NSMenu(title: CommandCatalog.title(of: .imageImportFromDevice))
        let item = NSMenuItem(title: CommandCatalog.title(of: .imageImportFromDevice), action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(item)
        return menu
    }

    /// The sheet content of Add Phone Photos….
    static func phonePhotosContent() -> ChoiceSheetContent {
        ChoiceSheetContent(title: loc("phonePhotos.title"), label: loc("phonePhotos.label"),
                           choices: PhonePhotosChoice.allCases.map { ChoiceSheetContent.Choice(id: $0.rawValue, title: $0.title, detail: $0.detail) },
                           selectedID: PhonePhotosChoice.photosLibrary.rawValue, confirmTitle: loc("phonePhotos.continue"))
    }

    func addPhonePhotos(anchor: DialogAnchor) {
        guard let app, let coordinator = app.dialogs as? DialogCoordinator else { return }
        let services = phonePhotos
        Task { [weak app] in
            guard let answer = await coordinator.choose(Self.phonePhotosContent(), anchor: anchor), let app,
                  let choice = PhonePhotosChoice(rawValue: answer) else { return }
            await Self.perform(choice, app: app, windowID: anchor.windowID, services: services)
        }
    }

    /// Carries out a choice of Add Phone Photos….
    static func perform(_ choice: PhonePhotosChoice, app: AppModel, windowID: UUID?, services: PhonePhotosServices? = nil) async {
        let window = windowID.flatMap(app.window(withID:)) ?? app.keyWindow
        let services = services ?? PhonePhotosServices.live(nil)
        switch choice {
        case .photosLibrary:
            _ = app.stores.settings.set(true, for: AppSettings.Keys.navigationGalleryIncludePhotosLibrary)
            if let tab = window?.activeTab, tab.location != .gallery { _ = await tab.navigate(to: .gallery) }
        case .connectedDevice:
            await importFromDevice(app: app, window: window, services: services)
        case .takePhoto:
            await takePhoto(app: app, window: window, services: services)
        }
    }

    /// Creates `~/Pictures/Imported` when it is missing (off the main thread); returns it.
    private static func prepareImportedFolder(app: AppModel) async -> URL? {
        let folder = importedPhotosFolder(home: app.homeDirectory)
        let created: Bool = await Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return true
            } catch {
                Log.app.error("Creating the Imported folder failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                return false
            }
        }.value
        return created ? folder : nil
    }

    /// Imports every photo and video of a connected iPhone or camera into
    /// `~/Pictures/Imported` (one device is asked for when several are connected); without a
    /// device, This Mac shows where it will appear.
    private static func importFromDevice(app: AppModel, window: WindowModel?, services: PhonePhotosServices) async {
        let devices = app.devices.devices.filter { $0.isReady && !$0.needsTrust }
        guard !devices.isEmpty else {
            if let tab = window?.activeTab {
                _ = await tab.navigate(to: .thisMac)
            } else {
                _ = await app.openRouter.route(.locations([.thisMac]))
            }
            app.feedback.report(loc("phonePhotos.noDevice"), category: .feedback, kind: .information, windowID: window?.id ?? app.keyWindowID, beep: false)
            return
        }
        let chosen = devices.count == 1 ? devices[0] : await services.chooseDevice(devices, .window(window?.id))
        guard let device = chosen, let source = services.importSource(device, app),
              let operationServices = (app.services.undo as? LiveUndoExecutor)?.executor.services,
              let folder = await prepareImportedFolder(app: app) else { return }
        let job = ImportJob(source: .device(source), destination: folder, subfolders: .none, services: operationServices)
        guard let id = await app.operations.submit(.job(job), origin: .none, checksDestination: false) else { return }
        if let window {
            window.openTab(at: .appFolder(folder), activate: true)
        } else {
            _ = await app.openRouter.route(.folders([folder]))
        }
        Log.app.notice("Phone photo import started (\(id.uuidString, privacy: .public))")
    }

    /// Opens `~/Pictures/Imported` and shows the system's Continuity Camera menu there: the photo
    /// taken with the iPhone is inserted into that folder by its item view.
    private static func takePhoto(app: AppModel, window: WindowModel?, services: PhonePhotosServices) async {
        guard let folder = await prepareImportedFolder(app: app) else { return }
        let target: WindowModel
        if let window {
            window.openTab(at: .appFolder(folder), activate: true)
            target = window
        } else {
            target = await app.openWindow(at: .appFolder(folder))
        }
        guard let tab = target.activeTab else { return }
        if let directory = tab.directory { _ = await directory.firstResponse() }
        // The tab's item view is created when the window shows the tab (bounded wait).
        for _ in 0..<40 {
            if services.showContinuityCamera(continuityCameraMenu(), tab) { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        Log.app.error("The Continuity Camera menu could not be shown: the tab has no item view")
    }

    // MARK: Share (DEV-141)

    /// The sheet content of Attach Files: one choice per picture size with its estimated total.
    static func attachFilesContent(_ request: AttachFilesRequest, formatter: DialogFormatter) -> ChoiceSheetContent {
        let choices = MailPictureSize.allCases.map { size -> ChoiceSheetContent.Choice in
            let detail = request.estimatedTotals[size].map { AttachFilesRequest.estimatedSizeText(formatter.size($0)) }
            return ChoiceSheetContent.Choice(id: size.rawValue, title: size.title, detail: detail)
        }
        return ChoiceSheetContent(title: AttachFilesRequest.title, label: AttachFilesRequest.pictureSizeLabel, choices: choices,
                                  selectedID: request.defaultSize.rawValue, confirmTitle: AttachFilesRequest.attachButton)
    }

    func chooseMailPictureSize(_ request: AttachFilesRequest, anchor: DialogAnchor) async -> MailPictureSize? {
        guard let environment, let coordinator = environment.app.dialogs as? DialogCoordinator else { return request.defaultSize }
        let content = Self.attachFilesContent(request, formatter: environment.dialogEnvironment.formatter)
        guard let answer = await coordinator.choose(content, anchor: anchor) else { return nil }
        return MailPictureSize(rawValue: answer)
    }

    // MARK: Performance HUD (VIEWS-G285)

    var isPerformanceHUDVisible: Bool { performanceHUD?.isVisible ?? false }

    func setPerformanceHUDVisible(_ visible: Bool) {
        guard let environment else { return }
        if visible {
            let hud = performanceHUD ?? PerformanceHUDController(environment: environment)
            performanceHUD = hud
            hud.show(onScreen: showsWindows)
        } else {
            performanceHUD?.hide()
            performanceHUD = nil
        }
    }

    // MARK: Device sheets (DEV-031, DEV-039)

    /// The coordinator of the environment's dialogs (`nil` with a recording presenter).
    private var coordinator: DialogCoordinator? { app?.dialogs as? DialogCoordinator }

    /// Import Pictures and Videos (DEV-031): the sheet with the destination, the subfolder naming
    /// and "Delete from device after importing". [Open Photos] and [Open Image Capture] hand the
    /// import to those apps and end the command.
    func chooseImportOptions(_ request: ImportPicturesRequest, anchor: DialogAnchor) async -> ImportPicturesChoice {
        guard let coordinator else { return .unsupported }
        let preset = ImportPicturesSheetOptions(destination: request.options.destination, subfolders: request.options.subfolders,
                                                deletesAfterImport: request.options.deletesAfterImport)
        switch await coordinator.devices.chooseImportOptions(sourceName: request.sourceName, options: preset, anchor: anchor) {
        case .importItems(let chosen)?:
            return .importItems(ImportPicturesOptions(destination: chosen.destination, subfolders: chosen.subfolders,
                                                      deletesAfterImport: chosen.deletesAfterImport))
        case .openPhotos?:
            openSystemApplication(Self.photosBundleIdentifier)
            return .cancelled
        case .openImageCapture?:
            openSystemApplication(Self.imageCaptureBundleIdentifier)
            return .cancelled
        case nil:
            return .cancelled
        }
    }

    /// Photos' bundle identifier.
    static let photosBundleIdentifier = "com.apple.Photos"
    /// Image Capture's bundle identifier.
    static let imageCaptureBundleIdentifier = "com.apple.Image_Capture"

    /// Launches an app by bundle identifier; the Launch Services lookup runs off the main actor.
    nonisolated static func openApplication(bundleIdentifier: String) {
        Task.detached(priority: .userInitiated) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
                Log.app.error("No app with the bundle identifier \(bundleIdentifier, privacy: .public)")
                return
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            } catch {
                Log.app.error("Opening \(bundleIdentifier, privacy: .public) failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
        }
    }

    /// New Disk Image from “Folder”… (DEV-039): the sheet with name, format, encryption (AES-128
    /// or AES-256 with the password fields) and destination.
    func chooseDiskImageOptions(_ request: NewDiskImageRequest, anchor: DialogAnchor) async -> NewDiskImageChoice {
        guard let coordinator else { return .unsupported }
        guard let options = await coordinator.devices.chooseDiskImageOptions(folder: request.folder, options: request.options, formats: request.formats,
                                                                             encryptions: request.encryptions, anchor: anchor) else { return .cancelled }
        return .create(options)
    }

    // MARK: One choice (DEV-149)

    /// The sheet content of a command's one-question choice.
    static func choiceContent(_ request: OptionChoiceRequest) -> ChoiceSheetContent {
        ChoiceSheetContent(title: request.title, label: request.label,
                           choices: request.options.map { ChoiceSheetContent.Choice(id: $0.id, title: $0.title, detail: $0.detail) },
                           selectedID: request.selectedID, confirmTitle: request.confirmTitle)
    }

    /// A one-question sheet with radio choices (the playlist of Add to Music Playlist…).
    func chooseOption(_ request: OptionChoiceRequest, anchor: DialogAnchor) async -> OptionChoiceAnswer {
        guard let coordinator else { return .unsupported }
        guard let answer = await coordinator.choose(Self.choiceContent(request), anchor: anchor) else { return .cancelled }
        return .chosen(answer)
    }

    // MARK: Checklist, volume password, progress (MAC-G030, MAC-G031, DEV-024, NAV-049, DEV-044)

    /// The sheet content of a command's checklist.
    static func checklistContent(_ request: ChecklistRequest) -> ChecklistSheetContent {
        ChecklistSheetContent(
            title: request.title, message: request.message,
            groups: request.groups.map { group in
                ChecklistSheetContent.Group(id: group.id, title: group.title, rows: group.rows.map { row in
                    ChecklistSheetContent.Row(id: row.id, title: row.title, detail: row.detail, symbolName: row.symbolName, isChecked: row.isChecked)
                })
            },
            confirmTitle: request.confirmTitle, cancelTitle: request.cancelTitle)
    }

    /// Groups of check boxes (Import Finder Sidebar Favorites…, MAC-G030, MAC-G031): the
    /// identifiers of the checked rows.
    func chooseChecklist(_ request: ChecklistRequest, anchor: DialogAnchor) async -> ChecklistAnswer {
        guard let coordinator else { return .unsupported }
        guard let checked = await coordinator.chooseChecklist(Self.checklistContent(request), anchor: anchor) else { return .cancelled }
        return .chosen(checked)
    }

    /// The sheet purpose of a volume password request.
    static func passwordPurpose(_ purpose: VolumePasswordRequest.Purpose) -> VolumePasswordSheetContent.Purpose {
        switch purpose {
        case .encrypt: .encrypt
        case .decrypt: .decrypt
        case .unlock: .unlock
        case .changePassword: .changePassword
        }
    }

    /// The password sheet of Encrypt, Decrypt, Unlock and Change Password (DEV-024); the sheet
    /// refuses a verification that does not match before it closes.
    func askVolumePassword(_ request: VolumePasswordRequest, anchor: DialogAnchor) async -> VolumePasswordChoice {
        guard let coordinator else { return .unsupported }
        let content = VolumePasswordSheetContent(purpose: Self.passwordPurpose(request.purpose), title: request.title, message: request.message,
                                                 confirmTitle: request.confirmTitle, problem: request.problem)
        guard let answer = await coordinator.askVolumePassword(content, anchor: anchor) else { return .cancelled }
        return .entered(VolumePasswordAnswer(currentPassword: answer.currentPassword, newPassword: answer.newPassword, hint: answer.hint,
                                             remembersInKeychain: answer.remembersInKeychain))
    }

    /// "Connecting to “nas”…" with an indeterminate bar and [Cancel] (NAV-049, DEV-044):
    /// Cancel, ⎋ and ⌘. call `onCancel` once; the command closes the sheet when its work ends.
    func showProgress(_ request: ProgressSheetRequest, anchor: DialogAnchor, onCancel: @escaping @MainActor () -> Void) -> (any CommandProgressSheet)? {
        guard let coordinator else { return nil }
        return coordinator.showProgress(message: request.message, anchor: anchor, onCancel: onCancel)
    }

    // MARK: Drive and disk image sheets (DEV-017, DEV-021, DEV-035, DEV-037)

    /// Format… (DEV-017): ExplorerDialogsUI's Format sheet, which asks the destructive
    /// confirmation ([Cancel] is the default) and formats through `diskutil`; it refuses the
    /// startup disk.
    func formatDrive(_ target: FormatTarget, anchor: DialogAnchor) async -> FormatDriveChoice {
        guard let coordinator else { return .unsupported }
        switch await coordinator.devices.formatDrive(target, formatter: makeVolumeFormatter(), anchor: anchor) {
        case .formatted(let request): return .formatted(request)
        case .cancelled: return .cancelled
        }
    }

    /// The formatter behind the Format sheet (tests inject one with a scripted process runner;
    /// internal disks go through the vetted administrator path, D-55).
    var makeVolumeFormatter: () -> VolumeFormatter = { VolumeFormatter(runner: ProcessRunner(), administrator: VettedAdministratorCommands()) }

    /// Clean Up… of a local volume (DEV-021, PANE-145): the checklist sheet; the checked
    /// categories run as file operations.
    func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async -> CommandSheetOutcome {
        guard let coordinator else { return .unsupported }
        let placement = coordinator.placement.placement(for: DialogAnchor(windowID: anchor.windowID))
        return await coordinator.cleanUpDialogs.cleanUp(volume: volume, placement: placement, windowID: anchor.windowID) == nil ? .cancelled : .completed
    }

    /// The password of an encrypted disk image (DEV-035); after a wrong password the sheet says
    /// so (`isRetry`).
    func askDiskImagePassword(imageName: String, isRetry: Bool, anchor: DialogAnchor) async -> DiskImagePasswordChoice {
        guard let coordinator else { return .unsupported }
        guard let answer = await coordinator.devices.askDiskImagePassword(imageName: imageName, isRetry: isRetry, anchor: anchor) else { return .cancelled }
        return .entered(answer.password, remembersPassword: answer.remembersPassword)
    }

    /// Burn Disc Image… (DEV-037): the burner pop-up, Verify disc after burning and Eject when
    /// done.
    func chooseBurnOptions(imageName: String, burners: [OpticalDrive], anchor: DialogAnchor) async -> BurnOptionsChoice {
        guard let coordinator else { return .unsupported }
        guard let answer = await coordinator.devices.chooseBurnOptions(imageName: imageName, burners: burners, anchor: anchor) else { return .cancelled }
        return .burn(answer.burner, answer.options)
    }

    // MARK: Cloud, image and AI sheets (DEV-068, DEV-132, DEV-135)

    /// Resolve Conflicts… (DEV-068): the versions sheet; the copies it keeps are named with the
    /// duplicate style of `files.copyNaming`.
    func resolveCloudConflicts(of item: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        guard let coordinator, let app else { return .unsupported }
        let outcome = await coordinator.cloud.resolveConflicts(of: item, resolver: makeConflictResolver(),
                                                               namingStyle: app.settings[AppSettings.Keys.filesCopyNaming], anchor: anchor)
        return outcome == .cancelled ? .cancelled : .completed
    }

    /// Free Up Space in a cloud (DEV-212).
    func freeUpSpace(in cloud: CloudProvider, anchor: DialogAnchor) async -> CommandSheetOutcome {
        guard let coordinator, let app else { return .unsupported }
        return await coordinator.cloud.freeUpSpace(in: cloud, app: app, anchor: anchor) ? .completed : .cancelled
    }

    /// Blur Background (DEV-132): the editor sheet saves the copy, or replaces the original after
    /// its confirmation and registers Edit ▸ Undo itself.
    func blurBackground(_ image: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        guard let coordinator else { return .unsupported }
        return await coordinator.blurBackground(image, actions: makeBackgroundActions(), anchor: anchor) == .cancelled ? .cancelled : .completed
    }

    /// Summarize (DEV-135): the panel offers the download of a cloud-only document first, then
    /// streams the summary with [Copy] and [Save as Text…].
    func summarize(_ document: URL, anchor: DialogAnchor) async -> CommandSheetOutcome {
        guard let coordinator else { return .unsupported }
        return await coordinator.summarize(document, ai: aiActions, anchor: anchor) == nil ? .cancelled : .completed
    }

    // MARK: New Alias wizard (OPS-102)

    /// File ▸ New ▸ Alias… (OPS-102): ExplorerDialogsUI's New Alias wizard on the anchor's window.
    /// Step 1 asks for the item or address, step 2 for the name; the command creates an alias, an
    /// internet shortcut or a location file with that name.
    func newAliasWizard(in folder: URL, anchor: DialogAnchor) async -> NewAliasWizardChoice {
        guard let coordinator else { return .unsupported }
        guard let result = await coordinator.newAlias(NewAliasWizardRequest(folder: folder), anchor: anchor) else { return .cancelled }
        return .create(Self.aliasTarget(of: result.target), name: result.name)
    }

    /// The command's target of a wizard answer (the same three kinds).
    static func aliasTarget(of target: NewAliasWizardResult.Target) -> NewAliasTarget {
        switch target {
        case .item(let url): .item(url)
        case .internetShortcut(let url): .internetShortcut(url)
        case .locationFile(let url): .locationFile(url)
        }
    }

    // MARK: Visual Look Up, Ask About This File, Default Apps (DEV-131, DEV-136, DEV-188)

    /// Ask About This File… (DEV-136): the Ask panel next to the anchor's window, one session per
    /// file while it is open.
    func askAboutFile(_ url: URL, anchor: DialogAnchor) {
        guard let coordinator else {
            Log.app.notice("Ask About This File needs the dialog coordinator")
            return
        }
        coordinator.askAboutFile(url, ai: aiActions, anchor: anchor)
    }

    /// Visual Look Up (DEV-131): the image viewer with the Look Up overlay; one viewer per image
    /// (a second request brings it forward). The optional web search stays hidden: MacExplorer
    /// uploads no image anywhere. The viewer announces through the app's announcement center
    /// (app-wide, because the viewer is the key window while it shows; A11Y-G020), reports
    /// failures through the user feedback (A11Y-G121) and follows View ▸ Text Size (A11Y-G081).
    func showVisualLookUp(for image: URL) {
        if let open = visualLookUpWindows[image] {
            if showsWindows { open.showWindow(nil) }
            return
        }
        let feedback = environment?.previewFeedback(key: "visualLookUp", scope: .global, windowID: { nil }) ?? .none
        let viewer = VisualLookUpWindowController(imageURL: image, analyzer: makeImageLookUpAnalyzer(), webSearch: nil, consent: nil,
                                                  feedback: feedback, textScale: environment?.textScale.factor ?? 1)
        viewer.onClose = { [weak self] in self?.visualLookUpWindows[image] = nil }
        visualLookUpWindows[image] = viewer
        if showsWindows {
            viewer.present()
        } else {
            viewer.start()
        }
    }

    /// View ▸ Text Size changed: the open Visual Look Up viewers relayout (A11Y-G081).
    func applyTextScale(_ factor: Double) {
        for viewer in visualLookUpWindows.values where viewer.textScale != factor { viewer.textScale = factor }
    }

    /// Default Apps… (DEV-188): the window with the common types, their default apps and the URL
    /// schemes.
    func showDefaultApps() {
        guard let coordinator else {
            Log.app.notice("Default Apps needs the dialog coordinator")
            return
        }
        let provider = defaultAppsProvider()
        Task { await coordinator.showDefaultApps(provider: provider) }
    }

    // MARK: Teardown

    /// Closes the panels' windows (tests; the app process ends instead).
    func tearDown() {
        helpWindow?.close()
        shortcutsWindow?.close()
        diagnosticsWindow?.close()
        performanceHUD?.hide()
        performanceHUD = nil
        for viewer in visualLookUpWindows.values { viewer.close() }
        visualLookUpWindows.removeAll()
    }
}

/// A Trash that moves items into a folder (the stand-in Trash of snapshots and hosted tests, so
/// Blur Background's Replace Original never reaches the user's Trash). A name already taken gets
/// a number ("photo 2.png").
nonisolated struct FolderItemTrash: ItemTrashing {
    /// The folder that stands in for the Trash.
    let folder: URL

    func trashItem(at url: URL) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = url.lastPathComponent // posix-name: the on-disk name of the trashed item
        let base = url.deletingPathExtension().lastPathComponent // posix-name: derived from the on-disk name
        let pathExtension = url.pathExtension
        var destination = folder.appending(component: name) // posix-name: the on-disk name of the trashed item
        var number = 2
        while manager.fileExists(atPath: destination.path(percentEncoded: false)) {
            let numbered = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
            destination = folder.appending(component: numbered) // posix-name: generated from the on-disk name
            number += 1
        }
        try manager.moveItem(at: url, to: destination)
        return destination
    }
}

/// ExplorerDialogsUI's progress sheet is the command's progress sheet: ``close()`` removes it.
extension ProgressSheet: @retroactive CommandProgressSheet {}
