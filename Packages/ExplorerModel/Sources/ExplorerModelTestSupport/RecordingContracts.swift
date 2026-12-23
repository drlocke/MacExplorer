import CoreGraphics
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerPreview
import Foundation

// Recording test doubles of every UI contract (test-support API; ExplorerCommands and the UI
// packages' tests use them too). Each records its calls in order and answers with scriptable
// responses.

/// One call of ``DialogPresenting``.
public enum DialogCall {
    case resolveConflicts([FileConflict], anchor: DialogAnchor)
    case recover(OperationFailure, anchor: DialogAnchor)
    case answer(OperationQuestion, anchor: DialogAnchor)
    case confirmDelete(DeleteConfirmation, anchor: DialogAnchor)
    case showFileOperations
    case confirmExtensionChange(ExtensionChangeRequest)
    case confirmLeadingDot(LeadingDotRequest)
    case resolveRenameConflict(RenameConflictRequest)
    case bulkRename(BulkRenameRequest)
    case showLocationUnavailable(LocationUnavailableRequest, anchor: DialogAnchor)
    case showAccessDenied(AccessDeniedRequest)
    case confirmDropBox(DropBoxWarningRequest)
    case showBrokenAlias(BrokenAliasRequest)
    case confirmConnect(server: String, itemName: String)
    case confirmOpeningMany(count: Int)
    case chooseApplication(ChooseApplicationRequest)
    case goToFolder(GoToFolderRequest)
    case showUndoProblem(UndoProblemRequest)
    case confirmMetadataRead(MetadataReadConfirmation)
    case chooseDetails(ChooseDetailsRequest)
    case customizeCommandBar
    case showProperties(PropertiesRequest)
    case createArchive(CreateArchiveRequest)
    case extractArchive(ExtractArchiveRequest)
    case chooseFolder(FolderPickerRequest)
    case newFromTemplate(NewFromTemplateRequest)
    case saveSearch(SaveSearchRequest)
    case newAlias(NewAliasRequest)
    case connectToServer(ConnectToServerRequest)
    case addNetworkLocation
    case showSettings(SettingsTab?)
    case showShortcutDiagnostics
    case showOnboarding(OnboardingRequest)
    case showAbout
    case showAlert(AlertRequest)
    case showCantFind(AddressResolution.NotFound)
    case hideFileOperations
    case chooseFolders(FolderPickerRequest)
    case chooseNetworkDrivesToDisconnect(DisconnectNetworkDrivesRequest)
    case showClipboard
    case showAutomaticRules(folder: URL?)
    case askArchivePassword(ArchivePasswordRequest)
    case confirmComparisonCopy(ComparisonCopyRequest)
    case editServer(ServerEditorRequest)
    case chooseSSHHosts(SSHImportRequest)

    /// A short name of the call ("confirmDelete", "showAlert" …) for assertions.
    public var name: String {
        switch self {
        case .resolveConflicts: "resolveConflicts"
        case .recover: "recover"
        case .answer: "answer"
        case .confirmDelete: "confirmDelete"
        case .showFileOperations: "showFileOperations"
        case .confirmExtensionChange: "confirmExtensionChange"
        case .confirmLeadingDot: "confirmLeadingDot"
        case .resolveRenameConflict: "resolveRenameConflict"
        case .bulkRename: "bulkRename"
        case .showLocationUnavailable: "showLocationUnavailable"
        case .showAccessDenied: "showAccessDenied"
        case .confirmDropBox: "confirmDropBox"
        case .showBrokenAlias: "showBrokenAlias"
        case .confirmConnect: "confirmConnect"
        case .confirmOpeningMany: "confirmOpeningMany"
        case .chooseApplication: "chooseApplication"
        case .goToFolder: "goToFolder"
        case .showUndoProblem: "showUndoProblem"
        case .confirmMetadataRead: "confirmMetadataRead"
        case .chooseDetails: "chooseDetails"
        case .customizeCommandBar: "customizeCommandBar"
        case .showProperties: "showProperties"
        case .createArchive: "createArchive"
        case .extractArchive: "extractArchive"
        case .chooseFolder: "chooseFolder"
        case .newFromTemplate: "newFromTemplate"
        case .saveSearch: "saveSearch"
        case .newAlias: "newAlias"
        case .connectToServer: "connectToServer"
        case .addNetworkLocation: "addNetworkLocation"
        case .showSettings: "showSettings"
        case .showShortcutDiagnostics: "showShortcutDiagnostics"
        case .showOnboarding: "showOnboarding"
        case .showAbout: "showAbout"
        case .showAlert: "showAlert"
        case .showCantFind: "showCantFind"
        case .hideFileOperations: "hideFileOperations"
        case .chooseFolders: "chooseFolders"
        case .chooseNetworkDrivesToDisconnect: "chooseNetworkDrivesToDisconnect"
        case .showClipboard: "showClipboard"
        case .showAutomaticRules: "showAutomaticRules"
        case .askArchivePassword: "askArchivePassword"
        case .confirmComparisonCopy: "confirmComparisonCopy"
        case .editServer: "editServer"
        case .chooseSSHHosts: "chooseSSHHosts"
        }
    }
}

