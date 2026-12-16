import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// A coordinator over ``DialogFixture`` with recording services and one visible browser window.
@MainActor
final class CoordinatorFixture {
    let base: DialogFixture
    let windowID = UUID()
    let browser = VisibleWindowProbe()
    let presenter = RecordingWindowPresenter()
    let settingsSystem = RecordingSettingsSystemServices()
    let saveSearchPanel = RecordingSaveSearchPanel()
    let chooser = RecordingFolderChooser()
    /// Counts About MacExplorer.
    final class Counter {
        var count = 0
    }
    let about = Counter()
    let coordinator: DialogCoordinator

    private init(base: DialogFixture) {
        self.base = base
        let browser = browser
        let windowID = windowID
        let about = about
        let services = DialogCoordinator.Services(
            host: base.host, browserWindow: { $0 == windowID ? browser : nil }, windowPresenter: presenter,
            propertiesDataSource: FakePropertiesDataSource(), openPanels: RecordingOpenPanels(), folderChooser: chooser,
            saveSearchPanel: saveSearchPanel, settingsSystem: settingsSystem, settingsPanels: RecordingSettingsPanels(),
            hotKeys: RecordingHotKeyProbe(), showAbout: { about.count += 1 }, archiveTools: tools(zstd: false),
            archiveTemporaryRoot: base.temp.url("archives")
        )
        coordinator = DialogCoordinator(app: base.app, environment: base.environment, services: services)
    }

    var aboutShown: Int { about.count }

    static func make(accessibility: AccessibilityEnvironment.Snapshot = .standard) async throws -> CoordinatorFixture {
        CoordinatorFixture(base: try await DialogFixture.make(accessibility: accessibility))
    }

    var host: RecordingDialogHost { base.host }
    var anchor: DialogAnchor { .window(windowID) }
}

