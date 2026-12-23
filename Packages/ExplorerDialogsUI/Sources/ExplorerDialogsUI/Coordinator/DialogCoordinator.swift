import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The app's ``ExplorerModel/DialogPresenting``: every dialog of the specification, forwarded
/// to the controllers of ExplorerDialogsUI with the window anchoring of §5.4 — sheets on the
/// anchor's browser window (job sheets on the File Operations window while it is shown),
/// app-modal alerts without a window, and separate windows for Properties, Settings, the
/// onboarding and the diagnostics.
///
/// The composition root creates one coordinator (``init(app:environment:services:)``) and
/// assigns it to `AppModel.dialogs`. Tests build it over `RecordingDialogHost` (ExplorerDialogsUITestSupport) and the
/// recording services, so nothing appears on screen.
public final class DialogCoordinator: DialogPresenting {
    /// What the coordinator needs besides the app model and the dialog environment.
    public struct Services {
        /// Shows and removes the dialog windows.
        public var host: any DialogPresentationHost
        /// The browser window of a window identifier (the sheet parents).
        public var browserWindow: (UUID) -> NSWindow?
        /// Shows the separate windows (File Operations, Settings, onboarding, diagnostics).
        public var windowPresenter: any WindowPresenting
        /// The reads and direct writes of Properties.
        public var propertiesDataSource: any PropertiesDataSource
        /// Open panels (icons, apps, originals).
        public var openPanels: any OpenPanelPresenting
        /// [Choose…] of the archive sheets.
        public var folderChooser: any FolderChoosing
        /// The save panel of Save Search….
        public var saveSearchPanel: any SaveSearchPanelPresenting
        /// The `System` rows of Settings and the onboarding (login item, default file manager).
        public var settingsSystem: any SettingsSystemServicing
        /// The panels of the Settings window.
        public var settingsPanels: any SettingsPanelPresenting
        /// Tells whether another app holds a global shortcut.
        public var hotKeys: any GlobalHotKeyProbing
        /// Shows About MacExplorer (the standard About panel).
        public var showAbout: () -> Void
        /// Finds optional archive tools (`zstd`).
        public var archiveTools: ArchiveToolLocator
        /// The temporary folder of archive items (MacExplorer's caches in Clean Up…, DEV-021).
        public var archiveTemporaryRoot: URL
        /// Whether Finder's sidebar can be read (the app's reader with its 2-second timeout,
        /// MAC-G030); `nil` offers the onboarding's import page.
        public var finderFavoritesAvailable: (() async -> Bool)?

        /// The services.
        public init(host: any DialogPresentationHost, browserWindow: @escaping (UUID) -> NSWindow?,
                    windowPresenter: any WindowPresenting = AppKitWindowPresenter(), propertiesDataSource: any PropertiesDataSource,
                    openPanels: any OpenPanelPresenting = SystemOpenPanels(), folderChooser: any FolderChoosing = SystemFolderChooser(),
                    saveSearchPanel: any SaveSearchPanelPresenting = SystemSaveSearchPanel(), settingsSystem: any SettingsSystemServicing,
                    settingsPanels: any SettingsPanelPresenting = SystemSettingsPanels(), hotKeys: any GlobalHotKeyProbing = CarbonHotKeyProbe(),
                    showAbout: @escaping () -> Void = { AboutPanel.show() }, archiveTools: ArchiveToolLocator = ArchiveToolLocator(),
                    archiveTemporaryRoot: URL = ArchiveTemporaryStore.defaultRoot, finderFavoritesAvailable: (() async -> Bool)? = nil) {
            self.host = host
            self.browserWindow = browserWindow
            self.windowPresenter = windowPresenter
            self.propertiesDataSource = propertiesDataSource
            self.openPanels = openPanels
            self.folderChooser = folderChooser
            self.saveSearchPanel = saveSearchPanel
            self.settingsSystem = settingsSystem
            self.settingsPanels = settingsPanels
            self.hotKeys = hotKeys
            self.showAbout = showAbout
            self.archiveTools = archiveTools
            self.archiveTemporaryRoot = archiveTemporaryRoot
            self.finderFavoritesAvailable = finderFavoritesAvailable
        }
    }

