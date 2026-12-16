import AppKit
import ExplorerCore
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

/// About MacExplorer (D-62).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct AboutPanelTests {
    @Test func thePanelShowsNameVersionAndBuildButNoCopyright() throws {
        let temp = try TemporaryDirectory(prefix: "AboutPanelTests")
        let bundleURL = try temp.createFolder("Fake.app/Contents")
        let plist: [String: Any] = ["CFBundleName": "MacExplorer", "CFBundleShortVersionString": "1.2", "CFBundleVersion": "345",
                                    "CFBundleIdentifier": "de.macexplorer.tests.about"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: bundleURL.appending(component: "Info.plist"))
        let bundle = try #require(Bundle(url: temp.url("Fake.app")))
        let options = AboutPanel.options(for: bundle)
        #expect(options[.applicationName] as? String == "MacExplorer")
        #expect(options[.applicationVersion] as? String == "1.2")
        #expect(options[.version] as? String == "345")
        #expect((options[.credits] as? NSAttributedString)?.length == 0)
        #expect(options.keys.contains { $0.rawValue.lowercased().contains("copyright") } == false)
        #expect(inLanguageSync("en") { AboutPanel.versionLine(for: bundle) } == "Version 1.2 (345)")
    }
}

/// Help ▸ Shortcut Diagnostics… (MENUS-G3).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct ShortcutDiagnosticsWindowTests {
    @Test func theTableListsEveryBindingAndFilters() async throws {
        let fixture = try await DialogFixture.make()
        let model = ShortcutDiagnosticsModel(registry: fixture.app.keyBindings)
        let all = model.rows
        #expect(all.count >= fixture.app.keyBindings.diagnostics().count)
        #expect(all.contains { $0.command == .editCopy })
        model.searchText = "zzzz-none"
        #expect(model.rows.isEmpty)
        model.searchText = ""
        model.showsProblemsOnly = true
        #expect(model.rows.allSatisfy { !$0.status.isOK })
        #expect(ShortcutDiagnosticsModel.statusText(.ok) == "✓")
    }

    @Test func thePressAKeyFieldReportsTheKeyAndItsCommand() async throws {
        let fixture = try await DialogFixture.make()
        let presenter = RecordingWindowPresenter()
        let controller = ShortcutDiagnosticsWindowController(model: ShortcutDiagnosticsModel(registry: fixture.app.keyBindings),
                                                             pasteboard: fixture.testPasteboard.pasteboard, presenter: presenter)
        #expect(inLanguageSync("en") { controller.model.keyPressLines } == [inLanguageSync("en") { KeyBindingRegistry.pressKeyPlaceholder }])
        controller.show()
        #expect(controller.isShown)
        inLanguageSync("en") { controller.keyPressed(keyEvent("c", keyCode: 8, modifiers: .command)) }
        let report = try #require(controller.model.lastKeyPress)
        #expect(report.physicalChord.keyCode == 8)
        let lines = inLanguageSync("en") { controller.model.keyPressLines }
        #expect(lines.first == "Key code: 8")
        #expect(lines.contains { $0.hasPrefix("Modifiers: ⌘") })
        controller.copyPressed(nil)
        let copied = try #require(fixture.testPasteboard.pasteboard.string(forType: .string))
        #expect(copied.contains("\t"))
        #expect(controller.shownRows.count == controller.model.rows.count)
    }

    @Test func controlCharactersAreWrittenOut() {
        #expect(ShortcutDiagnosticsModel.visible("\u{1b}") == "U+001B")
        #expect(ShortcutDiagnosticsModel.visible(nil) == "–")
        #expect(ShortcutDiagnosticsModel.visible("ö") == "ö")
    }
}

