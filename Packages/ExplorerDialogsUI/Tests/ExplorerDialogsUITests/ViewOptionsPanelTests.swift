import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The View Options panel (VIEWS-G240) and Show Library Folder (VIEWS-G250).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ViewOptionsPanelTests {
    /// Records the folder commands the panel runs.
    final class CommandLog {
        var performed: [CommandID] = []
        var contexts: [(surface: CommandSurface, modifiers: CommandModifiers)] = []
    }

    /// A coordinator fixture with a key window on Documents and handlers for the folder
    /// commands (enabled in folders, disabled on Home, This Mac and Network like the real ones).
    private func makeFixture(open: Bool = true) async throws -> (CoordinatorFixture, CommandLog) {
        let fixture = try await CoordinatorFixture.make()
        let log = CommandLog()
        let commands: [CommandID] = [.viewApplyToFolders, .viewResetFolder, .viewApplyToSubfolders, .viewAlwaysOpenInThisView, .columnChooseDetails]
        fixture.base.app.commands.register(BlockCommandHandler(commands) { _, context in
            guard case .folder = context.tab?.location else { return CommandState(isEnabled: false) }
            return .enabled
        } perform: { command, context in
            log.performed.append(command)
            log.contexts.append((context.surface, context.modifiers))
            return .performed
        })
        try await fixture.base.openWindow(at: "Documents")
        if open { try await setOpen(true, fixture) }
        return (fixture, log)
    }

    private func setOpen(_ open: Bool, _ fixture: CoordinatorFixture) async throws {
        try await fixture.base.set(open, for: AppSettings.Keys.uiViewOptionsPanelOpen)
        try await eventuallyOnMain("the panel follows the setting") {
            (fixture.coordinator.viewOptionsPanel?.isShown ?? false) == open
        }
    }

    private func panel(_ fixture: CoordinatorFixture) throws -> ViewOptionsPanelController {
        try #require(fixture.coordinator.viewOptionsPanel)
    }

    @Test func commandJOpensAFloatingPanelTitledWithTheFolder() async throws {
        let (fixture, _) = try await makeFixture(open: false)
        #expect(fixture.coordinator.viewOptionsPanel == nil, "nothing is created while the panel is closed")
        try await setOpen(true, fixture)
        let controller = try panel(fixture)
        #expect(fixture.presenter.calls.contains(.orderFront(makeKey: false)), "the panel does not take the focus")
        controller.refresh()
        #expect(controller.panel.title == "Documents")
        #expect(controller.panel.isFloatingPanel)
        #expect(controller.panel.hidesOnDeactivate)
        #expect(controller.panel.becomesKeyOnlyIfNeeded)
        #expect(controller.panel.styleMask.contains(.utilityWindow))
        try await setOpen(false, fixture)
        #expect(fixture.presenter.calls.last == .orderOut)
    }

    @Test func theTitleAndControlsFollowTabsWindowsAndLayouts() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let documents = try #require(fixture.base.app.keyWindow?.activeTab)
        documents.updateView { $0.layout = .details }
        controller.refresh()
        #expect(controller.form.isShown("columns"), "Details shows its controls")
        #expect(!controller.form.isShown("iconSize"))
        documents.updateView { $0.layout = .largeIcons; $0.iconSize = 96 }
        controller.refresh()
        #expect(controller.form.isShown("iconSize"), "an icon layout shows the icon controls")
        #expect(controller.form.isShown("gridSpacing"))
        #expect(controller.form.isShown("labelPosition"))
        #expect(controller.form.isShown("background"))
        #expect(!controller.form.isShown("columns"))
        #expect(controller.iconSizeSlider.doubleValue == 96)
        try await fixture.base.openWindow(at: "Downloads")
        try await eventuallyOnMain("the panel follows the key window") { controller.panel.title == "Downloads" }
    }

    @Test func everyControlAppliesAtOnceAndSurvivesReopeningTheFolder() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let tab = try #require(fixture.base.app.keyWindow?.activeTab)
        tab.updateView { $0.layout = .details }
        controller.refresh()
        SheetBuilder.select(PropertyKey.size.rawValue, in: controller.sortPopUp)
        controller.sortPopUp.sendAction(controller.sortPopUp.action, to: controller.sortPopUp.target)
        #expect(tab.viewSettings.sort.first?.key == .size, "no OK button: the sort applies at once")
        SheetBuilder.select("descending", in: controller.sortOrderPopUp)
        controller.sortOrderPopUp.sendAction(controller.sortOrderPopUp.action, to: controller.sortOrderPopUp.target)
        #expect(tab.viewSettings.sort.first?.ascending == false)
        SheetBuilder.select(PropertyKey.type.rawValue, in: controller.groupPopUp)
        controller.groupPopUp.sendAction(controller.groupPopUp.action, to: controller.groupPopUp.target)
        #expect(tab.viewSettings.groupBy == .type)
        controller.refresh()
        let tags = try #require(controller.columnBoxes[.tags])
        tags.state = .on
        tags.sendAction(tags.action, to: tags.target)
        #expect(tab.viewSettings.columns.contains { $0.key == .tags })
        #expect(controller.columnBoxes[.name]?.isEnabled == false, "Name always stays")
        SheetBuilder.select("32", in: controller.detailsIconSizePopUp)
        controller.detailsIconSizePopUp.sendAction(controller.detailsIconSizePopUp.action, to: controller.detailsIconSizePopUp.target)
        #expect(tab.viewSettings.detailsIconSize == 32)
        let reopened = try await fixture.base.openWindow(at: "Documents")
        let again = try #require(reopened.activeTab)
        #expect(again.viewSettings.sort.first?.key == .size, "the change is recorded for the folder")
        #expect(again.viewSettings.groupBy == .type)
        #expect(again.viewSettings.columns.contains { $0.key == .tags })
    }

    @Test func iconControlsChangeSizeSpacingLabelsInfoAndBackground() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let tab = try #require(fixture.base.app.keyWindow?.activeTab)
        tab.updateView { $0.layout = .mediumIcons; $0.iconSize = 48 }
        controller.refresh()
        controller.iconSizeSlider.doubleValue = 200
        controller.iconSizeSlider.sendAction(controller.iconSizeSlider.action, to: controller.iconSizeSlider.target)
        #expect(tab.viewSettings.iconSize == 200)
        #expect(tab.viewSettings.layout == .extraLargeIcons, "the layout follows the size band")
        controller.gridSpacingSlider.doubleValue = 1.5
        controller.gridSpacingSlider.sendAction(controller.gridSpacingSlider.action, to: controller.gridSpacingSlider.target)
        #expect(tab.viewSettings.gridSpacing == 1.5)
        SheetBuilder.select("right", in: controller.labelPositionPopUp)
        controller.labelPositionPopUp.sendAction(controller.labelPositionPopUp.action, to: controller.labelPositionPopUp.target)
        #expect(tab.viewSettings.labelPosition == .right)
        controller.itemInfoBox.state = .on
        controller.itemInfoBox.sendAction(controller.itemInfoBox.action, to: controller.itemInfoBox.target)
        #expect(tab.viewSettings.showItemInfo)
        controller.setBackgroundColor(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        #expect(tab.viewSettings.background == .color(ViewSettings.Color(red: 1, green: 0, blue: 0)))
        SheetBuilder.select("default", in: controller.backgroundPopUp)
        controller.backgroundPopUp.sendAction(controller.backgroundPopUp.action, to: controller.backgroundPopUp.target)
        #expect(tab.viewSettings.background == .default)
        SheetBuilder.select("15", in: controller.textSizePopUp)
        controller.textSizePopUp.sendAction(controller.textSizePopUp.action, to: controller.textSizePopUp.target)
        try await eventuallyOnMain("the icon family's text size is global") {
            fixture.base.app.settings[AppSettings.Keys.viewTextSizePerLayout]["icons"] == 15
        }
    }

    @Test func folderButtonsRunTheirCommandsAndAreDisabledOnHomeThisMacAndNetwork() async throws {
        let (fixture, log) = try await makeFixture()
        fixture.base.app.dialogs = RecordingDialogPresenter()
        let controller = try panel(fixture)
        controller.refresh()
        #expect(controller.useAsDefaultsButton.isEnabled)
        #expect(controller.restoreDefaultsButton.isEnabled)
        #expect(controller.applyToSubfoldersButton.isEnabled)
        await controller.model.perform(.viewApplyToFolders)
        await controller.model.perform(.viewApplyToSubfolders)
        #expect(log.performed == [.viewApplyToFolders, .viewApplyToSubfolders])
        for location in [Location.home, .thisMac, .network] {
            try await fixture.base.openWindow(at: location)
            controller.refresh()
            for button in [controller.useAsDefaultsButton, controller.restoreDefaultsButton, controller.applyToSubfoldersButton] {
                #expect(!button.isEnabled, "\(location)")
                #expect(button.toolTip == loc("viewOptions.notAvailable"), "disabled buttons say why")
            }
        }
    }

    @Test func thePanelReopensAtLaunchAndClosingItClearsTheSetting() async throws {
        let fixture = try await CoordinatorFixture.make()
        try await fixture.base.set(true, for: AppSettings.Keys.uiViewOptionsPanelOpen)
        let presenter = RecordingWindowPresenter()
        let services = DialogCoordinator.Services(host: fixture.base.host, browserWindow: { _ in nil }, windowPresenter: presenter,
                                                  propertiesDataSource: FakePropertiesDataSource(), settingsSystem: RecordingSettingsSystemServices())
        let relaunched = DialogCoordinator(app: fixture.base.app, environment: fixture.base.environment, services: services)
        let controller = try #require(relaunched.viewOptionsPanel, "open at quit: the panel is back at launch")
        #expect(presenter.isVisible(controller.panel))
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: controller.panel))
        try await eventuallyOnMain("closing clears ui.viewOptionsPanel.open") {
            fixture.base.app.settings[AppSettings.Keys.uiViewOptionsPanelOpen] == false
        }
    }

    @Test func controlsAreLabelledForVoiceOverInBothLanguages() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let english = withLanguage("en") { ViewOptionsPanelController(model: controller.model, presenter: RecordingWindowPresenter(),
                                                                      openPanels: RecordingOpenPanels()) }
        #expect(english.sortPopUp.accessibilityLabel() == "Sort by")
        #expect(english.iconSizeSlider.accessibilityLabel() == "Icon size")
        #expect(english.gridSpacingSlider.accessibilityLabel() == "Grid spacing")
        #expect(english.useAsDefaultsButton.title == "Use as Defaults")
        #expect(english.restoreDefaultsButton.title == "Restore to Defaults")
        #expect(english.applyToSubfoldersButton.title == "Apply to Sub-folders")
        let german = withLanguage("de") { ViewOptionsPanelController(model: controller.model, presenter: RecordingWindowPresenter(),
                                                                     openPanels: RecordingOpenPanels()) }
        #expect(german.sortPopUp.accessibilityLabel() == "Sortieren nach")
        #expect(german.libraryBox.title == "Ordner „Library“ anzeigen")
        #expect(german.useAsDefaultsButton.title == "Als Standard verwenden")
        for control in [english.sortPopUp, english.groupPopUp, english.textSizePopUp, english.labelPositionPopUp, english.backgroundPopUp] {
            #expect(control.accessibilityLabel()?.isEmpty == false)
        }
    }

    // MARK: VIEWS-G249

    /// Apply to Folders titled like ExplorerCommands' ViewCommands on the panel's surface: the
    /// folder type, or every folder while ⌥ is held.
    private func registerTypedUseAsDefaults(_ fixture: CoordinatorFixture, log: CommandLog) {
        fixture.base.app.commands.register(BlockCommandHandler([.viewApplyToFolders]) { _, context in
            guard case .folder = context.tab?.location, let tab = context.tab else { return .disabled }
            guard context.surface == .pane else { return .enabled }
            let title = context.modifiers.contains(.option) ? "Use as Defaults for All Folders"
                : "Use as Defaults for \(tab.resolvedView.settings.folderType.title) Folders"
            return CommandState(title: .text(title))
        } perform: { command, context in
            log.performed.append(command)
            log.contexts.append((context.surface, context.modifiers))
            return .performed
        })
    }

    @Test func useAsDefaultsNamesTheFolderTypeAndEveryFolderWhileOptionIsHeld() async throws {
        let (fixture, log) = try await makeFixture()
        registerTypedUseAsDefaults(fixture, log: log)
        let controller = try panel(fixture)
        let tab = try #require(fixture.base.app.keyWindow?.activeTab)
        let typeTitle = tab.resolvedView.settings.folderType.title
        controller.refresh()
        #expect(controller.useAsDefaultsButton.title == "Use as Defaults for \(typeTitle) Folders", "the button names the folder type")
        #expect(controller.useAsDefaultsButton.accessibilityLabel() == controller.useAsDefaultsButton.title)
        controller.modifierFlagsChanged(.option)
        #expect(controller.useAsDefaultsButton.title == "Use as Defaults for All Folders", "⌥ retitles the button at once")
        #expect(controller.useAsDefaultsButton.accessibilityLabel() == "Use as Defaults for All Folders")
        controller.useAsDefaultsButton.performClick(nil)
        try await eventuallyOnMain("the command runs") { log.performed.count == 1 }
        #expect(log.performed == [.viewApplyToFolders])
        #expect(log.contexts.last?.surface == .pane, "the handler sees the panel's surface")
        #expect(log.contexts.last?.modifiers == [.option], "with ⌥ held the command applies to every folder type")
        controller.modifierFlagsChanged([])
        #expect(controller.useAsDefaultsButton.title == "Use as Defaults for \(typeTitle) Folders", "releasing ⌥ restores the type title")
        controller.useAsDefaults(modifiers: [])
        try await eventuallyOnMain("the command runs again") { log.performed.count == 2 }
        #expect(log.contexts.last?.modifiers == [], "without ⌥ only the folder type changes")
    }

    @Test func useAsDefaultsKeepsItsShortTitleWhereNoFolderTypeApplies() async throws {
        let (fixture, log) = try await makeFixture()
        registerTypedUseAsDefaults(fixture, log: log)
        let controller = try panel(fixture)
        try await fixture.base.openWindow(at: .thisMac)
        controller.refresh()
        controller.modifierFlagsChanged(.option)
        #expect(!controller.useAsDefaultsButton.isEnabled)
        #expect(controller.useAsDefaultsButton.title == loc("viewOptions.useAsDefaults"))
    }

    // MARK: VIEWS-G249 Restore to Defaults

    /// The record context of a folder under the fake home with a folder type.
    private func context(_ fixture: CoordinatorFixture, _ path: String, _ template: FolderTemplates.TemplateID) -> ViewSettingsResolver.Context {
        ViewSettingsResolver.Context(key: ViewSettingsResolver.FolderKey(path: fixture.base.url(path).path(percentEncoded: false)), detectedTemplate: template)
    }

    @Test func restoreToDefaultsResetsEveryFolderOfTheTypeAfterADestructiveAlertAndOneUndoBringsItBack() async throws {
        let (fixture, log) = try await makeFixture()
        let dialogs = RecordingDialogPresenter()
        fixture.base.app.dialogs = dialogs
        let controller = try panel(fixture)
        let tab = try #require(fixture.base.app.keyWindow?.activeTab)
        let store = fixture.base.app.stores.viewSettings
        let settings = tab.resolvedView.settings
        let template = settings.template
        let resolution = try #require(tab.resolvedView.resolution)
        // The type has a default of its own, another folder of the type has its own view and a
        // third one is set to "Always open in this view".
        var preset = settings.preset
        preset.layout = .list
        _ = store.applyToFolders(of: template, preset: preset)
        let other = context(fixture, "Documents/Reports", template)
        var custom = settings
        custom.layout = .content
        _ = store.record(custom, for: other, basePreset: resolution.basePreset)
        let pinned = context(fixture, "Documents/Pinned", template)
        var pinnedSettings = settings
        pinnedSettings.layout = .tiles
        _ = store.setPinned(true, for: pinned, effective: pinnedSettings, basePreset: resolution.basePreset)
        #expect(store.records.templateDefaults[template.rawValue] != nil)
        #expect(store.entry(for: other)?.patch.isEmpty == false)
        let before = store.records
        controller.refresh()
        #expect(controller.restoreDefaultsButton.isEnabled)

        dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        await inLanguage("en") {
            controller.restoreDefaultsButton.performClick(nil)
            await controller.waitForRestoreDefaults()
        }
        guard case .showAlert(let request)? = dialogs.calls.last else {
            Issue.record("Restore to Defaults asks first: \(dialogs.callNames)")
            return
        }
        #expect(request.message == "Do you want to reset all folders of this type to their default view settings?")
        #expect(request.style == .warning)
        #expect(request.buttons.map(\.id) == ["cancel", "reset"])
        #expect(request.buttons.map(\.role) == [.default, .destructive], "Cancel is the default button, Reset Folders is destructive")
        #expect(request.buttons.last?.title == "Reset Folders")
        #expect(store.records == before, "Cancel changes nothing")
        #expect(log.performed.isEmpty, "Restore to Defaults is not Reset This Folder")

        dialogs.alertResponse = { _ in AlertResponse(buttonID: "reset") }
        controller.restoreDefaultsButton.performClick(nil)
        await controller.waitForRestoreDefaults()
        #expect(store.records.templateDefaults[template.rawValue] == nil, "the type's own default is removed")
        #expect(store.entry(for: other)?.patch.isEmpty ?? true, "an unpinned folder of the type returns to the type's view")
        #expect(store.entry(for: pinned)?.pinned == true)
        #expect(store.entry(for: pinned)?.patch.layout == .tiles, "a folder set to “Always open in this view” keeps its view")
        #expect(fixture.base.app.undo.undoActionName == loc("settings.folderViews.reset"))
        #expect(log.performed.isEmpty)

        _ = await fixture.base.app.undo.undo()
        #expect(store.records == before, "one Edit ▸ Undo restores every record Reset Folders changed")
    }

    @Test func restoreToDefaultsIsTitledLikeTheSpecificationAndDisabledWithoutAFolderType() async throws {
        let (fixture, _) = try await makeFixture()
        fixture.base.app.dialogs = RecordingDialogPresenter()
        let controller = try panel(fixture)
        let english = withLanguage("en") { ViewOptionsPanelController(model: controller.model, presenter: RecordingWindowPresenter(),
                                                                      openPanels: RecordingOpenPanels()) }
        #expect(english.restoreDefaultsButton.title == "Restore to Defaults")
        let german = withLanguage("de") { ViewOptionsPanelController(model: controller.model, presenter: RecordingWindowPresenter(),
                                                                     openPanels: RecordingOpenPanels()) }
        #expect(german.restoreDefaultsButton.title == "Standard wiederherstellen")
        #expect(controller.model.canRestoreDefaults)
        fixture.base.app.dialogs = nil
        controller.refresh()
        #expect(!controller.restoreDefaultsButton.isEnabled, "without alerts nothing can be confirmed")
        #expect(await controller.model.restoreDefaults() == .unavailable)
        fixture.base.app.dialogs = RecordingDialogPresenter()
        try await fixture.base.openWindow(at: .thisMac)
        controller.refresh()
        #expect(!controller.restoreDefaultsButton.isEnabled)
        #expect(controller.restoreDefaultsButton.toolTip == loc("viewOptions.notAvailable"))
    }

    // MARK: VIEWS-G252

    @Test func calculateAllSizesAppliesToThisFolderOnly() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let documents = try #require(fixture.base.app.keyWindow?.activeTab)
        documents.updateView { $0.layout = .details }
        controller.refresh()
        #expect(controller.form.isShown("calculateSizes"))
        #expect(controller.calculateSizesBox.state == .off, "the global setting is off by default")
        controller.calculateSizesBox.state = .on
        controller.calculateSizesBox.sendAction(controller.calculateSizesBox.action, to: controller.calculateSizesBox.target)
        await controller.waitForCalculateSizes()
        #expect(documents.viewSettings.calculateFolderSizes == true, "the folder's own choice")
        #expect(controller.calculateSizesBox.state == .on)
        #expect(documents.folderSizes.calculatesFolderSizes)
        let downloads = try #require(try await fixture.base.openWindow(at: "Downloads").activeTab)
        downloads.updateView { $0.layout = .details }
        controller.refresh()
        #expect(downloads.viewSettings.calculateFolderSizes == nil, "another folder keeps following the global setting")
        #expect(!downloads.folderSizes.calculatesFolderSizes)
        #expect(controller.calculateSizesBox.state == .off)
        try await fixture.base.openWindow(at: .folder(fixture.base.url("Documents")))
        controller.refresh()
        controller.calculateSizesBox.state = .off
        controller.calculateSizesBox.sendAction(controller.calculateSizesBox.action, to: controller.calculateSizesBox.target)
        await controller.waitForCalculateSizes()
        #expect(controller.model.tab?.viewSettings.calculateFolderSizes == false)
        #expect(controller.calculateSizesBox.state == .off)
    }

    @Test func onANetworkVolumeCalculateAllSizesAsksFirstAndCancelLeavesItUnchecked() async throws {
        let (fixture, _) = try await makeFixture()
        let base = fixture.base
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        base.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        try await eventuallyOnMain("the share is mounted") { base.app.volumes.volumes.contains { $0.id == share.id } }
        base.fakes.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects",
                                                   fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        base.fakes.fileSystem.addFolder("/Volumes/Projects/Plans/Drawings")
        let dialogs = RecordingDialogPresenter()
        base.app.dialogs = dialogs
        let window = try await base.openWindow(at: .folder(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)))
        let tab = try #require(window.activeTab)
        tab.updateView { $0.layout = .details }
        let controller = try panel(fixture)
        controller.refresh()
        #expect(tab.folderSizes.needsConfirmationToCalculate)
        #expect(controller.calculateSizesBox.state == .off)

        dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        controller.calculateSizesBox.state = .on
        controller.calculateSizesBox.sendAction(controller.calculateSizesBox.action, to: controller.calculateSizesBox.target)
        await controller.waitForCalculateSizes()
        guard case .showAlert(let request)? = dialogs.calls.last else {
            Issue.record("checking it on a network volume asks first: \(dialogs.callNames)")
            return
        }
        #expect(request.message == FolderSizeScheduler.networkConfirmationText)
        #expect(request.buttons.map(\.id) == ["calculate", "cancel"])
        #expect(controller.calculateSizesBox.state == .off, "Cancel leaves it unchecked")
        #expect(tab.viewSettings.calculateFolderSizes == nil)

        dialogs.alertResponse = { _ in AlertResponse(buttonID: "calculate") }
        controller.calculateSizesBox.state = .on
        controller.calculateSizesBox.sendAction(controller.calculateSizesBox.action, to: controller.calculateSizesBox.target)
        await controller.waitForCalculateSizes()
        #expect(controller.calculateSizesBox.state == .on, "Calculate turns it on for this folder")
        #expect(tab.viewSettings.calculateFolderSizes == true)
        #expect(dialogs.callNames.filter { $0 == "showAlert" }.count == 2)
    }

    // MARK: VIEWS-G250

    @Test func showLibraryFolderAppearsOnlyInTheHomeFolderAndTogglesTheHiddenFlag() async throws {
        let (fixture, _) = try await makeFixture()
        let controller = try panel(fixture)
        let home = fixture.base.app.homeDirectory
        _ = fixture.base.fakes.fileSystem.addFolder(home.appending(path: "Library").path(percentEncoded: false), flags: [.hidden])
        controller.refresh()
        #expect(!controller.form.isShown("library"), "not in Documents")
        try await fixture.base.openWindow(at: .folder(home))
        controller.refresh()
        #expect(controller.form.isShown("library"), "the home folder shows Show Library Folder")
        await controller.waitForLibraryState()
        #expect(controller.libraryHidden == true)
        #expect(controller.libraryBox.state == .off)
        #expect(controller.libraryBox.toolTip == loc("viewOptions.showLibrary.help"))
        let id = await controller.model.setShowsLibraryFolder(true)
        #expect(id != nil)
        try await eventuallyOnMain("the attribute job is built") { !fixture.base.fakes.jobs.intents.isEmpty }
        guard case .setAttributes(let targets, let changes, let scope)? = fixture.base.fakes.jobs.intents.last else {
            Issue.record("Show Library Folder submits an attribute job")
            return
        }
        #expect(targets.map(\.dialogPath) == [home.appending(path: "Library").dialogPath])
        #expect(changes == [.hidden(false)], "checking it clears the hidden flag")
        #expect(scope == .itemsOnly)
        _ = await controller.model.setShowsLibraryFolder(false)
        try await eventuallyOnMain { fixture.base.fakes.jobs.intents.count == 2 }
        guard case .setAttributes(_, let hide, _)? = fixture.base.fakes.jobs.intents.last else { return }
        #expect(hide == [.hidden(true)], "unchecking sets it again")
    }
}