    /// The app model.
    public let app: AppModel
    /// The environment of the dialogs.
    public let environment: DialogEnvironment
    /// The services.
    public let services: Services
    /// Where dialogs appear (§5.4).
    public let placement: DialogPlacementResolver
    /// Conflicts, errors, questions and the File Operations window.
    public let fileOperations: FileOperationDialogs
    /// Confirmations, navigation, rename, undo and generic alerts.
    public let confirmations: ConfirmationDialogs
    /// The Properties windows (their Choose Application and folder picker are shared).
    public let properties: PropertiesWindows
    /// Choose Details.
    public let chooseDetailsDialog: ChooseDetailsDialog
    /// Batch Rename.
    public let bulkRenameDialog: BulkRenameDialog
    /// Go to Folder.
    public let goToFolderDialog: GoToFolderDialog
    /// Create Archive and Extract All.
    public let archives: ArchiveDialogs
    /// Connect to Server and Add a Network Location.
    public let network: NetworkDialogs
    /// New from Template and Save Search.
    public let items: ItemDialogs
    /// Customize Command Bar.
    public let commandBar: CommandBarDialogs
    /// Manage Collection… of the Gallery (PANE-059).
    public let gallery: GalleryDialogs
    /// The device sheets: disk image password, New Disk Image, Import, Burn, Format (DEV-017,
    /// DEV-031, DEV-035, DEV-037, DEV-039).
    public let devices: DeviceDialogs
    /// Resolve Conflicts… of cloud items (DEV-068).
    public let cloud: CloudDialogs
    /// The "Interrupted Operations" sheet at relaunch (OPS-G010, OPS-G012).
    public let recovery: RecoveryDialogs
    /// Clean Up… of a volume (DEV-021, PANE-145).
    public let cleanUpDialogs: CleanUpDialogs
    /// The Settings window (created when first shown).
    public private(set) var settingsWindow: SettingsWindowController?
    /// Help ▸ Shortcut Diagnostics… (created when first shown).
    public private(set) var diagnosticsWindow: ShortcutDiagnosticsWindowController?
    /// The onboarding shown now.
    public private(set) var onboardingWindow: OnboardingWindowController?
    /// Called for the frame autosave of the separate windows (the app opts in; tests do not).
    public var autosavesWindowFrames = false
    /// The host of every dialog: `services.host` with the app text size applied (A11Y-G081).
    public let host: any DialogPresentationHost
    /// The open Summarize panels (DEV-135).
    public internal(set) var summaryPanels: [SummaryPanelController] = []
    /// The Ask About This File panel while it is open (DEV-136).
    public internal(set) var askPanel: AskPanelController?
    /// The Blur Background sheet shown last (DEV-132, tests).
    public internal(set) var currentBlurSheet: BlurBackgroundSheet?
    /// The Default Apps window shown last (DEV-188, tests).
    public internal(set) var currentDefaultAppsSheet: DefaultAppsSheet?
    /// The View Options panel (VIEWS-G240), created when `ui.viewOptionsPanel.open` is first on.
    public private(set) var viewOptionsPanel: ViewOptionsPanelController?
    private var viewOptionsToken: ObserverToken?