/// A ``DialogPresenting`` that records every call and answers with the scripted responses (the
/// defaults are the safe, non-destructive answers: skip, cancel, OK).
public final class RecordingDialogPresenter: DialogPresenting {
    /// Every call in order.
    public private(set) var calls: [DialogCall] {
        get { storedCalls }
        set {
            let added = newValue.count > storedCalls.count ? Array(newValue[storedCalls.count...]) : []
            storedCalls = newValue
            for call in added { onCall?(call) }
        }
    }
    private var storedCalls: [DialogCall] = []
    /// Called with every call before it is answered (tests change the world or the answers).
    public var onCall: ((DialogCall) -> Void)?

    /// Answers "Replace or Skip Files" (default: skip every conflict).
    public var conflictAnswer: ([FileConflict]) -> ConflictAnswer = { ConflictAnswer(resolutions: Array(repeating: .skip, count: $0.count)) }
    /// Answers error sheets (default: skip).
    public var recoveryDecision: (OperationFailure) -> ErrorRecoveryDecision = { _ in ErrorRecoveryDecision(.skip) }
    /// Answers job questions (default: the question's safe choice).
    public var questionAnswer: (OperationQuestion) -> OperationAnswer = { OperationAnswer($0.safeChoice) }
    /// Answers delete confirmations (default: confirmed).
    public var deleteResponse = DeleteConfirmationResponse(confirmed: true)
    /// Answers the extension warning.
    public var extensionChoice = ExtensionChangeChoice.useNew
    /// Answers the dot-name question.
    public var leadingDotConfirmed = true
    /// Answers rename conflicts.
    public var renameConflictChoice = RenameConflictChoice.cancel
    /// Answers the batch rename sheet.
    public var bulkRenameResult: BulkRenameResult?
    /// Answers "Location is not available".
    public var locationUnavailableChoice = LocationUnavailableChoice.ok
    /// Answers the drop-box warning.
    public var dropBoxConfirmed = true
    /// Answers the broken-alias alert.
    public var brokenAliasChoice = BrokenAliasChoice.ok
    /// Answers "Connect to …?".
    public var connectConfirmed = true
    /// Answers the "open many items" confirmation.
    public var openManyConfirmed = true
    /// Answers Choose Application.
    public var chooseApplicationResult: ChooseApplicationResult?
    /// Answers Go to Folder.
    public var goToFolderText: String?
    /// Answers undo problems.
    public var undoProblemChoice = UndoProblemChoice.keep
    /// Answers the metadata read confirmation.
    public var metadataReadConfirmed = true
    /// Answers Choose Details.
    public var chooseDetailsResult: [ColumnSetting]?
    /// Answers Create Archive.
    public var createArchiveResult: CreateArchiveResult?
    /// Answers Extract All.
    public var extractArchiveResult: ExtractArchiveResult?
    /// Answers folder pickers.
    public var chosenFolder: URL?
    /// Answers the template sheet.
    public var newFromTemplateResult: NewFromTemplateResult?
    /// Answers Save Search.
    public var saveSearchResult: SaveSearchResult?
    /// Answers the New Alias wizard (default: cancelled).
    public var newAliasResult: NewAliasResult?
    /// Answers Connect to Server.
    public var connectToServerResult: ConnectToServerResult?
    /// The answer to ``editServer(_:anchor:)``: what the user makes of the request.
    public var editServerAnswer: ((ServerEditorRequest) -> ServerEditorResult?)?
    /// The answer to ``chooseSSHHosts(_:anchor:)``.
    public var sshHostsAnswer: ((SSHImportRequest) -> SSHImportResult?)?
    /// Answers Add a Network Location.
    public var addNetworkLocationResult: AddNetworkLocationResult?
    /// Answers the onboarding.
    public var onboardingResult = OnboardingResult(completedSteps: [])
    /// Answers generic alerts (default: the first button).
    public var alertResponse: (AlertRequest) -> AlertResponse = { AlertResponse(buttonID: $0.buttons.first?.id ?? "ok") }
    /// Answers "can't find" (default: OK, not the suggestion).
    public var cantFindGoesToSuggestion = false
    /// Whether the File Operations window counts as shown (``showFileOperations()`` sets it,
    /// ``hideFileOperations()`` clears it).
    public var isFileOperationsShown = false
    /// Answers the multiple-folder picker (default: ``chosenFolder`` as a one-element list).
    public var chosenFolders: [URL]?
    /// Answers Disconnect Network Drive… (default: the drives that start checked).
    public var networkDrivesToDisconnect: (DisconnectNetworkDrivesRequest) -> [String]? = { request in
        request.drives.filter(\.isChecked).map(\.id)
    }
    /// The item URLs passed with every delete confirmation, in call order (empty through the
    /// older ``confirmDelete(_:anchor:)``).
    public private(set) var deleteConfirmationItems: [[URL]] = []
    /// The verbs of the "open many items" confirmations, in call order.
    public private(set) var openManyVerbs: [OpeningVerb] = []
    /// Whether the presenter offers the clipboard window (default: yes).
    public var canShowClipboard = true
    /// Answers "Password needed" of archives (default: cancelled).
    public var archivePasswordAnswer: (ArchivePasswordRequest) -> ArchivePasswordAnswer? = { _ in nil }

