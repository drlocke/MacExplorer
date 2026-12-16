import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Terminal, fonts, Quick Actions and custom actions (CMD-028, CMD-155, CMD-195, CMD-253).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ToolsCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["Font.ttf", "Broken.otf", "build.command", "my file.txt", "photo.png"], in: "Downloads")
        fixture.folder("Downloads/Project")
        let window = try await fixture.openWindow(at: "Downloads")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: CMD-028, CMD-155

    @Test func openInTerminalUsesTheSelectedFolderOrTheCurrentOne() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.toolsOpenInTerminal)
        try await fixture.select(["Downloads/Project"], in: tab)
        await fixture.perform(.toolsOpenInTerminalTab)
        #expect(fixture.terminal.windows.map(\.folder.commandPath) == [fixture.folderURL("Downloads").commandPath])
        #expect(fixture.terminal.tabs.map(\.folder.commandPath) == [fixture.folderURL("Downloads/Project").commandPath])
        #expect(fixture.terminal.windows.first?.terminal == fixture.app.settings[AppSettings.Keys.integrationsTerminalApp])
    }

    /// DEV-128: with a file (or several items) selected, Open in Terminal opens the current folder.
    @Test func openInTerminalOnAFileUsesTheCurrentFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Downloads/my file.txt"], in: tab)
        #expect(fixture.state(.toolsOpenInTerminal).isEnabled, "a file opens its folder")
        #expect(await fixture.perform(.toolsOpenInTerminal) == .performed)
        try await fixture.select(["Downloads/my file.txt", "Downloads/Project"], in: tab)
        #expect(await fixture.perform(.toolsOpenInTerminalTab) == .performed)
        let downloads = fixture.folderURL("Downloads").commandPath
        #expect(fixture.terminal.windows.map(\.folder.commandPath) == [downloads])
        #expect(fixture.terminal.tabs.map(\.folder.commandPath) == [downloads], "several items: the current folder")
    }

    /// DEV-128: a single file outside a folder location (a search result) opens the file's folder.
    @Test func openInTerminalOnASearchResultUsesTheFilesFolder() async throws {
        let (fixture, _, _) = try await setup()
        let item = try #require(fixture.files(["result.txt"], in: "Downloads/Project").first)
        let context = CommandContext(app: fixture.app, surface: .contextMenu, targetKind: .file, clickedItem: item, items: [item])
        #expect(ToolsCommands.terminalFolder(in: context)?.commandPath == fixture.folderURL("Downloads/Project").commandPath)
    }

    @Test func runInTerminalQuotesTheScriptAndOffersSudo() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Downloads/build.command"], in: tab)
        #expect(fixture.state(.toolsRunInTerminal).isEnabled)
        await fixture.perform(.toolsRunInTerminal)
        await fixture.perform(.toolsRunInTerminalAsAdmin)
        let path = fixture.url("Downloads/build.command").commandPath
        #expect(fixture.terminal.commands.map(\.command) == ["'" + path + "'", "sudo '" + path + "'"])
        #expect(fixture.terminal.commands.first?.folder.commandPath == fixture.folderURL("Downloads").commandPath)
        try await fixture.select(["Downloads/my file.txt"], in: tab)
        #expect(fixture.state(.toolsRunInTerminal).isHidden, "not a script")
    }

    // MARK: CMD-253

    @Test func installFontCopiesValidFontsIntoTheUserFonts() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Downloads/Font.ttf"], in: tab)
        #expect(fixture.state(.toolsInstallFont).isEnabled)
        #expect(await fixture.perform(.toolsInstallFont) == .performed)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(sources == [fixture.url("Downloads/Font.ttf")])
        #expect(destination.commandPath == fixture.home + "/Library/Fonts", "the test home")
        await fixture.perform(.toolsInstallFontForAllUsers)
        guard case .copy(_, let shared)? = fixture.lastIntent else { return }
        #expect(shared.commandPath == "/Library/Fonts", "the engine asks for the administrator")
        try await fixture.select(["Downloads/my file.txt"], in: tab)
        #expect(fixture.state(.toolsInstallFont).isHidden)
    }

    @Test func anInvalidFontCopiesNothing() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.tools.state.update { $0.invalidFonts = ["Broken.otf"] }
        try await fixture.select(["Downloads/Broken.otf"], in: tab)
        await fixture.perform(.toolsInstallFont)
        #expect(fixture.jobs.intents.isEmpty)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the alert")
            return
        }
        #expect(request.message == CommandTexts.invalidFont("Broken.otf"))
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.invalidFont("X") == "“X” is not a valid font file.") }
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.invalidFont("X") == "„X“ ist keine gültige Schriftdatei.") }
    }

    // MARK: CMD-195

    @Test func quickActionsListShortcutsWorkflowsAndCustomActions() async throws {
        let (fixture, _, tab) = try await setup()
        let workflow = AutomatorWorkflow(url: URL(filePath: "/tmp/Services/Resize.workflow"), name: "Resize", acceptedContentTypes: ["public.item"])
        fixture.quickActions.state.update { $0.menu = QuickActionMenu(shortcuts: [ShortcutInfo(name: "Upload")], workflows: [workflow]) }
        let action = fixture.app.stores.customActions.add(name: "Print Paths", command: .shell(template: "printf '%s\\n' %F"))
        try await fixture.select(["Downloads/my file.txt"], in: tab)
        let entries = await fixture.handlers.menus.entries(for: .quickActions, parent: .toolsQuickActions, in: fixture.context())
        let titled = entries.filter { $0.kind == .item }
        #expect(titled.map(\.title).prefix(3) == ["Upload", "Resize", "Print Paths"])
        #expect(titled.first?.payload == .string(ToolsCommands.QuickActionPayload.shortcut + "Upload"))
        #expect(titled[2].payload == .string(ToolsCommands.QuickActionPayload.custom + action.id.uuidString))
    }

    @Test func aShortcutRunsWithTheSelection() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Downloads/my file.txt", "Downloads/photo.png"], in: tab)
        await fixture.perform(.toolsQuickActions, payload: .string(ToolsCommands.QuickActionPayload.shortcut + "Upload"))
        await fixture.perform(.toolsQuickActions, payload: .url(URL(filePath: "/tmp/Services/Resize.workflow")))
        #expect(fixture.quickActions.calls == ["shortcut:Upload:2", "workflow:Resize:2"])
    }

    @Test func customShellActionsQuoteEveryPathAndReportFailures() async throws {
        let (fixture, _, tab) = try await setup()
        let action = fixture.app.stores.customActions.add(name: "Print Paths", command: .shell(template: "printf '%s\\n' %F"))
        try await fixture.select(["Downloads/my file.txt", "Downloads/photo.png"], in: tab)
        #expect(fixture.state(.toolsCustomActions, payload: .string(action.id.uuidString)).isEnabled)
        await fixture.perform(.toolsCustomActions, payload: .string(action.id.uuidString))
        let call = try #require(fixture.quickActions.calls.first)
        #expect(call.hasPrefix("custom:Print Paths:"))
        #expect(call.contains("'" + fixture.url("Downloads/my file.txt").commandPath + "'"), "shell-quoted")
        fixture.quickActions.state.update { $0.failure = ExplorerError(.processFailed(exitStatus: 3)) }
        await fixture.perform(.toolsQuickActions, payload: .string(ToolsCommands.QuickActionPayload.custom + action.id.uuidString))
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the failure alert")
            return
        }
        #expect(request.message == QuickActionService.failureText(for: ExplorerError(.processFailed(exitStatus: 3)), actionName: "Print Paths").message)
    }

    @Test func customActionsFollowTheirFilterAndApproval() async throws {
        let (fixture, _, tab) = try await setup()
        let store = fixture.app.stores.customActions
        let imagesOnly = store.add(name: "Optimize", contentTypes: ["public.image"], command: .shell(template: "true"))
        try await fixture.select(["Downloads/my file.txt"], in: tab)
        #expect(await fixture.handlers.menus.entries(for: .customActions, parent: .toolsCustomActions, in: fixture.context()).isEmpty)
        #expect(!fixture.state(.toolsCustomActions).isEnabled)
        try await fixture.select(["Downloads/photo.png"], in: tab)
        #expect(await fixture.handlers.menus.entries(for: .customActions, parent: .toolsCustomActions, in: fixture.context()).map(\.title) == ["Optimize"])
        store.setEnabled(false, for: imagesOnly.id)
        #expect(!fixture.state(.toolsCustomActions, payload: .string(imagesOnly.id.uuidString)).isEnabled)
        #expect(await fixture.perform(.toolsCustomActions, payload: .string(imagesOnly.id.uuidString)) == .unavailable)
    }

    @Test func editCustomActionsOpensTheIntegrationsSettings() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.toolsEditCustomActions)
        guard case .showSettings(let tab)? = fixture.dialogs.calls.last else {
            Issue.record("expected Settings")
            return
        }
        #expect(tab == .integrations)
    }
}