/// The DialogCoordinator (DialogPresenting): forwarding and window anchoring (§5.4).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogCoordinatorTests {
    @Test func itIsTheModelsDialogPresenter() async throws {
        let fixture = try await CoordinatorFixture.make()
        fixture.base.app.dialogs = fixture.coordinator
        #expect(fixture.base.app.dialogs === fixture.coordinator)
        #expect(fixture.coordinator.fileOperations.placement === fixture.coordinator.placement)
    }

    @Test func alertsAreSheetsOnTheAnchorWindowAndAppModalWithout() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let request = AlertRequest(message: "Test", buttons: [AlertButton(id: "go", title: "Go", role: .default), .cancel])
        let task = Task { await coordinator.showAlert(request, anchor: fixture.anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        coordinator.confirmations.currentAlert?.choose("go")
        #expect(await task.value.buttonID == "go")
        let appModal = Task { await coordinator.showAlert(request, anchor: .application) }
        let second = try await fixture.base.waitForPresentation()
        #expect(second.placement == .applicationModal)
        coordinator.confirmations.currentAlert?.choose("cancel")
        #expect(await appModal.value.buttonID == "cancel")
    }

    @Test func confirmationsGoToTheConfirmationDialogs() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.confirmOpeningMany(count: 23, anchor: fixture.anchor) }
        _ = try await fixture.base.waitForPresentation()
        let alert = try #require(coordinator.confirmations.currentAlert)
        #expect(alert.content.message.contains("23"))
        alert.choose(alert.content.escapeID ?? "cancel")
        #expect(await task.value == false)
    }

    @Test func theFileOperationsWindowIsShownAndHidden() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        #expect(!coordinator.isFileOperationsShown)
        coordinator.showFileOperations()
        #expect(coordinator.isFileOperationsShown)
        coordinator.hideFileOperations()
        #expect(!coordinator.isFileOperationsShown)
    }

    @Test func theArchiveSheetsAreSheetsOnTheBrowserWindow() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let request = CreateArchiveRequest(items: [URL(filePath: "/Users/alex/a.txt")], destinationFolder: URL(filePath: "/Users/alex"),
                                           suggestedBaseName: "a", lastOptions: .default)
        let task = Task { await coordinator.createArchive(request, anchor: fixture.anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        coordinator.archives.currentCreateSheet?.createButton.performClick(nil)
        #expect(await task.value?.baseName == "a")
        #expect(!coordinator.archives.tools.isAvailable(.zstandard))
    }

    @Test func connectToServerAndNetworkLocations() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.addNetworkLocation(anchor: fixture.anchor) }
        _ = try await fixture.base.waitForPresentation()
        let sheet = try #require(coordinator.network.currentLocationSheet)
        sheet.addressField.stringValue = "https://dav.example.com/"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.addressField))
        sheet.nextPressed(nil)
        sheet.nextPressed(nil)
        #expect(await task.value?.url.host() == "dav.example.com")
    }

    @Test func saveSearchUsesThePanelOnTheBrowserWindow() async throws {
        let fixture = try await CoordinatorFixture.make()
        fixture.saveSearchPanel.answers = [nil]
        let request = SaveSearchRequest(request: SearchRequest(query: "x", scope: .home), suggestedName: "x", suggestedFolder: URL(filePath: "/tmp"))
        #expect(await fixture.coordinator.saveSearch(request, anchor: fixture.anchor) == nil)
        #expect(fixture.saveSearchPanel.requests.count == 1)
    }

    @Test func settingsOpenOnTheRequestedTabAndStayOneWindow() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        coordinator.showSettings(tab: .search)
        let window = try #require(coordinator.settingsWindow)
        #expect(window.isShown)
        #expect(window.selectedTab == .search)
        coordinator.showSettings(tab: .files, section: "files.deleteTrash")
        #expect(coordinator.settingsWindow === window)
        #expect(window.selectedTab == .files)
        #expect(window.model.highlightedSection == "files.deleteTrash")
        coordinator.showSettings(tab: nil)
        #expect(window.selectedTab == .files)
        // Trash Properties opens the same section (DEV-101).
        coordinator.properties.showTrashSettings?()
        #expect(window.model.highlightedSection == "files.deleteTrash")
    }

    @Test func theAppWindowsOpenOnce() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        coordinator.showShortcutDiagnostics()
        let diagnostics = try #require(coordinator.diagnosticsWindow)
        #expect(diagnostics.isShown)
        coordinator.showShortcutDiagnostics()
        #expect(coordinator.diagnosticsWindow === diagnostics)
        coordinator.showAbout()
        #expect(fixture.aboutShown == 1)
        coordinator.customizeCommandBar(anchor: fixture.anchor)
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        coordinator.commandBar.currentSheet?.doneButton.performClick(nil)
    }

    @Test func theOnboardingReturnsTheCompletedSteps() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.showOnboarding(OnboardingRequest(steps: [.welcome, .launchAtLogin])) }
        try await eventuallyOnMain { coordinator.onboardingWindow?.isShown == true }
        let window = try #require(coordinator.onboardingWindow)
        window.continuePressed(nil)
        window.actionPressed(nil)
        try await eventuallyOnMain { fixture.settingsSystem.calls.contains(.setOpenAtLogin(true)) }
        window.continuePressed(nil)
        let result = await task.value
        #expect(result.completedSteps == [.welcome, .launchAtLogin])
        #expect(coordinator.onboardingWindow == nil)
    }

    @Test func propertiesShareTheirChooserAndPicker() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        #expect(coordinator.properties.applicationChooser.placement === coordinator.placement)
        #expect(coordinator.properties.folderPicker.placement === coordinator.placement)
        #expect(coordinator.properties.revealItem != nil)
    }
}

/// The one-question choice sheet (the Attach Files sheet of DEV-141).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ChoiceSheetTests {
    private var content: ChoiceSheetContent {
        ChoiceSheetContent(title: "Attach Files", label: "Picture size:", choices: [
            .init(id: "small", title: "Small: 800 × 600", detail: "Total estimated size: 1 MB"),
            .init(id: "medium", title: "Medium: 1024 × 768", detail: "Total estimated size: 2 MB"),
            .init(id: "original", title: "Original Size"),
        ], selectedID: "medium", confirmTitle: "Attach")
    }

    @Test func thePreselectedChoiceShowsItsDetailAndConfirms() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.choose(content, anchor: fixture.anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        let sheet = try #require(coordinator.currentChoiceSheet)
        #expect(sheet.radioButtons.map(\.state) == [.off, .on, .off])
        #expect(sheet.detailLabel.stringValue == "Total estimated size: 2 MB")
        sheet.radioButtons[2].performClick(nil)
        #expect(sheet.detailLabel.isHidden)
        sheet.confirmButton.performClick(nil)
        #expect(await task.value == "original")
    }

    @Test func cancelReturnsNil() async throws {
        let fixture = try await DialogFixture.make()
        let sheet = ChoiceSheet(content: content)
        let task = Task { await sheet.run(host: fixture.host, placement: .applicationModal) }
        _ = try await fixture.waitForPresentation()
        sheet.cancelButton.performClick(nil)
        #expect(await task.value == nil)
        #expect(sheet.window.cancelButton === sheet.cancelButton)
    }
}