    /// Answers the copy preview of a comparison (default: copy).
    public var comparisonCopyConfirmed = true

    /// A presenter with the default answers.
    public init() {}

    /// The names of the calls in order.
    public var callNames: [String] { calls.map(\.name) }

    /// Forgets the recorded calls.
    public func reset() {
        storedCalls.removeAll()
        deleteConfirmationItems.removeAll()
        openManyVerbs.removeAll()
    }

    public func resolveConflicts(_ conflicts: [FileConflict], job: OperationProgress, anchor: DialogAnchor) async -> ConflictAnswer {
        calls.append(.resolveConflicts(conflicts, anchor: anchor))
        return conflictAnswer(conflicts)
    }

    public func recover(from failure: OperationFailure, job: OperationProgress, anchor: DialogAnchor) async -> ErrorRecoveryDecision {
        calls.append(.recover(failure, anchor: anchor))
        return recoveryDecision(failure)
    }

    public func answer(_ question: OperationQuestion, job: OperationProgress, anchor: DialogAnchor) async -> OperationAnswer {
        calls.append(.answer(question, anchor: anchor))
        return questionAnswer(question)
    }

    public func confirmDelete(_ confirmation: DeleteConfirmation, anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        deleteConfirmationItems.append([])
        calls.append(.confirmDelete(confirmation, anchor: anchor))
        return deleteResponse
    }

    public func confirmDelete(_ confirmation: DeleteConfirmation, items: [URL], anchor: DialogAnchor) async -> DeleteConfirmationResponse {
        deleteConfirmationItems.append(items)
        calls.append(.confirmDelete(confirmation, anchor: anchor))
        return deleteResponse
    }

