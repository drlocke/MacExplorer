import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// View ▸ commands (VIEW-001 … VIEW-203, PANE-001, PANE-069, PANE-081, VIEWS-G231, VIEWS-G248,
/// VIEW-074, VIEW-075, VIEW-083, VIEW-084, VIEW-086, VIEW-110).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ViewCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        fixture.folder("Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the view resolves") { tab.resolvedView.resolution != nil }
        return (fixture, window, tab)
    }

    // MARK: Layouts (VIEW-001 … VIEW-009)

    @Test func layoutsAreRadioItemsOfTheFoldersView() async throws {
        let (fixture, _, tab) = try await setup()
        let checked = ViewCommands.layouts.filter { fixture.state($0.key).isChecked }.map(\.value)
        #expect(checked == [tab.viewSettings.checkedLayout])
        #expect(await fixture.perform(.viewLayoutLargeIcons) == .performed)
        #expect(tab.viewSettings.layout == .largeIcons)
        #expect(tab.viewSettings.iconSize == 96)
        #expect(fixture.state(.viewLayoutLargeIcons).isChecked)
        #expect(!fixture.state(.viewLayoutDetails).isChecked)
        await fixture.perform(.viewLayoutDetails)
        #expect(tab.viewSettings.layout == .details)
    }

    @Test func layoutsAreDisabledOnHome() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: .home)
        for command in ViewCommands.layouts.keys { #expect(!fixture.state(command).isEnabled) }
        #expect(!fixture.state(.viewLayoutMenu).isEnabled)
    }

    // MARK: Zoom (VIEW-011, D-65)

    @Test func zoomGoesThroughTheViewOrTheViewSettings() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.viewLayoutMediumIcons)
        #expect(fixture.state(.viewZoomIn).isEnabled)
        #expect(!fixture.state(.viewZoomActualSize).isEnabled, "already the preset size")
        await fixture.perform(.viewZoomIn)
        #expect(fixture.browser(tab)?.zooms == [.zoomIn], "the view zooms itself")
        tab.browserView = nil
        await fixture.perform(.viewZoomIn)
        #expect(tab.viewSettings.iconSize == 56)
        #expect(fixture.state(.viewZoomActualSize).isEnabled)
        await fixture.perform(.viewZoomActualSize)
        #expect(tab.viewSettings.iconSize == 48)
        await fixture.perform(.viewLayoutDetails)
        #expect(!fixture.state(.viewZoomActualSize).isEnabled, "disabled in Details (D-65)")
        await fixture.perform(.viewLayoutContent)
        #expect(!fixture.state(.viewZoomOut).isEnabled, "Content is the zoom end")
    }

    // MARK: Text size (A11Y-G081, VIEWS-G241)

    @Test func textSizeStepsAndPersistsTheFactor() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.viewTextDefault).isEnabled)
        await fixture.perform(.viewTextBigger)
        try await fixture.waitForSetting(AppSettings.Keys.accessibilityTextSize, 1.25)
        await fixture.perform(.viewTextBigger)
        try await fixture.waitForSetting(AppSettings.Keys.accessibilityTextSize, 1.5)
        #expect(fixture.state(.viewTextDefault).isEnabled)
        await fixture.perform(.viewTextDefault)
        try await fixture.waitForSetting(AppSettings.Keys.accessibilityTextSize, nil)
        for _ in 0..<6 { await fixture.perform(.viewTextBigger) }
        #expect(!fixture.state(.viewTextBigger).isEnabled, "disabled at 225 %")
        try await fixture.waitForSetting(AppSettings.Keys.accessibilityTextSize, 2.25)
    }

    // MARK: Panes (PANE-001, PANE-069, PANE-081)

    @Test func paneTogglesAreGlobalAndAnnounced() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.viewNavigationPane).isChecked)
        await fixture.perform(.viewNavigationPane)
        try await fixture.waitForSetting(AppSettings.Keys.uiNavigationPaneVisible, false)
        #expect(!fixture.state(.viewNavigationPane).isChecked)
        await fixture.perform(.viewDetailsPane)
        try await fixture.waitForSetting(AppSettings.Keys.uiRightPane, .details)
        #expect(fixture.state(.viewDetailsPane).isChecked)
        await fixture.perform(.viewPreviewPane)
        try await fixture.waitForSetting(AppSettings.Keys.uiRightPane, .preview)
        #expect(!fixture.state(.viewDetailsPane).isChecked, "one right pane at a time")
        await fixture.perform(.viewPreviewPane)
        try await fixture.waitForSetting(AppSettings.Keys.uiRightPane, AppSettings.RightPane.none)
        // Pane announcements of a window coalesce: the latest state is announced.
        #expect(fixture.postedAnnouncements().contains(NavigationAnnouncements.paneText(.preview, shown: false)))
    }

    @Test func paneWidthsStepByTwentyPointsWithinTheirRanges() async throws {
        let (fixture, window, _) = try await setup()
        await fixture.perform(.viewNavigationPaneWider)
        #expect(window.navigationPaneWidth == 240)
        try await fixture.waitForSetting(AppSettings.Keys.uiNavigationPaneWidth, 240)
        window.navigationPaneWidth = 480
        #expect(!fixture.state(.viewNavigationPaneWider).isEnabled)
        await fixture.perform(.viewNavigationPaneNarrower)
        #expect(window.navigationPaneWidth == 460)
        #expect(!fixture.state(.viewSidePaneWider).isEnabled, "no right pane")
        try await fixture.set(AppSettings.RightPane.preview, for: AppSettings.Keys.uiRightPane)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.viewSidePaneWider, in: fixture.context()) == "Make Preview Pane Wider")
        }
        await fixture.perform(.viewSidePaneWider)
        #expect(window.rightPaneWidth == 380)
        #expect(ViewCommands.steppedWidth(210, wider: false, range: 150...480) == 190)
        #expect(ViewCommands.steppedWidth(470, wider: true, range: 150...480) == 480)
    }

    // MARK: Show ▸ (VIEW-083, VIEW-084, VIEW-085, VIEW-110)

    @Test func showTogglesFlipTheirSettings() async throws {
        let (fixture, _, _) = try await setup()
        let toggles: [(CommandID, SettingKey<Bool>)] = [
            (.viewItemCheckBoxes, AppSettings.Keys.viewItemCheckBoxes), (.viewFileNameExtensions, AppSettings.Keys.viewShowFileNameExtensions),
            (.viewHiddenItems, AppSettings.Keys.viewShowHiddenItems), (.viewStatusBar, AppSettings.Keys.viewShowStatusBar),
            (.viewCommandBar, AppSettings.Keys.uiCommandBarVisible), (.viewAlwaysShowTabBar, AppSettings.Keys.generalTabsAlwaysShowTabBar),
            (.viewCompact, AppSettings.Keys.viewCompactView), (.viewStatusBarFreeSpace, AppSettings.Keys.viewStatusBarFreeSpace),
            (.viewStatusBarZoomSlider, AppSettings.Keys.viewStatusBarIconSizeSlider),
        ]
        #expect(fixture.state(.viewFileNameExtensions).isChecked, "D-08: extensions are shown by default")
        #expect(!fixture.state(.viewItemCheckBoxes).isChecked)
        for (command, key) in toggles {
            let before = fixture.app.settings[key]
            #expect(fixture.state(command).isChecked == before)
            await fixture.perform(command)
            try await fixture.waitForSetting(key, !before)
            #expect(fixture.state(command).isChecked == !before)
        }
    }

    /// VIEW-212: while Finder's visibility preferences are mirrored, Hidden Items and File Name
    /// Extensions follow Finder and are disabled with the Settings footnote (a write would be
    /// overridden by the mirror); the other Show toggles stay enabled.
    @Test func finderMirroredTogglesAreDisabledWithTheFootnote() async throws {
        let (fixture, window, _) = try await setup()
        #expect(fixture.state(.viewHiddenItems).isEnabled)
        try await fixture.set(true, for: AppSettings.Keys.integrationsFinderUseFinderVisibilitySettings)
        try await eventuallyOnMain("the mirror applies") {
            fixture.app.stores.settings.finderMirroredKeys.contains(AppSettings.Keys.viewShowHiddenItems.name)
        }
        // The harness's Finder domain is empty: AppleShowAllFiles and AppleShowAllExtensions are off.
        try await fixture.waitForSetting(AppSettings.Keys.viewShowFileNameExtensions, false)
        for command in [CommandID.viewHiddenItems, .viewFileNameExtensions] {
            let state = fixture.state(command)
            #expect(!state.isEnabled, "\(command)")
            #expect(!state.isChecked, "the check mark shows Finder's value")
            #expect(state.toolTip == SettingsStore.finderMirrorFootnote)
            #expect(fixture.app.dispatcher.state(of: command, in: fixture.context(surface: .commandBar)).isEnabled == false)
            #expect(await fixture.perform(command, surface: .keyboard) == .unavailable)
        }
        #expect(fixture.app.settings[AppSettings.Keys.viewShowHiddenItems] == false, "nothing was written")
        #expect(fixture.app.feedback.message(for: window.id)?.text == SettingsStore.finderMirrorFootnote, "⇧⌘. explains why nothing happens")
        #expect(fixture.state(.viewStatusBar).isEnabled, "other toggles are not mirrored")
        try await fixture.set(false, for: AppSettings.Keys.integrationsFinderUseFinderVisibilitySettings)
        try await eventuallyOnMain("the mirror ends") { fixture.state(.viewHiddenItems).isEnabled && fixture.state(.viewFileNameExtensions).isEnabled }
        // MacExplorer's own value returns (D-08); the store restores it after the mirror ends.
        try await fixture.waitForSetting(AppSettings.Keys.viewShowFileNameExtensions, true)
        #expect(fixture.state(.viewFileNameExtensions).isChecked)
    }

    @Test func showingProtectedSystemFilesAsksFirst() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.viewProtectedSystemFiles).isChecked)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.viewProtectedSystemFiles) == .cancelled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "show") }
        #expect(await fixture.perform(.viewProtectedSystemFiles) == .performed)
        try await fixture.waitForSetting(AppSettings.Keys.viewHideProtectedSystemFiles, false)
        let alerts = fixture.dialogs.callNames.filter { $0 == "showAlert" }.count
        await fixture.perform(.viewProtectedSystemFiles)
        #expect(fixture.dialogs.callNames.filter { $0 == "showAlert" }.count == alerts, "hiding them again does not ask")
        try await fixture.waitForSetting(AppSettings.Keys.viewHideProtectedSystemFiles, true)
    }

    @Test func viewOptionsTitleFollowsThePanel() async throws {
        let (fixture, _, _) = try await setup()
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.viewViewOptions, in: fixture.context()) == "Show View Options") }
        await fixture.perform(.viewViewOptions)
        try await fixture.waitForSetting(AppSettings.Keys.uiViewOptionsPanelOpen, true)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.viewViewOptions, in: fixture.context()) == "Hide View Options") }
    }

    // MARK: VIEW-086

    @Test func hideSelectedSetsTheHiddenFlagWithTheFolderScope() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.viewHideSelected, in: fixture.context()) == "Hide Selected Items") }
        #expect(await fixture.perform(.viewHideSelected) == .performed)
        guard case .setAttributes(let targets, let changes, .itemsOnly)? = fixture.lastIntent else {
            Issue.record("expected an attribute job")
            return
        }
        #expect(targets == [fixture.url("Documents/a.txt")])
        #expect(changes == [.hidden(true)])
        try await fixture.select(["Documents/Folder"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "enclosed") }
        await fixture.perform(.viewHideSelected)
        guard case .setAttributes(_, _, .includingEnclosedItems)? = fixture.lastIntent else {
            Issue.record("expected the recursive scope")
            return
        }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.viewHideSelected) == .cancelled)
    }

    @Test func unhideSelectedClearsTheFlag() async throws {
        let fixture = try await CommandFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/secret.txt", flags: .hidden)
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/secret.txt"], in: window.activeTab)
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.viewHideSelected, in: fixture.context()) == "Ausgewählte Objekte einblenden") }
        await fixture.perform(.viewHideSelected)
        guard case .setAttributes(_, let changes, _)? = fixture.lastIntent else {
            Issue.record("expected an attribute job")
            return
        }
        #expect(changes == [.hidden(false)])
    }

    /// VIEW-086: a dot-named item stays hidden after Unhide, and the result says so.
    @Test func unhideReportsItemsThatStayHiddenByTheirName() async throws {
        let fixture = try await CommandFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/.env")
        fixture.fileSystem.addFile(fixture.home + "/Documents/.secrets")
        fixture.fileSystem.addFile(fixture.home + "/Documents/flagged.txt", flags: .hidden)
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/.env", "Documents/flagged.txt"], in: window.activeTab)
        #expect(await fixture.perform(.viewHideSelected) == .performed)
        guard case .setAttributes(_, let changes, _)? = fixture.lastIntent else {
            Issue.record("expected an attribute job")
            return
        }
        #expect(changes == [.hidden(false)])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.staysHiddenByName(".env"))
        try await fixture.select(["Documents/.env", "Documents/.secrets"], in: window.activeTab)
        await fixture.perform(.viewHideSelected)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.staysHiddenByName(count: 2))
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.staysHiddenByName(".env") == "“.env” stays hidden because its name begins with a period.")
            #expect(CommandTexts.staysHiddenByName(count: 2) == "2 items stay hidden because their names begin with a period.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.staysHiddenByName(count: 2) == "2 Objekte bleiben ausgeblendet, weil ihre Namen mit einem Punkt beginnen.")
        }
    }

    @Test func hidingReportsNothingAboutDotNames() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["visible.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/visible.txt"], in: window.activeTab)
        await fixture.perform(.viewHideSelected)
        #expect(fixture.app.feedback.message(for: window.id) == nil)
        #expect(ViewCommands.dotNameReport(for: [FileItem(url: fixture.url("Documents/visible.txt"), kind: .file)]) == nil)
    }

    // MARK: VIEW-203, NAV-022

    @Test func refreshReloadsAndStopNeedsALoad() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.viewRefresh).isEnabled)
        #expect(!fixture.state(.viewStop).isEnabled)
        #expect(await fixture.perform(.viewRefresh) == .performed)
        #expect(fixture.fakes.metadata.invalidatedURLs.contains { $0.commandPath == fixture.folderURL("Documents").commandPath })
    }

    // MARK: VIEW-060 … VIEW-065 (Filter ▾, D-14)

    @Test func kindFiltersToggleAndClear() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(fixture.state(.viewFilterMenu).isEnabled)
        #expect(!fixture.state(.viewClearFilters).isEnabled)
        await fixture.perform(.viewFilterMenu, payload: .string(KindMap.Kind.document.rawValue))
        #expect(tab.contents.settings.kindFilter == [.document])
        #expect(fixture.state(.viewClearFilters).isEnabled)
        let entries = await fixture.handlers.menus.entries(for: .kindFilters, parent: .viewFilterMenu, in: fixture.context())
        #expect(entries.first { $0.payload == .string("document") }?.check == .on)
        await fixture.perform(.viewClearFilters)
        #expect(tab.contents.settings.kindFilter.isEmpty)
    }

    // MARK: Folder views (VIEWS-G248, VIEW-071, VIEW-074, VIEW-075, VIEWS-G249)

    @Test func alwaysOpenInThisViewPinsTheFolder() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.viewAlwaysOpenInThisView).isChecked)
        await fixture.perform(.viewAlwaysOpenInThisView)
        try await eventuallyOnMain("the folder is pinned") { tab.resolvedView.settings.pinned }
        #expect(fixture.state(.viewAlwaysOpenInThisView).isChecked)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .viewAlwaysOpenInThisView), "VIEWS-G249: one undo per action")
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain("the undo unpins the folder view") { !tab.resolvedView.settings.pinned }
    }

    @Test func optimizeFolderForChangesTheFolderType() async throws {
        let (fixture, _, tab) = try await setup()
        let entries = await fixture.handlers.menus.entries(for: .folderTypes, parent: .viewOptimizeFolderFor, in: fixture.context())
        #expect(entries.map(\.payload) == DynamicCommandMenus.folderTypes.map { .string($0.rawValue) })
        await fixture.perform(.viewOptimizeFolderFor, payload: .string(FolderType.pictures.rawValue))
        try await eventuallyOnMain("the folder is optimized for pictures") { tab.resolvedView.settings.folderType == .pictures }
    }

    @Test func applyToFoldersAsksAndRecordsTheTemplate() async throws {
        let (fixture, _, _) = try await setup()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.viewApplyToFolders) == .cancelled)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "apply") }
        await fixture.perform(.viewLayoutLargeIcons)
        #expect(await fixture.perform(.viewApplyToFolders) == .performed)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .viewApplyToFolders), "VIEW-074: Undo Apply to Folders")
        #expect(await fixture.perform(.viewApplyToSubfolders) == .performed)
        #expect(await fixture.perform(.viewResetFolder) == .performed)
        LocalizationOverride.withLanguage("en") {
            #expect(!CommandTexts.actionName(of: .viewApplyToFolders).hasSuffix("…"), "the action name has no ellipsis")
        }
    }

    /// VIEWS-G249: the View Options button names the folder type; with ⌥ it reads "Use as
    /// Defaults for All Folders" and changes the defaults of every type in one undo step.
    @Test func useAsDefaultsNamesTheTypeAndItsOptionVariantChangesEveryType() async throws {
        let (fixture, window, tab) = try await setup()
        let pane = fixture.context(surface: .pane)
        let optionPane = fixture.context(surface: .pane, modifiers: [.option])
        LocalizationOverride.withLanguage("en") {
            let type = tab.resolvedView.settings.folderType.title
            #expect(fixture.title(.viewApplyToFolders, in: pane) == "Use as Defaults for \(type) Folders")
            #expect(fixture.title(.viewApplyToFolders, in: optionPane) == "Use as Defaults for All Folders")
        }
        LocalizationOverride.withLanguage("de") {
            let type = tab.resolvedView.settings.folderType.title
            #expect(fixture.title(.viewApplyToFolders, in: pane) == "Als Standard für Ordner vom Typ „\(type)“ verwenden")
            #expect(fixture.title(.viewApplyToFolders, in: optionPane) == "Als Standard für alle Ordner verwenden")
        }
        await fixture.perform(.viewLayoutTiles)
        #expect(tab.viewSettings.layout == .tiles)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "apply") }
        #expect(await fixture.perform(.viewApplyToFolders, surface: .pane, modifiers: [.option]) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(request.message == CommandTexts.applyToAllFolderTypesQuestion)
        #expect(fixture.app.undo.undoActionName == CommandTexts.useAsDefaultsForAllFolders)
        let pictures = window.openTab(at: fixture.location("Pictures"), activate: true)
        fixture.attach(pictures)
        try await fixture.waitUntilLoaded(pictures)
        try await eventuallyOnMain("another folder type uses the new default") { pictures.viewSettings.layout == .tiles }
        _ = await fixture.app.undo.undo()
        pictures.reloadView()
        try await eventuallyOnMain("the undo restores the defaults") { pictures.viewSettings.layout != .tiles }
    }

    /// A folder "Documents/Projects" with a remembered subfolder that has its own view (List)
    /// and a subfolder that was never opened; the key window shows Projects in Tiles.
    private func subfolderSetup() async throws -> (fixture: CommandFixture, window: WindowModel, projects: TabModel, remembered: TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["notes.txt"], in: "Documents/Projects")
        fixture.files(["plan.txt"], in: "Documents/Projects/Remembered")
        fixture.files(["later.txt"], in: "Documents/Projects/Later")
        let window = try await fixture.openWindow(at: "Documents/Projects/Remembered")
        let remembered = try #require(window.activeTab)
        try await eventuallyOnMain("the subfolder's view resolves") { remembered.resolvedView.resolution != nil }
        remembered.updateView { $0.setLayout(.list) }
        let rememberedEntry = try #require(remembered.resolvedView.context.flatMap { fixture.app.stores.viewSettings.entry(for: $0) })
        #expect(!rememberedEntry.patch.isEmpty, "the subfolder remembers its own view")
        let projects = window.openTab(at: fixture.location("Documents/Projects"), activate: true)
        fixture.attach(projects)
        try await fixture.waitUntilLoaded(projects)
        try await eventuallyOnMain("the folder's view resolves") { projects.resolvedView.resolution != nil }
        #expect(window.activeTab === projects)
        await fixture.perform(.viewLayoutTiles)
        #expect(projects.viewSettings.layout == .tiles)
        return (fixture, window, projects, remembered)
    }

    /// VIEWS-G249: Apply to Sub-folders asks "Apply these view settings to all folders inside
    /// “X”?" (German „Diese Ansichtseinstellungen auf alle Ordner in „X“ anwenden?“) with Apply
    /// as the default; Cancel changes nothing. Afterwards the remembered subfolder and a
    /// subfolder opened for the first time show the folder's preset; the folder itself keeps
    /// its own view.
    @Test func applyToSubfoldersAsksAndReachesRememberedAndNewSubfolders() async throws {
        let (fixture, window, projects, remembered) = try await subfolderSetup()
        #expect(fixture.state(.viewApplyToSubfolders).isEnabled)
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.applyToSubfoldersQuestion("Projects") == "Apply these view settings to all folders inside “Projects”?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.applyToSubfoldersQuestion("Projects") == "Diese Ansichtseinstellungen auf alle Ordner in „Projects“ anwenden?")
        }
        let before = fixture.app.stores.viewSettings.records
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.viewApplyToSubfolders) == .cancelled)
        #expect(fixture.app.stores.viewSettings.records == before, "Cancel changes nothing")

        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "apply") }
        let result = await LocalizationOverride.$language.withValue("de") { () async -> CommandResult in
            await fixture.perform(.viewApplyToSubfolders)
        }
        #expect(result == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(projects.titleInfo.baseTitle == "Projects")
        #expect(request.message == "Diese Ansichtseinstellungen auf alle Ordner in „Projects“ anwenden?")
        #expect(request.buttons.map(\.id) == ["apply", AlertButton.cancel.id])
        #expect(request.buttons.first?.role == .default)
        #expect(fixture.app.stores.viewSettings.records.subtreeRules.count == 1, "a rule for later-opened subfolders")

        // The remembered subfolder follows the preset.
        window.select(remembered)
        try await eventuallyOnMain("the remembered subfolder shows the preset") { remembered.viewSettings.layout == .tiles }
        // A subfolder opened for the first time shows it too.
        let later = window.openTab(at: fixture.location("Documents/Projects/Later"), activate: true)
        fixture.attach(later)
        try await fixture.waitUntilLoaded(later)
        try await eventuallyOnMain("the new subfolder shows the preset") { later.resolvedView.resolution != nil && later.viewSettings.layout == .tiles }
        // Outside the folder nothing changed.
        let documents = window.openTab(at: fixture.location("Documents"), activate: true)
        fixture.attach(documents)
        try await fixture.waitUntilLoaded(documents)
        try await eventuallyOnMain("the parent's view resolves") { documents.resolvedView.resolution != nil }
        #expect(documents.viewSettings.layout != .tiles, "the parent folder is not a subfolder")
    }

    /// VIEWS-G249: Apply to Sub-folders is undone by one Edit ▸ Undo: the subfolders' view records
    /// (the remembered subfolder's own view, the rule for later-opened ones) are those from before
    /// and the remembered subfolder shows its own view again.
    @Test func applyToSubfoldersIsUndoneByOneUndo() async throws {
        let (fixture, window, _, remembered) = try await subfolderSetup()
        let undoBefore = fixture.app.undo.undoActionName
        let before = fixture.app.stores.viewSettings.records
        #expect(before.subtreeRules.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "apply") }
        #expect(await fixture.perform(.viewApplyToSubfolders) == .performed)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .viewApplyToSubfolders), "Edit ▸ Undo Apply to Sub-folders")
        let applied = fixture.app.stores.viewSettings.records
        #expect(applied != before)
        #expect(applied.subtreeRules.count == 1)
        let rememberedContext = try #require(remembered.resolvedView.context)
        #expect(fixture.app.stores.viewSettings.entry(for: rememberedContext)?.patch.isEmpty == true, "the subfolder follows the rule")

        _ = await fixture.app.undo.undo()
        #expect(fixture.app.stores.viewSettings.records == before, "one undo restores every record the action replaced")
        #expect(fixture.app.undo.undoActionName == undoBefore)
        window.select(remembered)
        remembered.reloadView()
        try await eventuallyOnMain("the remembered subfolder shows its own view again") { remembered.viewSettings.layout == .list }
    }

    @Test func useAsDefaultsWithoutOptionKeepsTheTypeScope() async throws {
        let (fixture, _, _) = try await setup()
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "apply") }
        #expect(await fixture.perform(.viewApplyToFolders, surface: .pane) == .performed)
        #expect(fixture.app.undo.undoActionName == CommandTexts.actionName(of: .viewApplyToFolders))
        #expect(!fixture.dialogs.calls.contains { call in
            if case .showAlert(let request) = call { return request.message == CommandTexts.applyToAllFolderTypesQuestion }
            return false
        })
    }

    @Test func resetAllFoldersIsDestructiveWithCancelAsDefault() async throws {
        let (fixture, _, _) = try await setup()
        fixture.dialogs.alertResponse = { AlertResponse(buttonID: $0.buttons[0].id) }
        #expect(await fixture.perform(.viewResetAllFolders) == .cancelled, "the default button is Cancel")
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the alert")
            return
        }
        #expect(request.buttons.last?.role == .destructive)
        #expect(request.suppressionTitle != nil, "the check box for pinned folders")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "reset", suppressesFutureAlerts: true) }
        #expect(await fixture.perform(.viewResetAllFolders) == .performed)
    }

    @Test func folderViewCommandsNeedAFolderView() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: .home)
        #expect(!fixture.state(.viewApplyToFolders).isEnabled)
        #expect(!fixture.state(.viewAlwaysOpenInThisView).isEnabled)
    }

    // MARK: VIEWS-G231

    @Test func expandAndCollapseChangeTheExpandedFolders() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.viewLayoutDetails)
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(fixture.state(.viewExpandFolder).isEnabled)
        #expect(!fixture.state(.viewCollapseFolder).isEnabled)
        await fixture.perform(.viewExpandFolder)
        #expect(tab.expandedFolders == [fixture.id("Documents/Folder")])
        #expect(fixture.state(.viewCollapseFolder).isEnabled)
        await fixture.perform(.viewCollapseFolder)
        #expect(tab.expandedFolders.isEmpty)
        #expect(!fixture.state(.viewCollapseAllFolders).isEnabled, "nothing is expanded")
        await fixture.perform(.viewExpandFolder)
        #expect(fixture.state(.viewCollapseAllFolders).isEnabled)
        tab.selection.setSelection([], focus: nil)
        await fixture.perform(.viewCollapseAllFolders)
        #expect(tab.expandedFolders.isEmpty, "without a selected folder every folder collapses")
    }

    @Test func collapseAllFoldersForgetsTheExpandedDescendants() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.folder("Documents/Folder/Inner")
        await fixture.perform(.viewLayoutDetails)
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(await fixture.perform(.viewExpandAllSubfolders) == .performed)
        try await eventuallyOnMain("the child level is expanded") { tab.expandedFolders.contains(fixture.id("Documents/Folder/Inner")) }
        await fixture.perform(.viewCollapseAllFolders)
        #expect(tab.expandedFolders.isEmpty, "the folder and its descendants collapse")
    }

    @Test func expansionNeedsDetailsWithDisclosureTriangles() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.viewLayoutLargeIcons)
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(!fixture.state(.viewExpandFolder).isEnabled)
    }

    // MARK: D-17

    @Test func customizeCommandBarOpensTheSheet() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.viewCustomizeCommandBar)
        #expect(fixture.dialogs.callNames == ["customizeCommandBar"])
    }
}
