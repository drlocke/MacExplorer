import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The contract additions of wave 4 round 3: dialog requests (OPS-076, CMD-196, NAV-052,
/// DEV-048, OPS-041, CMD-502, SRCH-013, PANE-147), view contracts (VIEW-011, VIEW-025,
/// VIEWS-G231, CMD-336, NAV-060, PANE-021, PANE-025), non-file undo steps (VIEW-074, VIEW-075,
/// VIEWS-G249, PANE-043) and the new operation intents (OPS-104, OPS-032).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct ContractAdditionsTests {
    // MARK: Dialogs

    @Test func deleteConfirmationsCarryTheirItems() async throws {
        let fixture = try await ModelFixture.make()
        let items = fixture.files(["a.txt"], in: "Documents")
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        _ = await fixture.app.operations.deletePermanently(items.map(\.url))
        #expect(fixture.dialogs.deleteConfirmationItems == [items.map(\.url)], "one file's icon, type, size and date can be shown (OPS-076)")
    }

    /// DEV-125: Choose Details carries the location facts that offer the Git and cloud columns.
    @Test func chooseDetailsCarriesTheLocationContext() {
        let folder = Location.folder(URL(filePath: "/Users/alex/Projects", directoryHint: .isDirectory))
        let plain = ChooseDetailsRequest(location: folder, columns: [])
        #expect(plain.locationContext == PropertyCatalog.LocationContext())
        let git = ChooseDetailsRequest(location: folder, columns: [], locationContext: PropertyCatalog.LocationContext(isInsideGitRepository: true))
        #expect(git.locationContext.isInsideGitRepository && !git.locationContext.isCloudFolder)
        #expect(git != plain)
        #expect(PropertyCatalog.scope(for: folder, context: git.locationContext) != PropertyCatalog.scope(for: folder, context: plain.locationContext))
    }

    @Test func openingManyItemsNamesTheVerb() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.filesConfirmOpeningMoreThan.name: .int(2)])
        let items = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        fixture.dialogs.openManyConfirmed = false
        let window = try await fixture.openWindow(at: "Documents")
        await fixture.app.openIntents.open(items, in: window.activeTab)
        #expect(fixture.dialogs.openManyVerbs == [.open])
        #expect(OpeningVerb.allCases == [.open, .print, .edit])
    }

    @Test func theCantFindFallbackOffersTheSuggestion() throws {
        let suggestion = AddressResolution.NotFound.Suggestion(displayName: "Documents", target: .home, url: URL(filePath: "/Users/alex/Documents"))
        LocalizationOverride.withLanguage("en") {
            let alert = DialogFallbacks.cantFind(AddressResolution.NotFound(input: "Documnets", suggestion: suggestion))
            #expect(alert.message == "MacExplorer can’t find “Documnets”.")
            #expect(alert.informativeText == "Check the spelling and try again.")
            #expect(alert.buttons.map(\.title) == ["OK", "Go to “Documents”"])
            #expect(alert.buttons.last?.id == DialogFallbacks.goToButtonID)
            #expect(alert.playsAlertSound)
            #expect(DialogFallbacks.cantFind(AddressResolution.NotFound(input: "x")).buttons.count == 1)
        }
        LocalizationOverride.withLanguage("de") {
            let alert = DialogFallbacks.cantFind(AddressResolution.NotFound(input: "Dokumnte", suggestion: suggestion))
            #expect(alert.message == "MacExplorer kann „Dokumnte“ nicht finden.")
            #expect(alert.buttons.last?.title == "Zu „Documents“ wechseln")
        }
    }

    @Test func disconnectingNetworkDrivesListsThem() {
        let drives = DisconnectNetworkDrivesRequest(drives: [
            .init(id: "/Volumes/Projects", title: "Projects on nas", url: URL(string: "smb://nas/Projects"), isMounted: true, isMapping: true),
            .init(id: "mapping-2", title: "Media on nas", isMounted: false, isMapping: true, isChecked: false),
        ])
        LocalizationOverride.withLanguage("en") {
            #expect(drives.question == "Disconnect 2 network drives?")
            let alert = DialogFallbacks.disconnectDrives(drives)
            #expect(alert.informativeText == "• Projects on nas\n• Media on nas")
            #expect(alert.buttons.first?.id == DialogFallbacks.disconnectButtonID)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DisconnectNetworkDrivesRequest(drives: [drives.drives[0]]).question == "1 Netzlaufwerk trennen?")
        }
    }

    @Test func theRecordingPresenterAnswersTheNewRequests() async {
        let dialogs = RecordingDialogPresenter()
        let notFound = AddressResolution.NotFound(input: "x")
        #expect(await !dialogs.showCantFind(notFound, anchor: .application))
        dialogs.showFileOperations()
        #expect(dialogs.isFileOperationsShown)
        dialogs.hideFileOperations()
        #expect(!dialogs.isFileOperationsShown)
        #expect(dialogs.canShowClipboard)
        dialogs.showClipboard()
        let folders = [URL(filePath: "/data/A", directoryHint: .isDirectory), URL(filePath: "/data/B", directoryHint: .isDirectory)]
        dialogs.chosenFolders = folders
        let picked = await dialogs.chooseFolders(FolderPickerRequest(purpose: .moveTo, allowsMultipleSelection: true), anchor: .application)
        #expect(picked == folders)
        let request = DisconnectNetworkDrivesRequest(drives: [
            .init(id: "a", title: "A", isMounted: true, isMapping: false),
            .init(id: "b", title: "B", isMounted: true, isMapping: false, isChecked: false),
        ])
        #expect(await dialogs.chooseNetworkDrivesToDisconnect(request, anchor: .application) == ["a"])
        #expect(dialogs.callNames == ["showCantFind", "showFileOperations", "hideFileOperations", "showClipboard", "chooseFolders",
                                      "chooseNetworkDrivesToDisconnect"])
        dialogs.reset()
        #expect(dialogs.deleteConfirmationItems.isEmpty && dialogs.openManyVerbs.isEmpty)
    }

    // MARK: OPS-102

    /// File ▸ New ▸ Alias… asks the presenter's wizard for the target and its name.
    @Test func theNewAliasWizardIsAPresenterContract() async {
        let folder = URL(filePath: "/data/Projects", directoryHint: .isDirectory)
        let dialogs = RecordingDialogPresenter()
        #expect(await dialogs.newAlias(NewAliasRequest(folder: folder), anchor: .application) == nil, "cancelled by default")
        let target = NewAliasResult(target: .locationFile(URL(string: "smb://nas.local/Media")!), name: "Media on nas")
        dialogs.newAliasResult = target
        #expect(await dialogs.newAlias(NewAliasRequest(folder: folder), anchor: .application) == target)
        #expect(dialogs.callNames == ["newAlias", "newAlias"])
        guard case .newAlias(let request)? = dialogs.calls.last else { return }
        #expect(request.folder == folder)
    }

    @Test func requestsCarryTheNewFields() {
        let picker = FolderPickerRequest(purpose: .moveTo, itemCount: 1, itemName: "a.txt")
        #expect(picker.itemName == "a.txt" && !picker.allowsMultipleSelection)
        let save = SaveSearchResult(url: URL(filePath: "/data/S.savedSearch"), addsToQuickAccess: true, tags: ["Red"])
        #expect(save.tags == ["Red"])
        #expect(SaveSearchResult(url: URL(filePath: "/data/S.savedSearch"), addsToQuickAccess: false).tags.isEmpty)
        let tools = PropertiesRequest(volume: URL(filePath: "/Volumes/Stick", directoryHint: .isDirectory), volumeTab: .tools)
        #expect(tools.tab == .volume && tools.volumeTab == .tools, "older presenters fall back to the Volume tab")
        #expect(PropertiesRequest(items: []).volumeTab == nil)
        #expect(PropertiesRequest.VolumeTab.allCases == [.tools, .hardware])
    }

    // MARK: View contracts

    /// A browser view that implements only the required members.
    private final class MinimalBrowserView: BrowserViewControlling {
        func beginRename(of item: ItemID) {}
        func endRename() {}
        func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {}
        func focusItemList() {}
        func sizeColumnsToFit() {}
        var visibleItemIDs: [ItemID] = []
        var scrollAnchor: NavigationHistory.ScrollAnchor?
        func restore(_ state: NavigationHistory.ViewState) {}
        func zoom(_ direction: ZoomDirection) {}
        func showContextMenuForFocusedItem() {}
        func invalidateAppearance(of items: Set<ItemID>) {}
    }

    /// A chrome that implements only the required members.
    private final class MinimalChrome: ChromeControlling {
        var addressRequests: [(Bool, String?)] = []
        func focusAddressBar(editing: Bool, text: String?) { addressRequests.append((editing, text)) }
        func focusSearchField(query: String?) {}
        func showHistoryMenu(_ direction: HistoryDirection) {}
        func moveFocus(forward: Bool) {}
        func focus(_ area: ChromeArea) {}
        var focusedArea: ChromeArea?
        func revealTab(_ tabID: UUID) {}
        func showTabContextMenu(for tabID: UUID) {}
        func showTabOverflowMenu() {}
    }

    @Test func viewsWithoutColumnsOrIconsKeepWorking() {
        let view = MinimalBrowserView()
        let key = PropertyKey.name
        view.sizeColumnToFit(key)
        view.toggleColumn(key)
        #expect(!view.moveColumn(key, by: 1))
        view.resetColumnsToDefault()
        view.showFilter(for: key)
        view.setAllGroupsCollapsed(true)
        view.toggleFocusedGroup()
        #expect(!view.canZoom(.zoomIn))
        view.setIconSize(96)
        #expect(view.iconSize == 48)
        view.expand([], recursively: true)
        view.collapse([], recursively: false)
    }

    @Test func theRecordingViewRecordsTheNewCommands() {
        let view = RecordingBrowserViewController()
        let id = ItemID(url: URL(filePath: "/data/A"))
        view.sizeColumnToFit(nil)
        view.toggleColumn(.size)
        #expect(view.moveColumn(.size, by: -1))
        view.resetColumnsToDefault()
        view.showFilter(for: .type)
        view.setAllGroupsCollapsed(true)
        view.setAllGroupsCollapsed(false)
        view.toggleFocusedGroup()
        view.zoomableDirections = [.zoomOut]
        #expect(!view.canZoom(.zoomIn) && view.canZoom(.zoomOut))
        view.setIconSize(128)
        view.expand([id], recursively: true)
        view.collapse([id], recursively: false)
        #expect(view.columnCommands == ["sizeColumnToFit:sort", "toggleColumn:size", "moveColumn:size:-1", "resetColumns", "showFilter:type"])
        #expect(view.groupCommands == ["collapseAll", "expandAll", "toggleFocusedGroup"])
        #expect(view.iconSize == 128 && view.iconSizes == [128])
        #expect(view.expansions.map(\.expands) == [true, false])
        #expect(view.expansions.first?.recursively == true)
    }

    @Test func chromeDefaultsAndTheRecordingChrome() async {
        let minimal = MinimalChrome()
        minimal.showAddressHistory()
        #expect(minimal.addressRequests.count == 1 && minimal.addressRequests[0].0, "without a drop-down, F4 enters edit mode")
        #expect(!minimal.showContextMenuForFocusedElement())
        #expect(await !minimal.revealInNavigationPane(.home, expandsTarget: true, focuses: true))
        #expect(!minimal.renameSelectedNavigationNode())

        let chrome = RecordingChromeController()
        chrome.focusedArea = .content
        #expect(!chrome.showContextMenuForFocusedElement(), "the content shows its own menu")
        chrome.showAddressHistory()
        #expect(chrome.focusedArea == .navigationBar)
        #expect(chrome.showContextMenuForFocusedElement())
        #expect(await chrome.revealInNavigationPane(.home, expandsTarget: false, focuses: true))
        #expect(chrome.focusedArea == .navigationPane)
        #expect(chrome.renameSelectedNavigationNode())
        #expect(chrome.revealedInNavigationPane.first?.location == .home)
    }

    // MARK: Undo steps

    @Test func nonFileStepsUndoAndRedoOncePerAction() async throws {
        let fixture = try await ModelFixture.make()
        var value = 1
        func step(setting newValue: Int) -> ModelUndoStep {
            let previous = value
            value = newValue
            return ModelUndoStep(actionName: "Change") {
                let current = value
                value = previous
                return ModelUndoStep(actionName: "Change") {
                    value = current
                    return nil
                }
            }
        }
        let undo = fixture.app.undo
        undo.register(step(setting: 2))
        #expect(undo.canUndo)
        #expect(undo.undoStack.last?.isFileOperation == false)
        #expect(undo.undoStack.last?.actionName == "Change")
        let outcome = await undo.undo()
        guard case .performed = outcome else {
            Issue.record("expected the step to run, got \(outcome)")
            return
        }
        #expect(value == 1)
        #expect(undo.redoStack.count == 1 && undo.undoStack.isEmpty)
        _ = await undo.redo()
        #expect(value == 2)
        #expect(undo.redoStack.isEmpty)
        undo.register(step(setting: 3))
        undo.register(step(setting: 4))
        _ = await undo.undo()
        #expect(value == 3)
        undo.register(step(setting: 5))
        #expect(undo.redoStack.isEmpty, "a new action clears the redo history")
        undo.removeAll()
        #expect(!undo.canUndo)
    }

    @Test func viewRecordChangesAreUndoable() async throws {
        let fixture = try await ModelFixture.make()
        let store = fixture.app.stores.viewSettings
        var preset = ResolvedViewSettings.fallback.settings.preset
        preset.layout = .tiles
        #expect(!fixture.app.undo.registerViewRecordsChange(ViewSettingsResolver.Records.Snapshot(), actionName: "Apply to Folders"),
                "nothing changed, nothing to undo")
        let snapshot = store.applyToFolders(of: .documents, preset: preset)
        #expect(fixture.app.undo.registerViewRecordsChange(snapshot, actionName: "Apply to Folders"))
        #expect(store.records.templateDefaults.values.contains { $0.layout == .tiles })
        _ = await fixture.app.undo.undo()
        #expect(!store.records.templateDefaults.values.contains { $0.layout == .tiles })
        _ = await fixture.app.undo.redo()
        #expect(store.records.templateDefaults.values.contains { $0.layout == .tiles }, "redo re-applies the change")
    }

    // MARK: Intents

    @Test func hardLinksAndArchiveUpdatesDescribeThemselves() {
        let target = URL(filePath: "/data/a.txt")
        let folder = URL(filePath: "/data/Links", directoryHint: .isDirectory)
        let link = FileOperationIntent.createHardLink(target: target, in: folder, name: nil)
        #expect(link.kind == .createHardLink && link.itemCount == 1 && link.destinationFolder == folder)
        let add = FileOperationIntent.addToArchive(archive: URL(filePath: "/data/A.zip"), items: [target, target], innerFolder: "docs")
        #expect(add.kind == .addToArchive && add.itemCount == 2 && add.destinationFolder?.modelPath == "/data")
    }
}