    /// A coordinator over `app`.
    public init(app: AppModel, environment: DialogEnvironment, services: Services) {
        self.app = app
        self.environment = environment
        self.services = services
        let host: any DialogPresentationHost = ScalingDialogHost(base: services.host, scaler: environment.textScaling)
        self.host = host
        let placement = DialogPlacementResolver(browserWindow: services.browserWindow)
        self.placement = placement
        fileOperations = FileOperationDialogs(center: app.operations, environment: environment, host: host, placement: placement,
                                              windowPresenter: services.windowPresenter)
        // DEV-085: jobs that need an archive's password ask through the session's password store.
        fileOperations.archivePasswords = (app.services.jobs as? LiveJobFactory)?.passwords
        confirmations = ConfirmationDialogs(environment: environment, host: host, placement: placement)
        properties = PropertiesWindows(app: app, environment: environment, dataSource: services.propertiesDataSource, host: host)
        chooseDetailsDialog = ChooseDetailsDialog(environment: environment, host: host, placement: placement)
        bulkRenameDialog = BulkRenameDialog(app: app, environment: environment, host: host, placement: placement)
        goToFolderDialog = GoToFolderDialog(app: app, environment: environment, host: host, placement: placement)
        archives = ArchiveDialogs(app: app, environment: environment, host: host, placement: placement, chooser: services.folderChooser)
        archives.tools = services.archiveTools
        network = NetworkDialogs(app: app, environment: environment, host: host, placement: placement)
        items = ItemDialogs(environment: environment, host: host, placement: placement, saveSearchPanel: services.saveSearchPanel)
        commandBar = CommandBarDialogs(app: app, environment: environment, host: host, placement: placement)
        gallery = GalleryDialogs(app: app, environment: environment, host: host, placement: placement, chooser: services.folderChooser)
        devices = DeviceDialogs(environment: environment, host: host, placement: placement, chooser: services.folderChooser)
        cloud = CloudDialogs(environment: environment, host: host, placement: placement)
        recovery = RecoveryDialogs(environment: environment, host: host, placement: placement)
        cleanUpDialogs = CleanUpDialogs(app: app, environment: environment, host: host, placement: placement)
        cleanUpDialogs.archiveTemporaryRoot = services.archiveTemporaryRoot
        let settingsSystem = services.settingsSystem
        cleanUpDialogs.thumbnailBytes = { settingsSystem.thumbnailCacheUsage }
        cleanUpDialogs.clearThumbnails = { await settingsSystem.clearThumbnailCache() }
        properties.openPanels = services.openPanels
        properties.applicationChooser.placement = placement
        properties.applicationChooser.openPanels = services.openPanels
        properties.folderPicker.placement = placement
        properties.revealItem = { [weak app] url in
            guard let app else { return }
            Task { _ = await app.openRouter.route(.reveal([url])) }
        }
        properties.showTrashSettings = { [weak self] in self?.showSettings(tab: .files, section: "files.deleteTrash") }
        properties.cleanUp = { [weak self] volume, placement in await self?.cleanUpDialogs.cleanUp(volume: volume, placement: placement) }
        viewOptionsToken = app.observeSettings([AppSettings.Keys.uiViewOptionsPanelOpen.name]) { [weak self] in self?.followViewOptionsSetting() }
        followViewOptionsSetting()
    }

    /// View ▸ Show View Options (⌘J) toggles `ui.viewOptionsPanel.open`; the panel is created
    /// the first time it is on (also at launch when it was open at quit) and then follows the
    /// setting itself.
    private func followViewOptionsSetting() {
        guard viewOptionsPanel == nil, app.settings[AppSettings.Keys.uiViewOptionsPanelOpen] else { return }
        viewOptionsPanel = ViewOptionsPanelController(model: ViewOptionsModel(app: app), presenter: services.windowPresenter,
                                                      openPanels: services.openPanels)
    }

    // MARK: File operations

    public func resolveConflicts(_ conflicts: [FileConflict], job: OperationProgress, anchor: DialogAnchor) async -> ConflictAnswer {
        await fileOperations.resolveConflicts(conflicts, job: job, anchor: anchor)
    }

    public func recover(from failure: OperationFailure, job: OperationProgress, anchor: DialogAnchor) async -> ErrorRecoveryDecision {
        await fileOperations.recover(from: failure, job: job, anchor: anchor)
    }

    public func answer(_ question: OperationQuestion, job: OperationProgress, anchor: DialogAnchor) async -> OperationAnswer {
        await fileOperations.answer(question, job: job, anchor: anchor)
    }

    public func askArchivePassword(_ request: ArchivePasswordRequest, anchor: DialogAnchor) async -> ArchivePasswordAnswer? {
        await archives.askArchivePassword(request, anchor: anchor)
    }