/// Onboarding actions that record what the user clicked.
@MainActor
final class RecordingOnboardingActions: OnboardingActions {
    var fullDiskAccess: PrivacyAccessStatus = .denied
    var defaultFileManager = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: nil, fileViewerIsMacExplorer: false)
    var loginItem: LoginItemStatus = .disabled
    var makeDefaultError: ExplorerError?
    var shortcut: String? = "⌥⌘E"
    private(set) var calls: [String] = []

    func fullDiskAccessStatus() async -> PrivacyAccessStatus { fullDiskAccess }
    func openFullDiskAccessSettings() async { calls.append("privacy") }
    func importFinderFavorites() async { calls.append("import") }
    func defaultFileManagerStatus() async -> DefaultFileViewerStatus { defaultFileManager }
    func makeDefaultFileViewer() async throws(ExplorerError) {
        calls.append("makeDefault")
        if let makeDefaultError { throw makeDefaultError }
        defaultFileManager = DefaultFileViewerStatus(folderHandler: .thisCopy, fileViewer: "de.macexplorer.MacExplorer", fileViewerIsMacExplorer: true)
    }
    func loginItemStatus() async -> LoginItemStatus { loginItem }
    func openAtLogin() async throws(ExplorerError) {
        calls.append("login")
        loginItem = .enabled
    }
    func globalShortcutDisplay() -> String? { shortcut }
    func showGlobalShortcutSettings() { calls.append("shortcutSettings") }
    var scope: AppSettings.SearchDefaultScope = .currentFolder
    var finderScope: AppSettings.SearchDefaultScope?
    var scopeIsManaged = false
    func defaultSearchScope() -> AppSettings.SearchDefaultScope { scope }
    func setDefaultSearchScope(_ scope: AppSettings.SearchDefaultScope) {
        calls.append("scope:\(scope.rawValue)")
        self.scope = scope
    }
    func finderSearchScope() -> AppSettings.SearchDefaultScope? { finderScope }
    func isDefaultSearchScopeManaged() -> Bool { scopeIsManaged }
    var finderSidebarReadable = true
    var launchIssue: LaunchLocationIssue?
    func canImportFinderFavorites() async -> Bool {
        calls.append("probeSidebar")
        return finderSidebarReadable
    }
    func launchLocationIssue() async -> LaunchLocationIssue? { launchIssue }
}

/// The onboarding (DEV-199, DEV-192, D-09, MAC-G030).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct OnboardingTests {
    @Test func nothingChangesWithoutAClickAndSkippedStepsCountAsSeen() async throws {
        let actions = RecordingOnboardingActions()
        let model = OnboardingModel(request: OnboardingRequest(steps: OnboardingStep.allCases, fullDiskAccess: .denied), actions: actions)
        await model.refresh()
        #expect(actions.calls.isEmpty)
        #expect(model.step == .welcome)
        #expect(inLanguageSync("en") { model.progressText } == "Step 1 of 7", "six steps and the Searching page")
        model.next()
        #expect(model.step == .fullDiskAccess)
        #expect(!model.isStepSatisfied)
        await model.performAction()
        #expect(actions.calls == ["privacy"])
        actions.fullDiskAccess = .granted
        await model.refresh()
        #expect(model.isStepSatisfied)
        #expect(inLanguageSync("en") { model.statusLine } == "MacExplorer has Full Disk Access.")
        model.next()
        #expect(model.step == .finderSidebarImport)
        model.next()
        #expect(model.page == .searching)
        model.next()
        #expect(actions.calls == ["privacy"], "an unchanged choice writes nothing")
        #expect(model.step == .defaultFileViewer)
        await model.performAction()
        #expect(actions.calls.last == "makeDefault")
        #expect(model.isStepSatisfied)
        #expect(model.actionTitle == nil)
        model.next()
        await model.performAction()
        #expect(actions.calls.last == "login")
        model.next()
        #expect(model.step == .globalShortcut)
        #expect(model.isLastStep)
        #expect(inLanguageSync("en") { model.lines.first } == "Press ⌥⌘E in any app to open a new MacExplorer window, like Windows+E.")
        model.next()
        #expect(model.result.completedSteps == OnboardingStep.allCases)
    }

    @Test func aFailedActionShowsItsError() async throws {
        let actions = RecordingOnboardingActions()
        actions.makeDefaultError = ExplorerError(.accessDenied)
        let model = OnboardingModel(request: OnboardingRequest(steps: [.defaultFileViewer]), actions: actions)
        await model.performAction()
        #expect(model.lastError != nil)
        #expect(!model.completed.contains(.defaultFileViewer))
    }

    @Test func theWindowEndsWithTheStepsSoFarWhenClosed() async throws {
        let actions = RecordingOnboardingActions()
        let presenter = RecordingWindowPresenter()
        let model = OnboardingModel(request: OnboardingRequest(steps: [.welcome, .launchAtLogin, .globalShortcut]), actions: actions)
        let controller = OnboardingWindowController(model: model, presenter: presenter)
        let task = Task { await controller.run() }
        try await eventuallyOnMain { controller.isShown }
        #expect(controller.backButton.isHidden)
        #expect(controller.skipButton.isHidden)
        controller.continuePressed(nil)
        #expect(model.step == .launchAtLogin)
        #expect(!controller.actionButton.isHidden)
        controller.skipPressed(nil)
        #expect(model.step == .globalShortcut)
        #expect(!model.pages.contains(.searching), "the Searching page follows the Finder sidebar import")
        #expect(controller.windowShouldClose(controller.window) == false)
        let result = await task.value
        #expect(result.completedSteps == [.welcome, .launchAtLogin])
        #expect(!controller.isShown)
        #expect(actions.calls.isEmpty)
    }
}