    public func showFileOperations() {
        isFileOperationsShown = true
        calls.append(.showFileOperations)
    }

    public func hideFileOperations() {
        isFileOperationsShown = false
        calls.append(.hideFileOperations)
    }

    public func showClipboard() { calls.append(.showClipboard) }
    public func showAutomaticRules(newRuleFor folder: URL?) { calls.append(.showAutomaticRules(folder: folder)) }

    public func confirmExtensionChange(_ request: ExtensionChangeRequest, anchor: DialogAnchor) async -> ExtensionChangeChoice {
        calls.append(.confirmExtensionChange(request))
        return extensionChoice
    }

    public func confirmLeadingDot(_ request: LeadingDotRequest, anchor: DialogAnchor) async -> Bool {
        calls.append(.confirmLeadingDot(request))
        return leadingDotConfirmed
    }

    public func resolveRenameConflict(_ request: RenameConflictRequest, anchor: DialogAnchor) async -> RenameConflictChoice {
        calls.append(.resolveRenameConflict(request))
        return renameConflictChoice
    }

    public func bulkRename(_ request: BulkRenameRequest, anchor: DialogAnchor) async -> BulkRenameResult? {
        calls.append(.bulkRename(request))
        return bulkRenameResult
    }

    public func showLocationUnavailable(_ request: LocationUnavailableRequest, anchor: DialogAnchor) async -> LocationUnavailableChoice {
        calls.append(.showLocationUnavailable(request, anchor: anchor))
        return locationUnavailableChoice
    }

    public func showAccessDenied(_ request: AccessDeniedRequest, anchor: DialogAnchor) async {
        calls.append(.showAccessDenied(request))
    }

    public func confirmDropBox(_ request: DropBoxWarningRequest, anchor: DialogAnchor) async -> Bool {
        calls.append(.confirmDropBox(request))
        return dropBoxConfirmed
    }

    public func showBrokenAlias(_ request: BrokenAliasRequest, anchor: DialogAnchor) async -> BrokenAliasChoice {
        calls.append(.showBrokenAlias(request))
        return brokenAliasChoice
    }

    public func confirmConnect(server: String, itemName: String, anchor: DialogAnchor) async -> Bool {
        calls.append(.confirmConnect(server: server, itemName: itemName))
        return connectConfirmed
    }

    public func confirmOpeningMany(count: Int, anchor: DialogAnchor) async -> Bool {
        openManyVerbs.append(.open)
        calls.append(.confirmOpeningMany(count: count))
        return openManyConfirmed
    }

    public func confirmOpeningMany(count: Int, verb: OpeningVerb, anchor: DialogAnchor) async -> Bool {
        openManyVerbs.append(verb)
        calls.append(.confirmOpeningMany(count: count))
        return openManyConfirmed
    }

    public func showCantFind(_ notFound: AddressResolution.NotFound, anchor: DialogAnchor) async -> Bool {
        calls.append(.showCantFind(notFound))
        return cantFindGoesToSuggestion && notFound.suggestion != nil
    }

    public func chooseApplication(_ request: ChooseApplicationRequest, anchor: DialogAnchor) async -> ChooseApplicationResult? {
        calls.append(.chooseApplication(request))
        return chooseApplicationResult
    }

    public func goToFolder(_ request: GoToFolderRequest, anchor: DialogAnchor) async -> String? {
        calls.append(.goToFolder(request))
        return goToFolderText
    }

    public func showUndoProblem(_ request: UndoProblemRequest, anchor: DialogAnchor) async -> UndoProblemChoice {
        calls.append(.showUndoProblem(request))
        return undoProblemChoice
    }

    public func confirmMetadataRead(_ request: MetadataReadConfirmation, anchor: DialogAnchor) async -> Bool {
        calls.append(.confirmMetadataRead(request))
        return metadataReadConfirmed
    }

    public func chooseDetails(_ request: ChooseDetailsRequest, anchor: DialogAnchor) async -> [ColumnSetting]? {
        calls.append(.chooseDetails(request))
        return chooseDetailsResult
    }