/// The contract additions of wave 4 round 3: verbs, several folders, Disconnect Network Drive…,
/// Show Clipboard and the command bar label mode.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogCoordinatorAdditionsTests {
    @Test func openingManyNamesTheVerb() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let task = Task { await inLanguage("en") { await coordinator.confirmOpeningMany(count: 30, verb: .print, anchor: fixture.anchor) } }
        _ = try await fixture.base.waitForPresentation()
        let alert = try #require(coordinator.confirmations.currentAlert)
        #expect(alert.content == inLanguageSync("en") { ConfirmationContent.openMany(count: 30, verb: .print) })
        alert.choose(alert.content.buttons.first { $0.role == .default }?.id ?? "")
        #expect(await task.value)
    }

    @Test func severalFoldersComeFromTheOpenPanel() async throws {
        let fixture = try await CoordinatorFixture.make()
        let folders = [URL(filePath: "/Users/alex/A", directoryHint: .isDirectory), URL(filePath: "/Users/alex/B", directoryHint: .isDirectory)]
        fixture.chooser.multipleAnswers = [folders, nil]
        let request = FolderPickerRequest(purpose: .chooseFolder, allowsMultipleSelection: true)
        #expect(await fixture.coordinator.chooseFolders(request, anchor: fixture.anchor) == folders)
        #expect(await fixture.coordinator.chooseFolders(request, anchor: fixture.anchor) == nil)
        #expect(fixture.chooser.prompts.count == 2)
    }

    @Test func disconnectListsTheDrivesWithCheckBoxes() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let request = DisconnectNetworkDrivesRequest(drives: [
            .init(id: "/Volumes/Projects", title: "Projects on nas (Z:)", url: URL(string: "smb://nas/Projects"), isMounted: true, isMapping: true),
            .init(id: "mapping-2", title: "Media on nas", url: URL(string: "smb://nas/Media"), isMounted: false, isMapping: true, isChecked: false),
        ])
        let task = Task { await coordinator.chooseNetworkDrivesToDisconnect(request, anchor: fixture.anchor) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .sheet(parent: fixture.browser))
        let sheet = try #require(coordinator.currentDisconnectSheet)
        #expect(sheet.checkboxes.map(\.state) == [.on, .off])
        #expect(inLanguageSync("en") { DisconnectDrivesSheet.detail(of: request.drives[1]) } == "smb://nas/Media · Saved mapping, not connected")
        sheet.checkboxes[0].performClick(nil)
        #expect(!sheet.disconnectButton.isEnabled)
        sheet.checkboxes[1].performClick(nil)
        sheet.disconnectButton.performClick(nil)
        #expect(await task.value == ["mapping-2"])
        #expect(await coordinator.chooseNetworkDrivesToDisconnect(DisconnectNetworkDrivesRequest(drives: []), anchor: fixture.anchor) == [])
    }

    @Test func theClipboardWindowShowsThePasteboard() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        #expect(coordinator.canShowClipboard)
        let pasteboard = fixture.base.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(filePath: "/Users/alex/a.txt") as NSURL, URL(filePath: "/Users/alex/b.txt") as NSURL])
        coordinator.showClipboard()
        let window = try #require(coordinator.clipboardWindow)
        #expect(window.isShown)
        #expect(window.contents == .files(["a.txt", "b.txt"]))
        #expect(inLanguageSync("de") { window.contents.summary } == "Inhalt der Zwischenablage: 2 Objekte")
        pasteboard.clearContents()
        pasteboard.setString("Hallo", forType: .string)
        window.refresh()
        #expect(window.contents == .text("Hallo"))
        pasteboard.clearContents()
        window.refresh()
        #expect(window.contents == .empty)
    }

    @Test func theCommandBarLabelModeIsStored() async throws {
        let fixture = try await DialogFixture.make()
        let model = CustomizeCommandBarModel(store: fixture.app.stores.commandBar, settings: fixture.app.stores.settings)
        #expect(model.labelMode == .automatic)
        #expect(!model.canRestoreDefaults)
        model.labelMode = .iconsOnly
        #expect(fixture.app.stores.settings.settings[AppSettings.Keys.viewCommandBarLabels] == .iconsOnly)
        #expect(model.canRestoreDefaults)
        let sheet = CustomizeCommandBarSheet(model: model)
        #expect(SheetBuilder.selectedIdentifier(of: sheet.labelModePopUp) == "iconsOnly")
        model.restoreDefaults()
        #expect(model.labelMode == .automatic)
    }
}