/// The onboarding's Finder sidebar step is skipped when the sidebar can't be read (MAC-G030),
/// and Make Default is not offered by a copy on a disk image (MAC-G077).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct OnboardingIntegrationTests {
    @Test func anUnreadableFinderSidebarSkipsTheImportPageButKeepsSearching() async throws {
        let actions = RecordingOnboardingActions()
        actions.finderSidebarReadable = false
        let model = OnboardingModel(request: OnboardingRequest(steps: [.welcome, .finderSidebarImport, .globalShortcut]), actions: actions)
        #expect(model.pages == [.step(.welcome), .step(.finderSidebarImport), .searching, .step(.globalShortcut)])
        await model.prepare()
        #expect(model.pages == [.step(.welcome), .searching, .step(.globalShortcut)], "the import page is left out")
        #expect(inLanguageSync("en") { model.progressText } == "Step 1 of 3")
        model.next()
        #expect(model.page == .searching)
        model.next()
        model.next()
        #expect(!model.result.completedSteps.contains(.finderSidebarImport), "a skipped import is offered again later")
        #expect(!actions.calls.contains("import"), "nothing is imported")
    }

    @Test func aReadableSidebarKeepsThePageAndAFailedProbeNeverShowsIt() async throws {
        let readable = RecordingOnboardingActions()
        let model = OnboardingModel(request: OnboardingRequest(steps: [.finderSidebarImport, .globalShortcut]), actions: readable)
        await model.prepare()
        #expect(model.step == .finderSidebarImport)
        #expect(readable.calls == ["probeSidebar"])

        let unreadable = RecordingOnboardingActions()
        unreadable.finderSidebarReadable = false
        let skipping = OnboardingModel(request: OnboardingRequest(steps: [.finderSidebarImport, .globalShortcut]), actions: unreadable)
        let presenter = RecordingWindowPresenter()
        let controller = OnboardingWindowController(model: skipping, presenter: presenter)
        let task = Task { await controller.run() }
        try await eventuallyOnMain("the window appears") { controller.isShown }
        #expect(skipping.page == .searching, "the window opens on the next page, never on the import page")
        #expect(controller.titleLabel.stringValue == skipping.title)
        controller.finish()
        let result = await task.value
        #expect(result.completedSteps.isEmpty)
    }

    @Test func theCoordinatorAsksTheAppsProbe() async throws {
        let fixture = try await CoordinatorFixture.make()
        let presenter = RecordingWindowPresenter()
        let services = DialogCoordinator.Services(host: fixture.base.host, browserWindow: { _ in nil }, windowPresenter: presenter,
                                                  propertiesDataSource: FakePropertiesDataSource(), settingsSystem: RecordingSettingsSystemServices(),
                                                  archiveTemporaryRoot: fixture.base.temp.url("archives"), finderFavoritesAvailable: { false })
        let coordinator = DialogCoordinator(app: fixture.base.app, environment: fixture.base.environment, services: services)
        let task = Task { await coordinator.showOnboarding(OnboardingRequest(steps: [.welcome, .finderSidebarImport, .globalShortcut])) }
        try await eventuallyOnMain("the onboarding is shown") { coordinator.onboardingWindow?.isShown == true }
        let controller = try #require(coordinator.onboardingWindow)
        #expect(!controller.model.pages.contains(.step(.finderSidebarImport)))
        #expect(controller.model.pages.contains(.searching))
        controller.finish()
        _ = await task.value
    }

    @Test func aCopyOnADiskImageOffersNoMakeDefault() async throws {
        let actions = RecordingOnboardingActions()
        actions.launchIssue = .readOnlyVolume
        let model = OnboardingModel(request: OnboardingRequest(steps: [.defaultFileViewer]), actions: actions)
        await model.refresh()
        #expect(model.actionTitle == nil, "no [Make Default]")
        #expect(inLanguageSync("en") { model.statusLine }
            == "MacExplorer is running from a disk image or a temporary location. Move it to the Applications folder to make it the default file manager.")
        await model.performAction()
        #expect(!actions.calls.contains("makeDefault"), "no system default changes")
        #expect(!model.completed.contains(.defaultFileViewer))
    }

    @Test func theTitleTakesTheSystemTitleStyleAndTheAppTextSize() async throws {
        let fixture = try await CoordinatorFixture.make()
        let reference = OnboardingWindowController(model: OnboardingModel(request: OnboardingRequest(steps: [.welcome]), actions: RecordingOnboardingActions()),
                                                   presenter: RecordingWindowPresenter())
        let design = try #require(reference.titleLabel.font?.pointSize)
        #expect(design == NSFontDescriptor.preferredFontDescriptor(forTextStyle: .title1).pointSize, "no literal size (A11Y-G083)")
        try await fixture.base.set(1.5, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { fixture.base.environment.textScaling.factor == 1.5 }
        let coordinator = fixture.coordinator
        let task = Task { await coordinator.showOnboarding(OnboardingRequest(steps: [.welcome])) }
        try await eventuallyOnMain("the onboarding is shown") { coordinator.onboardingWindow?.isShown == true }
        let controller = try #require(coordinator.onboardingWindow)
        #expect(controller.titleLabel.font?.pointSize == DialogTextScaling.scaledSize(design, factor: 1.5))
        controller.finish()
        _ = await task.value
    }
}