    public func customizeCommandBar(anchor: DialogAnchor) { calls.append(.customizeCommandBar) }

    public func showProperties(_ request: PropertiesRequest) { calls.append(.showProperties(request)) }

    public func createArchive(_ request: CreateArchiveRequest, anchor: DialogAnchor) async -> CreateArchiveResult? {
        calls.append(.createArchive(request))
        return createArchiveResult
    }

    public func extractArchive(_ request: ExtractArchiveRequest, anchor: DialogAnchor) async -> ExtractArchiveResult? {
        calls.append(.extractArchive(request))
        return extractArchiveResult
    }

    public func chooseFolder(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> URL? {
        calls.append(.chooseFolder(request))
        return chosenFolder
    }

    public func chooseFolders(_ request: FolderPickerRequest, anchor: DialogAnchor) async -> [URL]? {
        calls.append(.chooseFolders(request))
        return chosenFolders ?? chosenFolder.map { [$0] }
    }

    public func chooseNetworkDrivesToDisconnect(_ request: DisconnectNetworkDrivesRequest, anchor: DialogAnchor) async -> [String]? {
        calls.append(.chooseNetworkDrivesToDisconnect(request))
        return networkDrivesToDisconnect(request)
    }

    public func askArchivePassword(_ request: ArchivePasswordRequest, anchor: DialogAnchor) async -> ArchivePasswordAnswer? {
        calls.append(.askArchivePassword(request))
        return archivePasswordAnswer(request)
    }

    public func confirmComparisonCopy(_ request: ComparisonCopyRequest, anchor: DialogAnchor) async -> Bool {
        calls.append(.confirmComparisonCopy(request))
        return comparisonCopyConfirmed
    }

    public func newFromTemplate(_ request: NewFromTemplateRequest, anchor: DialogAnchor) async -> NewFromTemplateResult? {
        calls.append(.newFromTemplate(request))
        return newFromTemplateResult
    }

    public func saveSearch(_ request: SaveSearchRequest, anchor: DialogAnchor) async -> SaveSearchResult? {
        calls.append(.saveSearch(request))
        return saveSearchResult
    }

    public func newAlias(_ request: NewAliasRequest, anchor: DialogAnchor) async -> NewAliasResult? {
        calls.append(.newAlias(request))
        return newAliasResult
    }

    public func connectToServer(_ request: ConnectToServerRequest, anchor: DialogAnchor) async -> ConnectToServerResult? {
        calls.append(.connectToServer(request))
        return connectToServerResult
    }

    public func editServer(_ request: ServerEditorRequest, anchor: DialogAnchor) async -> ServerEditorResult? {
        calls.append(.editServer(request))
        return editServerAnswer?(request)
    }

    public func chooseSSHHosts(_ request: SSHImportRequest, anchor: DialogAnchor) async -> SSHImportResult? {
        calls.append(.chooseSSHHosts(request))
        return sshHostsAnswer?(request)
    }

    public func addNetworkLocation(anchor: DialogAnchor) async -> AddNetworkLocationResult? {
        calls.append(.addNetworkLocation)
        return addNetworkLocationResult
    }

    public func showSettings(tab: SettingsTab?) { calls.append(.showSettings(tab)) }

    /// The sections of ``showSettings(tab:section:)`` calls in order (`nil` = no section); each
    /// call also records ``Call/showSettings(_:)``.
    public private(set) var settingsSections: [String?] = []

    public func showSettings(tab: SettingsTab?, section: String?) {
        settingsSections.append(section)
        calls.append(.showSettings(tab))
    }

    /// The settings ``settingsDestinations()`` returns.
    public var destinations: [SettingsDestination] = []
    /// The settings that were shown (``showSettings(_:)``).
    public private(set) var shownDestinations: [SettingsDestination] = []

    public func settingsDestinations() -> [SettingsDestination] { destinations }

    public func showSettings(_ destination: SettingsDestination) { shownDestinations.append(destination) }

    public func showShortcutDiagnostics() { calls.append(.showShortcutDiagnostics) }

    public func showOnboarding(_ request: OnboardingRequest) async -> OnboardingResult {
        calls.append(.showOnboarding(request))
        return onboardingResult
    }

    public func showAbout() { calls.append(.showAbout) }

    public func showAlert(_ request: AlertRequest, anchor: DialogAnchor) async -> AlertResponse {
        calls.append(.showAlert(request))
        return alertResponse(request)
    }
}

/// A ``BrowserViewControlling`` that records calls.
public final class RecordingBrowserViewController: BrowserViewControlling {
    /// The calls in order ("beginRename", "endRename", "reveal", "focusItemList", "sizeColumnsToFit",
    /// "restore", "zoom", "showContextMenu", "invalidateAppearance", and the column, group, icon-size
    /// and expansion commands by their method names).
    public private(set) var calls: [String] = []
    /// The items passed to `reveal` calls, in order.
    public private(set) var revealed: [(items: [ItemID], selects: Bool, position: ScrollPosition)] = []
    /// The view states restored.
    public private(set) var restoredStates: [NavigationHistory.ViewState] = []
    /// The items whose appearance was invalidated.
    public private(set) var invalidatedItems: Set<ItemID> = []
    /// The item of the last rename.
    public private(set) var renamedItem: ItemID?
    /// The zoom steps.
    public private(set) var zooms: [ZoomDirection] = []
    /// The column commands in order ("sizeColumnToFit:name", "toggleColumn:size", "moveColumn:size:-1",
    /// "resetColumns", "showFilter:type").
    public private(set) var columnCommands: [String] = []
    /// The group commands in order ("collapseAll", "expandAll", "toggleFocusedGroup").
    public private(set) var groupCommands: [String] = []
    /// The expand and collapse requests (items, recursively, expand = `true`).
    public private(set) var expansions: [(items: [ItemID], recursively: Bool, expands: Bool)] = []
    /// The icon sizes set through ``setIconSize(_:)``.
    public private(set) var iconSizes: [Double] = []
    /// Whether ``canZoom(_:)`` allows each direction (default: all).
    public var zoomableDirections: Set<ZoomDirection> = [.zoomIn, .zoomOut, .actualSize]
    public var visibleItemIDs: [ItemID] = []
    public var scrollAnchor: NavigationHistory.ScrollAnchor?
    public private(set) var iconSize: Double = 48
    /// The text of the open rename editor (tests type into it).
    public var pendingRenameText: String?