    public func confirmDelete(_ confirmation: DeleteConfirmation, anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        await confirmations.confirmDelete(confirmation, items: [], anchor: anchor)
    }

    /// The delete confirmation with the items it concerns (one item shows its icon, type, size
    /// and date, OPS-076).
    public func confirmDelete(_ confirmation: DeleteConfirmation, items: [URL], anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        await confirmations.confirmDelete(confirmation, items: items, anchor: anchor)
    }

    public func showFileOperations() {
        fileOperations.showFileOperations()
    }

    /// Whether the File Operations window is shown (Window ▸ File Operations, OPS-041).
    public var isFileOperationsShown: Bool { fileOperations.operationsWindow.isShown }

    /// Hides the File Operations window.
    public func hideFileOperations() {
        fileOperations.operationsWindow.closeWindow()
    }

    // MARK: Rename

    public func confirmExtensionChange(_ request: ExtensionChangeRequest, anchor: DialogAnchor) async -> ExtensionChangeChoice {
        await confirmations.confirmExtensionChange(request, anchor: anchor)
    }

    public func confirmLeadingDot(_ request: LeadingDotRequest, anchor: DialogAnchor) async -> Bool {
        await confirmations.confirmLeadingDot(request, anchor: anchor)
    }

    public func resolveRenameConflict(_ request: RenameConflictRequest, anchor: DialogAnchor) async -> RenameConflictChoice {
        await confirmations.resolveRenameConflict(request, anchor: anchor)
    }

    public func bulkRename(_ request: BulkRenameRequest, anchor: DialogAnchor) async -> BulkRenameResult? {
        await bulkRenameDialog.bulkRename(request, anchor: anchor)
    }

    // MARK: Navigation and opening

    public func showLocationUnavailable(_ request: LocationUnavailableRequest, anchor: DialogAnchor) async -> LocationUnavailableChoice {
        await confirmations.showLocationUnavailable(request, anchor: anchor)
    }

    public func showAccessDenied(_ request: AccessDeniedRequest, anchor: DialogAnchor) async {
        await confirmations.showAccessDenied(request, anchor: anchor)
    }

    public func confirmDropBox(_ request: DropBoxWarningRequest, anchor: DialogAnchor) async -> Bool {
        await confirmations.confirmDropBox(request, anchor: anchor)
    }

    public func showBrokenAlias(_ request: BrokenAliasRequest, anchor: DialogAnchor) async -> BrokenAliasChoice {
        await confirmations.showBrokenAlias(request, anchor: anchor)
    }

    public func confirmConnect(server: String, itemName: String, anchor: DialogAnchor) async -> Bool {
        await confirmations.confirmConnect(server: server, itemName: itemName, anchor: anchor)
    }

    public func confirmOpeningMany(count: Int, anchor: DialogAnchor) async -> Bool {
        await confirmations.confirmOpeningMany(count: count, verb: .open, anchor: anchor)
    }

    /// The confirmation before opening, printing or editing many items (CMD-196, D-68).
    public func confirmOpeningMany(count: Int, verb: OpeningVerb, anchor: DialogAnchor) async -> Bool {
        let openVerb: OpenManyVerb = switch verb {
        case .open: .open
        case .print: .print
        case .edit: .edit
        }
        return await confirmations.confirmOpeningMany(count: count, verb: openVerb, anchor: anchor)
    }

    /// "MacExplorer can’t find “xyz”." with [Go to “…”] (NAV-052); `true` = go to the suggestion.
    public func showCantFind(_ notFound: AddressResolution.NotFound, anchor: DialogAnchor) async -> Bool {
        await confirmations.showCantFind(notFound, anchor: anchor)
    }

    public func chooseApplication(_ request: ChooseApplicationRequest, anchor: DialogAnchor) async -> ChooseApplicationResult? {
        await properties.applicationChooser.chooseApplication(request, anchor: anchor)
    }

    public func goToFolder(_ request: GoToFolderRequest, anchor: DialogAnchor) async -> String? {
        await goToFolderDialog.goToFolder(request, anchor: anchor)
    }