/// The Searching page of the onboarding (SEARCH-G006).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct OnboardingSearchingTests {
    @Test func theSearchingPageOffersBothChoicesAndShowsFindersSetting() async throws {
        let actions = RecordingOnboardingActions()
        actions.finderScope = .currentFolder
        let model = OnboardingModel(request: OnboardingRequest(steps: [.welcome, .finderSidebarImport, .globalShortcut]), actions: actions)
        let controller = inLanguageSync("en") { OnboardingWindowController(model: model, presenter: RecordingWindowPresenter()) }
        model.next()
        model.next()
        #expect(model.page == .searching)
        inLanguageSync("en") { controller.update() }
        #expect(controller.titleLabel.stringValue == "Searching")
        #expect(controller.searchWindowsRadio.title == "Like Windows File Explorer: search the current folder and its subfolders")
        #expect(controller.searchFinderRadio.title == "Like Finder: search This Mac")
        #expect(controller.searchWindowsRadio.state == .on, "the Windows behaviour is preselected")
        #expect(controller.statusLabel.stringValue == "Your current Finder setting: Search the Current Folder")
        #expect(!controller.skipButton.isHidden, "the page is skippable")
        #expect(actions.calls.isEmpty, "MacExplorer's value stays until the user chooses")
        controller.searchFinderRadio.performClick(nil)
        #expect(model.searchChoice == .thisMac)
        controller.continuePressed(nil)
        #expect(actions.calls == ["scope:thisMac"])
        #expect(model.step == .globalShortcut)
        #expect(inLanguageSync("de") { loc("onboarding.searching.title") } == "Suchen")
        #expect(inLanguageSync("de") { loc("onboarding.searching.windows") } == "Wie im Windows-Explorer: den aktuellen Ordner und seine Unterordner durchsuchen")
        #expect(inLanguageSync("de") { loc("onboarding.searching.finder") } == "Wie im Finder: diesen Mac durchsuchen")
        #expect(inLanguageSync("de") { model.finderSettingLine }?.hasPrefix("Deine aktuelle Finder-Einstellung: ") == true)
    }

    @Test func skippingKeepsTheScopeAndAManagedScopeDisablesTheChoices() async throws {
        let actions = RecordingOnboardingActions()
        actions.scopeIsManaged = true
        let model = OnboardingModel(request: OnboardingRequest(steps: [.finderSidebarImport, .globalShortcut]), actions: actions)
        let controller = OnboardingWindowController(model: model, presenter: RecordingWindowPresenter())
        model.next()
        controller.update()
        #expect(model.page == .searching)
        #expect(!controller.searchWindowsRadio.isEnabled)
        #expect(!controller.searchFinderRadio.isEnabled)
        #expect(!controller.searchManagedNote.isHidden)
        model.searchChoice = .thisMac
        controller.continuePressed(nil)
        #expect(actions.calls.isEmpty, "a managed scope is never written")
        let unmanaged = RecordingOnboardingActions()
        let skipping = OnboardingModel(request: OnboardingRequest(steps: [.finderSidebarImport, .globalShortcut]), actions: unmanaged)
        skipping.next()
        skipping.searchChoice = .thisMac
        skipping.skip()
        #expect(unmanaged.calls.isEmpty, "Skip keeps the stored scope")
        #expect(skipping.step == .globalShortcut)
    }
}