    /// A recorder.
    public init() {}

    public func beginRename(of item: ItemID) {
        calls.append("beginRename")
        renamedItem = item
    }

    public func endRename() { calls.append("endRename") }

    public func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {
        calls.append("reveal")
        revealed.append((items, selects, position))
    }

    public func focusItemList() { calls.append("focusItemList") }
    public func sizeColumnsToFit() { calls.append("sizeColumnsToFit") }

    public func restore(_ state: NavigationHistory.ViewState) {
        calls.append("restore")
        restoredStates.append(state)
    }

    public func zoom(_ direction: ZoomDirection) {
        calls.append("zoom")
        zooms.append(direction)
    }

    public func showContextMenuForFocusedItem() { calls.append("showContextMenu") }

    public func invalidateAppearance(of items: Set<ItemID>) {
        calls.append("invalidateAppearance")
        invalidatedItems.formUnion(items)
    }

    public func sizeColumnToFit(_ key: PropertyKey?) {
        calls.append("sizeColumnToFit")
        columnCommands.append("sizeColumnToFit:" + (key?.rawValue ?? "sort"))
    }

    public func toggleColumn(_ key: PropertyKey) {
        calls.append("toggleColumn")
        columnCommands.append("toggleColumn:" + key.rawValue)
    }

    public func moveColumn(_ key: PropertyKey, by offset: Int) -> Bool {
        calls.append("moveColumn")
        columnCommands.append("moveColumn:\(key.rawValue):\(offset)")
        return true
    }

    public func resetColumnsToDefault() {
        calls.append("resetColumnsToDefault")
        columnCommands.append("resetColumns")
    }