    // MARK: Undo and views

    public func showUndoProblem(_ request: UndoProblemRequest, anchor: DialogAnchor) async -> UndoProblemChoice {
        await confirmations.showUndoProblem(request, anchor: anchor)
    }

    public func confirmMetadataRead(_ request: MetadataReadConfirmation, anchor: DialogAnchor) async -> Bool {
        await confirmations.confirmMetadataRead(request, anchor: anchor)
    }

    public func chooseDetails(_ request: ChooseDetailsRequest, anchor: DialogAnchor) async -> [ColumnSetting]? {
        await chooseDetailsDialog.chooseDetails(request, anchor: anchor)
    }

    public func customizeCommandBar(anchor: DialogAnchor) {
        commandBar.customizeCommandBar(anchor: anchor)
    }

    // MARK: Item dialogs

    public func showProperties(_ request: PropertiesRequest) {
        properties.show(request)
    }

    public func createArchive(_ request: CreateArchiveRequest, anchor: DialogAnchor) async -> CreateArchiveResult? {
        await archives.createArchive(request, anchor: anchor)
    }

    public func extractArchive(_ request: ExtractArchiveRequest, anchor: DialogAnchor) async -> ExtractArchiveResult? {
        await archives.extractArchive(request, anchor: anchor)
    }