/// Security, Dock, Rosetta, Uninstall, the AI actions, Folder Actions and the launchers (DEV-008,
/// DEV-130, DEV-135, DEV-136, DEV-170, DEV-190, D-54, MAC-G090).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ToolsCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["Report.pdf", "notes.txt", "photo.jpg"], in: "Documents")
        fixture.folder("Documents/Watched")
        fixture.folder("Applications/Editor.app")
        fixture.folder("Documents/Tool.app")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: DEV-008

    @Test func theSystemLaunchersOpenTheirPanesAndApps() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.toolsDiskUtility)
        await fixture.perform(.toolsStorageSettings)
        await fixture.perform(.toolsActivityMonitor)
        #expect(fixture.systemLinks.opened.current == [
            "app:" + SystemApp.diskUtility.rawValue, "pane:" + SystemSettingsPane.storage.rawValue, "app:" + SystemApp.activityMonitor.rawValue,
        ])
        fixture.environment.systemLinks = nil
        #expect(!fixture.state(.toolsDiskUtility).isEnabled)
    }

    // MARK: DEV-130

    @Test func theIntelligenceMenuOffersTheActionsOfTheSelection() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/photo.jpg"], in: tab)
        #expect(fixture.state(.toolsIntelligenceMenu).isEnabled)
        #expect(fixture.state(.imageRemoveBackground).isEnabled && fixture.state(.imageBlurBackground).isEnabled)
        #expect(fixture.state(.imageVisualLookUp).isEnabled)
        #expect(!fixture.state(.toolsSummarize).isEnabled, "an image")
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        #expect(fixture.state(.toolsSummarize).isEnabled && fixture.state(.toolsAskAboutFile).isEnabled)
        try await fixture.set([.summarize], for: AppSettings.Keys.integrationsAiDisabledActions)
        #expect(!fixture.state(.toolsSummarize).isEnabled)
        #expect(fixture.state(.toolsAskAboutFile).isEnabled, "only the disabled action goes")
        try await fixture.set(false, for: AppSettings.Keys.integrationsAiEnabled)
        #expect(!fixture.state(.toolsIntelligenceMenu).isEnabled)
    }

    @Test func anUnavailableModelHidesTheTextActions() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.ai.availabilityState.update { $0 = .unavailable(.appleIntelligenceNotEnabled) }
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        #expect(!fixture.state(.toolsSummarize).isEnabled)
        #expect(!fixture.state(.toolsIntelligenceMenu).isEnabled)
    }

    // MARK: DEV-135, DEV-136

    @Test func summarizeShowsTheSummaryWithCopy() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "copy") }
        #expect(await fixture.perform(.toolsSummarize) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the summary")
            return
        }
        #expect(request.message == CommandTexts.summaryTitle("Report.pdf"))
        #expect(request.informativeText?.hasPrefix("Short summary of Report.pdf") == true)
        #expect(fixture.testPasteboard.pasteboard.string(forType: .string)?.hasPrefix("Short summary") == true)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.textCopied)
    }

    /// DEV-135: Summarize opens the app's panel, which offers the download of a cloud-only
    /// document, streams the summary and has [Copy] and [Save as Text…]; nothing is collected
    /// into an alert. A declined download cancels.
    @Test func summarizeOpensTheAppsStreamingPanel() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        fixture.panels.sheets.summarize = .completed
        #expect(await fixture.perform(.toolsSummarize) == .performed)
        #expect(fixture.panels.sheets.summarizedDocuments.map(\.lastPathComponent) == ["Report.pdf"])
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        fixture.panels.sheets.summarize = .cancelled
        #expect(await fixture.perform(.toolsSummarize) == .cancelled)
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
    }

    @Test func createFAQAsksTheModelAndAskAboutFileOpensThePanel() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/notes.txt"], in: tab)
        await fixture.perform(.toolsCreateFAQ)
        #expect(fixture.ai.questions.current == [ToolsCommands.faqPrompt])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.message == CommandTexts.faqTitle("notes.txt"))
        #expect(request.informativeText?.hasPrefix("Q1 A1") == true)
        await fixture.perform(.toolsAskAboutFile)
        #expect(fixture.panels.calls == ["ask:notes.txt"])
    }

    // MARK: DEV-170, D-54

    @Test func checkSecurityShowsTheReport() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        await fixture.perform(.toolsCheckSecurity)
        #expect(fixture.tools.calls == ["security:Report.pdf"])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.message == CommandTexts.securityTitle("Report.pdf"))
        #expect(request.informativeText?.isEmpty == false)
    }

    @Test func addToDockConfirmsAndReportsAnExistingItem() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Watched"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.toolsAddToDock) == .cancelled)
        #expect(fixture.tools.calls.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "add") }
        fixture.tools.state.update { $0.dockOutcome = .alreadyInDock }
        await fixture.perform(.toolsAddToDock)
        #expect(fixture.tools.calls == ["dock:Watched"])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.alreadyInDock("Watched"))
    }

    // MARK: DEV-190

    @Test func uninstallIsOfferedForAppsInApplicationsFolders() async throws {
        let (fixture, _, _) = try await setup()
        let window = try await fixture.openWindow(at: "Applications")
        try await fixture.select(["Applications/Editor.app"], in: window.activeTab)
        let state = fixture.state(.toolsUninstallApp)
        #expect(state.title == .selection(.name("Editor")))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "uninstall") }
        #expect(await fixture.perform(.toolsUninstallApp) == .performed)
        guard case .moveToTrash(let items, _)? = fixture.lastIntent else {
            Issue.record("expected Move to Trash")
            return
        }
        #expect(items.map(\.commandPath) == [fixture.url("Applications/Editor.app").commandPath])
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.buttons.first?.role == .destructive)
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.uninstallAppQuestion("Editor") == "„Editor“ deinstallieren?") }
    }

    @Test func uninstallIsHiddenOutsideApplications() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Tool.app"], in: tab)
        #expect(fixture.state(.toolsUninstallApp).isHidden)
    }

    // MARK: MAC-G090

    @Test func folderActionsSetupTargetsTheFolder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/Watched"], in: tab)
        await fixture.perform(.toolsFolderActionsSetup)
        let background = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folderBackground)
        await fixture.app.dispatcher.perform(.toolsFolderActionsSetup, in: background)
        #expect(fixture.tools.calls == ["folderActions:Watched", "folderActions:Documents"])
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .toolsFolderActionsSetup) == "Ordneraktionen konfigurieren\u{00A0}…")
        }
    }

    @Test func folderActionsSetupIsHiddenWithoutTheSetupApp() async throws {
        let (fixture, _, _) = try await setup()
        fixture.environment.tools = RecordingToolServices(folderActionsSetupURL: nil)
        #expect(fixture.state(.toolsFolderActionsSetup).isHidden)
    }

    // MARK: CMD-044, D-10

    /// NAV-064, B.1.4: the sheet names what is cleared and kept and the footnote (en and de).
    @Test func clearHistorySheetNamesWhatIsClearedAndKept() async throws {
        let english = LocalizationOverride.withLanguage("en") { ToolsCommands.clearHistoryConfirmation }
        let detail = try #require(english.informativeText)
        for part in ["recent files", "frequent folders", "address bar", "search history", "Recent Folders", "Dock menu",
                     "Move To, Copy To and Extract To", "closed tabs and windows", "Kept: pinned folders, favorites, tags, saved searches",
                     "Back and Forward history of open tabs", "Other apps keep their own recent items."] {
            #expect(detail.contains(part), "\(part)")
        }
        let german = LocalizationOverride.withLanguage("de") { ToolsCommands.clearHistoryConfirmation }
        let deutsch = try #require(german.informativeText)
        for part in ["zuletzt verwendete Dateien", "Adressleiste", "Suchverlauf", "Benutzte Ordner", "Dock-Menü", "Verschieben nach",
                     "Erhalten bleiben: angeheftete Ordner, Favoriten, Tags, gespeicherte Suchen", "Andere Apps behalten"] {
            #expect(deutsch.contains(part), "\(part)")
        }
        #expect(english.buttons.map(\.id) == ["cancel", "clear"])
        #expect(english.buttons.last?.role == .destructive)
    }

    /// NAV-064: ⌥-click skips the confirmation.
    @Test func optionClickClearsHistoryWithoutTheSheet() async throws {
        let (fixture, _, _) = try await setup()
        _ = fixture.app.stores.addressHistory.record("~/Documents", resolvedTarget: fixture.home + "/Documents")
        #expect(await fixture.perform(.toolsClearHistory, surface: .menuBar, modifiers: [.option]) == .performed)
        #expect(fixture.app.stores.addressHistory.entries.isEmpty)
        #expect(!fixture.dialogs.calls.contains { $0.name == "showAlert" })
    }

    @Test func clearHistoryAsksAndClears() async throws {
        let (fixture, _, _) = try await setup()
        _ = fixture.app.stores.addressHistory.record("~/Documents", resolvedTarget: fixture.home + "/Documents")
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.toolsClearHistory) == .cancelled)
        #expect(!fixture.app.stores.addressHistory.entries.isEmpty)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "clear") }
        #expect(await fixture.perform(.toolsClearHistory) == .performed)
        #expect(fixture.app.stores.addressHistory.entries.isEmpty)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else { return }
        #expect(request.message == CommandTexts.clearHistoryQuestion)
        #expect(request.buttons.first?.id == "cancel", "Cancel is the default (D-10)")
    }

    /// PANE-032, PANE-162: About This Mac opens MacExplorer's This Mac Properties window, the
    /// same window Properties on This Mac opens.
    @Test func aboutThisMacOpensTheThisMacProperties() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.toolsAboutThisMac).isEnabled)
        #expect(await fixture.perform(.toolsAboutThisMac) == .performed)
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the Properties window")
            return
        }
        #expect(request.items.isEmpty)
        #expect(request.location == .thisMac)
        #expect(!fixture.systemLinks.opened.current.contains("pane:" + SystemSettingsPane.about.rawValue), "not System Settings")
    }

    @Test func defaultAppsOpensThePanel() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.toolsDefaultApps)
        #expect(fixture.panels.calls == ["defaultApps"])
    }

    @Test func everyLauncherOpensItsPaneOrApp() async throws {
        let (fixture, _, _) = try await setup()
        for (command, pane) in ToolsCommands.settingsPanes.sorted(by: { $0.key < $1.key }) {
            #expect(fixture.state(command).isEnabled, "\(command)")
            await fixture.perform(command)
            #expect(fixture.systemLinks.opened.current.last == "pane:" + pane.rawValue, "\(command)")
        }
        for (command, systemApp) in ToolsCommands.systemApps.sorted(by: { $0.key < $1.key }) {
            #expect(fixture.state(command).isEnabled, "\(command)")
            await fixture.perform(command)
            #expect(fixture.systemLinks.opened.current.last == "app:" + systemApp.rawValue, "\(command)")
        }
    }

    @Test func openUsingRosettaIsOfferedForAppsOnAppleSilicon() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Report.pdf"], in: tab)
        #expect(fixture.state(.toolsOpenUsingRosetta).isHidden, "not an app")
        try await fixture.select(["Documents/Tool.app"], in: tab)
        #if arch(arm64)
        #expect(fixture.state(.toolsOpenUsingRosetta).isEnabled)
        #expect(await fixture.perform(.toolsOpenUsingRosetta) == .performed)
        #expect(fixture.tools.calls.last == "rosetta:Tool.app")
        #else
        #expect(fixture.state(.toolsOpenUsingRosetta).isHidden, "Intel Macs run every app natively")
        #endif
    }
}