    public func showFilter(for key: PropertyKey) {
        calls.append("showFilter")
        columnCommands.append("showFilter:" + key.rawValue)
    }

    public func setAllGroupsCollapsed(_ collapsed: Bool) {
        calls.append("setAllGroupsCollapsed")
        groupCommands.append(collapsed ? "collapseAll" : "expandAll")
    }

    public func toggleFocusedGroup() {
        calls.append("toggleFocusedGroup")
        groupCommands.append("toggleFocusedGroup")
    }

    public func canZoom(_ direction: ZoomDirection) -> Bool { zoomableDirections.contains(direction) }

    public func setIconSize(_ size: Double) {
        calls.append("setIconSize")
        iconSizes.append(size)
        iconSize = size
    }

    public func expand(_ items: [ItemID], recursively: Bool) {
        calls.append("expand")
        expansions.append((items, recursively, true))
    }

    public func collapse(_ items: [ItemID], recursively: Bool) {
        calls.append("collapse")
        expansions.append((items, recursively, false))
    }
}

/// A ``ChromeControlling`` that records calls.
public final class RecordingChromeController: ChromeControlling {
    /// The calls in order ("focusAddressBar", "focusSearchField", "showHistoryMenu", "moveFocus",
    /// "focus", "revealTab", "showTabContextMenu", "showTabOverflowMenu", "showAddressHistory",
    /// "showContextMenuForFocusedElement", "revealInNavigationPane", "renameSelectedNavigationNode",
    /// "beginRenamingWorkspace", "toggleCommandFinder").
    public private(set) var calls: [String] = []
    /// The address bar focus requests (editing, text).
    public private(set) var addressBarRequests: [(editing: Bool, text: String?)] = []
    /// The search field requests.
    public private(set) var searchQueries: [String?] = []
    /// The revealed tabs.
    public private(set) var revealedTabs: [UUID] = []
    /// The locations revealed in the navigation pane (location, expands target, focuses).
    public private(set) var revealedInNavigationPane: [(location: Location, expandsTarget: Bool, focuses: Bool)] = []
    /// Whether the focused chrome element has a context menu (``showContextMenuForFocusedElement()``).
    public var focusedElementHasContextMenu = true
    /// Whether the navigation pane shows the revealed locations (``revealInNavigationPane(_:expandsTarget:focuses:)``).
    public var navigationPaneRevealsLocations = true
    /// Whether a navigation-pane node can be renamed (``renameSelectedNavigationNode()``).
    public var canRenameSelectedNavigationNode = true
    /// Whether the navigation pane shows the workspaces (``beginRenamingWorkspace(_:)``).
    public var showsWorkspaceRows = true
    /// The workspaces whose rows started a rename.
    public private(set) var renamedWorkspaces: [UUID] = []
    /// The servers and groups whose rows started a rename.
    public private(set) var renamedServerEntries: [ServerTarget] = []
    /// The area that has the focus.
    public var focusedArea: ChromeArea? = .content
    /// The areas F6 cycles through (visible areas).
    public var visibleAreas: [ChromeArea] = ChromeArea.allCases

    /// A recorder.
    public init() {}

    public func focusAddressBar(editing: Bool, text: String?) {
        calls.append("focusAddressBar")
        addressBarRequests.append((editing, text))
        focusedArea = .navigationBar
    }

    public func focusSearchField(query: String?) {
        calls.append("focusSearchField")
        searchQueries.append(query)
        focusedArea = .navigationBar
    }

    public func showHistoryMenu(_ direction: HistoryDirection) { calls.append("showHistoryMenu") }

    public func moveFocus(forward: Bool) {
        calls.append("moveFocus")
        guard !visibleAreas.isEmpty else { return }
        let index = focusedArea.flatMap { visibleAreas.firstIndex(of: $0) } ?? 0
        let next = (index + (forward ? 1 : visibleAreas.count - 1)) % visibleAreas.count
        focusedArea = visibleAreas[next]
    }

    public func focus(_ area: ChromeArea) {
        calls.append("focus")
        focusedArea = area
    }