    public func chooseFolder(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> URL? {
        await properties.folderPicker.chooseFolder(request, anchor: anchor, itemName: request.itemName)
    }

    /// Several folders (Search Again In ▸ Custom…, SRCH-013): the system open panel with
    /// multiple selection as a sheet on the anchor's window; one folder through the folder picker.
    public func chooseFolders(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> [URL]? {
        guard request.allowsMultipleSelection else { return await chooseFolder(request, anchor: anchor).map { [$0] } }
        let parent = placement.placement(for: DialogAnchor(windowID: anchor.windowID)).parent
        let chosen = await services.folderChooser.chooseFolders(title: FolderPickerTexts.title(for: request.purpose),
                                                                prompt: FolderPickerTexts.prompt(for: request.purpose),
                                                                startingAt: request.initialFolder, parent: parent)
        guard let chosen, !chosen.isEmpty else { return nil }
        return chosen
    }

    public func newFromTemplate(_ request: NewFromTemplateRequest, anchor: DialogAnchor) async -> NewFromTemplateResult? {
        await items.newFromTemplate(request, anchor: anchor)
    }

    public func saveSearch(_ request: SaveSearchRequest, anchor: DialogAnchor) async -> SaveSearchResult? {
        await items.saveSearch(request, anchor: anchor)
    }

    /// File ▸ New ▸ Alias… (OPS-102): the New Alias wizard on the anchor's window; what to
    /// create and its name, `nil` when cancelled.
    public func newAlias(_ request: NewAliasWizardRequest, anchor: DialogAnchor) async -> NewAliasWizardResult? {
        await items.newAlias(request, app: app, openPanels: services.openPanels,
                             placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    // MARK: Network

    public func connectToServer(_ request: ConnectToServerRequest, anchor: DialogAnchor) async -> ConnectToServerResult? {
        await network.connectToServer(request, anchor: anchor)
    }

    /// The editor of a server (SRV-006).
    public func editServer(_ request: ServerEditorRequest, anchor: DialogAnchor) async -> ServerEditorResult? {
        await network.editServer(request, anchor: anchor)
    }

    /// Import from SSH Configuration… (SRV-009).
    public func chooseSSHHosts(_ request: SSHImportRequest, anchor: DialogAnchor) async -> SSHImportResult? {
        await network.chooseSSHHosts(request, anchor: anchor)
    }

    public func addNetworkLocation(anchor: DialogAnchor) async -> AddNetworkLocationResult? {
        await network.addNetworkLocation(anchor: anchor)
    }

    /// The Disconnect Network Drive sheet shown last (tests).
    public private(set) var currentDisconnectSheet: DisconnectDrivesSheet?

    /// Disconnect Network Drive… (DEV-048): the drives with check boxes; the checked identities.
    public func chooseNetworkDrivesToDisconnect(_ request: DisconnectNetworkDrivesRequest, anchor: DialogAnchor) async -> [String]? {
        guard !request.drives.isEmpty else { return [] }
        let sheet = DisconnectDrivesSheet(request: request)
        currentDisconnectSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    // MARK: App windows

    public func showSettings(tab: SettingsTab?) {
        showSettings(tab: tab, section: nil)
    }

    /// Opens Settings on `tab` and highlights `section` (`<tab>.<section>`, the deep links of
    /// Appendix B §B.1.2).
    public func showSettings(tab: SettingsTab?, section: String?) {
        makeSettingsWindow().show(tab: tab, section: section)
    }

    public func settingsDestinations() -> [SettingsDestination] { SettingsDestinations.all() }

    public func showSettings(_ destination: SettingsDestination) {
        switch destination.target {
        case .settings(let tab, let section, let row): makeSettingsWindow().show(tab: tab, section: section, row: row)
        case .systemSettings(let url): services.settingsSystem.openSystemSettings(url)
        }
    }

    /// The Settings window (created on first use).
    @discardableResult
    public func makeSettingsWindow() -> SettingsWindowController {
        if let settingsWindow { return settingsWindow }
        let settingsEnvironment = SettingsEnvironment(system: services.settingsSystem, panels: services.settingsPanels, hotKeys: services.hotKeys)
        settingsEnvironment.showShortcutDiagnostics = { [weak self] in self?.showShortcutDiagnostics() }
        settingsEnvironment.manageGalleryCollection = { [weak self] in
            guard let self, let parent = self.settingsWindow?.window else { return }
            Task { await self.gallery.manageCollection(placement: .sheet(parent: parent)) }
        }
        settingsEnvironment.announce = { [weak self] text in self?.environment.announceNavigation(text, .medium) }
        let controller = SettingsWindowController(app: app, environment: settingsEnvironment, dialogEnvironment: environment, host: host,
                                                  presenter: services.windowPresenter)
        if autosavesWindowFrames { controller.enableFrameAutosave() }
        settingsWindow = controller
        return controller
    }

    public func showShortcutDiagnostics() {
        if let diagnosticsWindow {
            diagnosticsWindow.show()
            return
        }
        let controller = ShortcutDiagnosticsWindowController(model: ShortcutDiagnosticsModel(registry: app.keyBindings), pasteboard: environment.pasteboard,
                                                             presenter: services.windowPresenter)
        controller.feedback = DialogFeedback(environment: environment)
        if autosavesWindowFrames { controller.window.setFrameAutosaveName("MacExplorer Shortcut Diagnostics") }
        diagnosticsWindow = controller
        controller.show()
    }

    public func showOnboarding(_ request: OnboardingRequest) async -> OnboardingResult {
        if let onboardingWindow {
            onboardingWindow.window.makeKeyAndOrderFront(nil)
            return OnboardingResult(completedSteps: [])
        }
        let actions = CoordinatorOnboardingActions(coordinator: self)
        let controller = OnboardingWindowController(model: OnboardingModel(request: request, actions: actions), presenter: services.windowPresenter)
        controller.feedback = DialogFeedback(environment: environment)
        environment.textScaling.register(controller.window, sizing: .grow)
        onboardingWindow = controller
        let result = await controller.run()
        onboardingWindow = nil
        return result
    }

    public func showAbout() {
        services.showAbout()
    }

    /// Edit ▸ Show Clipboard (created when first shown).
    public private(set) var clipboardWindow: ClipboardWindowController?

    /// The clipboard window exists (Edit ▸ Show Clipboard is enabled, CMD-502).
    public var canShowClipboard: Bool { true }

    /// Edit ▸ Show Clipboard (CMD-502).
    public func showClipboard() {
        let controller = clipboardWindow ?? ClipboardWindowController(pasteboard: environment.pasteboard, presenter: services.windowPresenter)
        if autosavesWindowFrames, clipboardWindow == nil { controller.window.setFrameAutosaveName("MacExplorer Clipboard") }
        clipboardWindow = controller
        controller.show()
    }

    /// Tools ▸ Automatic Rules (created when first shown).
    public private(set) var rulesWindow: RulesWindowController?

    /// Tools ▸ Automatic Rules and Create Rule for This Folder… (RULE-001, RULE-003).
    public func showAutomaticRules(newRuleFor folder: URL?) {
        makeRulesWindow().show(newRuleFor: folder)
    }

    /// The window of the automatic rules (created on first use).
    @discardableResult
    public func makeRulesWindow() -> RulesWindowController {
        if let rulesWindow { return rulesWindow }
        let controller = RulesWindowController(app: app, environment: environment, host: host, folderChooser: services.folderChooser,
                                               openPanels: services.openPanels, presenter: services.windowPresenter)
        if autosavesWindowFrames { controller.enableFrameAutosave() }
        rulesWindow = controller
        return controller
    }

    public func showAlert(_ request: AlertRequest, anchor: DialogAnchor) async -> AlertResponse {
        await confirmations.showAlert(request, anchor: anchor)
    }

    // MARK: Panels of the command handlers

    /// Clean Up… of a volume (DEV-021, PANE-145, `drive.cleanUp`): the checklist sheet on the
    /// anchor's window; the checked categories run as normal operations.
    public func cleanUp(volume: VolumeRecord, anchor: DialogAnchor) async {
        await cleanUpDialogs.cleanUp(volume: volume, anchor: anchor)
    }

    /// Clean Up… of the volume mounted at `mountPoint` (`nil` when no such volume is known).
    @discardableResult
    public func cleanUpVolume(mountedAt mountPoint: URL, anchor: DialogAnchor) async -> Bool {
        guard let volume = app.volumes.volume(mountedAt: mountPoint) else { return false }
        await cleanUp(volume: volume, anchor: anchor)
        return true
    }

    /// Manage Collection… of the Gallery (PANE-059, `view.manageCollection`): the sheet on the
    /// anchor's window; OK stores the folders and restarts the Gallery's query.
    public func manageGalleryCollection(anchor: DialogAnchor) async {
        await gallery.manageCollection(anchor: anchor)
    }

    /// The choice sheet shown last (tests).
    public private(set) var currentChoiceSheet: ChoiceSheet?
    /// The progress sheet shown last (tests).
    public private(set) var currentProgressSheet: ProgressSheet?
    /// The checklist sheet shown last (tests).
    public private(set) var currentChecklistSheet: ChecklistSheet?

    /// A one-question sheet with radio buttons on the anchor's window (the Attach Files sheet of
    /// Mail Recipient, DEV-141, for the app's `CommandPanelPresenting`); the chosen identifier,
    /// `nil` = cancelled.
    public func choose(_ content: ChoiceSheetContent, anchor: DialogAnchor) async -> String? {
        let sheet = ChoiceSheet(content: content)
        currentChoiceSheet = sheet
        environment.announce(content.title, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    /// The progress sheet of work the user waits for (NAV-049, DEV-044) on the anchor's window,
    /// for the app's `CommandPanelPresenting.showProgress`: Cancel, ⎋ and ⌘. call `onCancel`
    /// once; ``ProgressSheet/close()`` removes it when the work ends.
    public func showProgress(message: String, anchor: DialogAnchor, onCancel: @escaping @MainActor () -> Void) -> ProgressSheet {
        let sheet = ProgressSheet(message: message, onCancel: onCancel)
        currentProgressSheet = sheet
        environment.announce(message, .medium)
        sheet.present(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
        return sheet
    }

    /// A sheet of grouped check boxes on the anchor's window (the Finder favorites import,
    /// MAC-G030/MAC-G031), for the app's `CommandPanelPresenting.chooseChecklist`: the checked
    /// row identifiers, `nil` = cancelled.
    public func chooseChecklist(_ content: ChecklistSheetContent, anchor: DialogAnchor) async -> Set<String>? {
        let sheet = ChecklistSheet(content: content)
        currentChecklistSheet = sheet
        environment.announce(content.title, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    /// The copy preview shown last (tests).
    private(set) var currentComparisonCopySheet: ComparisonCopySheet?

    /// What copying items of a comparison changes (CMP-008), on the anchor's window; `true` = Copy.
    public func confirmComparisonCopy(_ request: ComparisonCopyRequest, anchor: DialogAnchor) async -> Bool {
        let content = ComparisonCopyContent(request, home: app.homeDirectory, formatter: environment.formatter)
        let sheet = ComparisonCopySheet(content: content)
        currentComparisonCopySheet = sheet
        environment.announce(content.title + " " + content.summary, .medium)
        return await sheet.run(host: host, placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    /// The password sheet of a volume encryption command (DEV-024) on the anchor's window, for
    /// the app's `CommandPanelPresenting.askVolumePassword`; `nil` = cancelled.
    public func askVolumePassword(_ content: VolumePasswordSheetContent, anchor: DialogAnchor) async -> VolumePasswordSheetAnswer? {
        await devices.askVolumePassword(content, anchor: anchor)
    }
}

/// The onboarding's actions over the coordinator's services and the app model.
@MainActor
final class CoordinatorOnboardingActions: OnboardingActions {
    private weak var coordinator: DialogCoordinator?

    init(coordinator: DialogCoordinator) {
        self.coordinator = coordinator
    }

    func fullDiskAccessStatus() async -> PrivacyAccessStatus {
        await coordinator?.app.services.privacy.fullDiskAccessStatus() ?? .undetermined
    }

    func openFullDiskAccessSettings() async {
        _ = await coordinator?.app.services.privacy.openPrivacySettings(for: .fullDiskAccess)
    }

    func importFinderFavorites() async {
        guard let app = coordinator?.app else { return }
        _ = await app.dispatcher.perform(.navImportFinderFavorites, in: CommandContext(app: app, surface: .dialog, items: []))
    }

    func defaultFileManagerStatus() async -> DefaultFileViewerStatus {
        guard let system = coordinator?.services.settingsSystem else {
            return DefaultFileViewerStatus(folderHandler: .unknown, fileViewer: nil, fileViewerIsMacExplorer: false)
        }
        return await system.defaultFileManagerStatus()
    }

    func makeDefaultFileViewer() async throws(ExplorerError) {
        try await coordinator?.services.settingsSystem.makeDefaultFileViewer()
    }

    func loginItemStatus() async -> LoginItemStatus {
        await coordinator?.services.settingsSystem.loginItemStatus() ?? .unavailable
    }

    func openAtLogin() async throws(ExplorerError) {
        try await coordinator?.services.settingsSystem.setOpenAtLogin(true)
    }

    func globalShortcutDisplay() -> String? {
        coordinator?.app.settings[AppSettings.Keys.generalGlobalShortcutOpenWindow]?.displayString
    }

    func showGlobalShortcutSettings() {
        coordinator?.showSettings(tab: .general, section: "general.globalShortcuts")
    }

    func defaultSearchScope() -> AppSettings.SearchDefaultScope {
        coordinator?.app.settings[AppSettings.Keys.searchDefaultScope] ?? .currentFolder
    }

    func setDefaultSearchScope(_ scope: AppSettings.SearchDefaultScope) {
        _ = coordinator?.app.stores.settings.set(scope, for: AppSettings.Keys.searchDefaultScope)
    }

    func finderSearchScope() -> AppSettings.SearchDefaultScope? {
        coordinator?.services.settingsSystem.finderSearchScope
    }

    func isDefaultSearchScopeManaged() -> Bool {
        coordinator?.app.stores.settings.managedKeys.contains(AppSettings.Keys.searchDefaultScope.name) ?? false
    }

    func canImportFinderFavorites() async -> Bool {
        guard let probe = coordinator?.services.finderFavoritesAvailable else { return true }
        return await probe()
    }

    func launchLocationIssue() async -> LaunchLocationIssue? {
        await coordinator?.services.settingsSystem.launchLocationIssue()
    }
}