    public func revealTab(_ tabID: UUID) {
        calls.append("revealTab")
        revealedTabs.append(tabID)
    }

    public func showTabContextMenu(for tabID: UUID) { calls.append("showTabContextMenu") }
    public func showTabOverflowMenu() { calls.append("showTabOverflowMenu") }

    public func showAddressHistory() {
        calls.append("showAddressHistory")
        focusedArea = .navigationBar
    }

    public func showContextMenuForFocusedElement() -> Bool {
        calls.append("showContextMenuForFocusedElement")
        return focusedElementHasContextMenu && focusedArea != .content
    }

    public func revealInNavigationPane(_ location: Location, expandsTarget: Bool, focuses: Bool) async -> Bool {
        calls.append("revealInNavigationPane")
        revealedInNavigationPane.append((location, expandsTarget, focuses))
        guard navigationPaneRevealsLocations else { return false }
        if focuses { focusedArea = .navigationPane }
        return true
    }

    public func renameSelectedNavigationNode() -> Bool {
        calls.append("renameSelectedNavigationNode")
        return canRenameSelectedNavigationNode && focusedArea == .navigationPane
    }

    public func beginRenamingServerEntry(_ target: ServerTarget) -> Bool {
        calls.append("beginRenamingServerEntry")
        renamedServerEntries.append(target)
        return true
    }

    public func beginRenamingWorkspace(_ id: UUID) -> Bool {
        calls.append("beginRenamingWorkspace")
        guard showsWorkspaceRows else { return false }
        renamedWorkspaces.append(id)
        return true
    }

    /// The texts Find Command or Folder… was shown with (``toggleCommandFinder(text:)``).
    public private(set) var commandFinderTexts: [String] = []

    public func toggleCommandFinder(text: String) {
        calls.append("toggleCommandFinder")
        commandFinderTexts.append(text)
    }
}

/// A ``PreviewControlling`` that records calls.
public final class RecordingPreviewController: PreviewControlling {
    /// The calls in order ("toggle", "open", "close", "selectionDidChange", "refreshPreviewPane").
    public private(set) var calls: [String] = []
    /// The snapshots passed.
    public private(set) var snapshots: [QuickLookSnapshot] = []
    public private(set) var isQuickLookVisible = false

    /// A recorder.
    public init() {}

    public func toggleQuickLook(_ snapshot: QuickLookSnapshot) {
        calls.append("toggle")
        snapshots.append(snapshot)
        isQuickLookVisible.toggle()
    }

    public func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool) {
        calls.append("open")
        snapshots.append(snapshot)
        isQuickLookVisible = true
    }

    public func closeQuickLook() {
        calls.append("close")
        isQuickLookVisible = false
    }

    public func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot) {
        calls.append("selectionDidChange")
        snapshots.append(snapshot)
    }

    public func refreshPreviewPane() { calls.append("refreshPreviewPane") }
}

/// A ``NotificationPresenting`` that records posts.
public final class RecordingNotificationPresenter: NotificationPresenting {
    /// The posted notifications.
    public private(set) var posted: [UserNotificationRequest] = []
    public var isAuthorized: Bool?

    /// A recorder; authorization is asked on the first post.
    public init(isAuthorized: Bool? = nil) {
        self.isAuthorized = isAuthorized
    }

    public func post(_ notification: UserNotificationRequest) async {
        if isAuthorized == nil { isAuthorized = true }
        guard isAuthorized == true else { return }
        posted.append(notification)
    }
}

/// A ``SharingPresenting`` that records share requests.
public final class RecordingSharingPresenter: SharingPresenting {
    /// The share requests (items, service name, anchor).
    public private(set) var shares: [(items: [URL], service: String?, anchor: SharingAnchor)] = []

    /// A recorder.
    public init() {}

    public func share(_ items: [URL], anchor: SharingAnchor) {
        shares.append((items, nil, anchor))
    }

    public func share(_ items: [URL], serviceName: String, anchor: SharingAnchor) {
        shares.append((items, serviceName, anchor))
    }
}
