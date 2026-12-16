import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The Tools commands (CMD-028, CMD-155, CMD-171, CMD-194, CMD-195, CMD-253, DEV-130 … DEV-137,
/// DEV-151, DEV-170, DEV-188, DEV-190, MAC-G009, MAC-G090, MAC-G091, D-54, D-56): Open in
/// Terminal (and in a new tab), Run in Terminal (as Administrator), Install Font (for All
/// Users…), Check Security…, Open Using Rosetta, Add to Dock, Uninstall “App”…, the AI Actions,
/// Quick Actions ▸ and Custom Actions ▸, Edit Custom Actions…, Folder Actions Setup…, the System ▸
/// launchers, Default Apps… and Clear History…. The Libraries ▸ commands are
/// ``LibraryCommands``.
final class ToolsCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The System Settings pane of each launcher. About This Mac opens MacExplorer's own This Mac
    /// Properties window (PANE-032, PANE-162) and falls back to System Settings ▸ About only
    /// without a dialog presenter.
    static let settingsPanes: [CommandID: SystemSettingsPane] = [
        .toolsPrintersAndScanners: .printersAndScanners, .toolsSharingSettings: .sharing, .toolsStorageSettings: .storage,
    ]

    /// The system app of each launcher.
    static let systemApps: [CommandID: SystemApp] = [
        .toolsSystemSettings: .systemSettings, .toolsDiskUtility: .diskUtility, .toolsActivityMonitor: .activityMonitor,
    ]

    /// The payload prefixes of Quick Actions ▸ items.
    enum QuickActionPayload {
        static let shortcut = "shortcut:"
        static let custom = "custom:"
        static let markup = "markup"
    }

    /// The prompt of Create FAQ (the model answers in the app language).
    static let faqPrompt = "Create an FAQ for this document: the five most important questions a reader might ask, each with a short answer."

    var commandIDs: [CommandID] {
        [.toolsOpenInTerminal, .toolsOpenInTerminalTab, .toolsRunInTerminal, .toolsRunInTerminalAsAdmin, .toolsInstallFont,
         .toolsInstallFontForAllUsers, .toolsCheckSecurity, .toolsOpenUsingRosetta, .toolsAddToDock, .toolsUninstallApp, .toolsIntelligenceMenu,
         .toolsSummarize, .toolsCreateFAQ, .toolsAskAboutFile, .toolsQuickActions, .toolsCustomActions, .toolsEditCustomActions,
         .toolsFolderActionsSetup, .toolsSystemMenu, .toolsDefaultApps, .toolsClearHistory, .toolsAboutThisMac]
            + Array(Self.settingsPanes.keys).sorted() + Array(Self.systemApps.keys).sorted()
    }

    // MARK: Targets

    /// The folder of Open in Terminal (DEV-128): the one selected folder; with a file, several
    /// items or nothing selected the current folder (a single file outside a folder location,
    /// such as a search result, uses the file's folder).
    static func terminalFolder(in context: CommandContext) -> URL? {
        if let item = context.singleItem {
            if item.isFolderLike, item.kind != .package, !VirtualItems.isVirtual(item), item.archivePath == nil { return item.url }
            if context.locationFolder == nil, item.kind != .virtual, !VirtualItems.isVirtual(item), item.archivePath == nil {
                return item.url.parentFolder
            }
        }
        return context.locationFolder
    }

    /// The folder of the Folder Actions command: the one selected folder, else the current
    /// folder.
    static func folder(in context: CommandContext) -> URL? {
        if let item = context.singleItem {
            guard item.isFolderLike, item.kind != .package, !VirtualItems.isVirtual(item), item.archivePath == nil else { return nil }
            return item.url
        }
        return context.items.isEmpty ? context.locationFolder : nil
    }

    /// The one selected file.
    static func singleFile(in context: CommandContext) -> FileItem? {
        guard let item = context.singleItem, item.kind != .virtual, !VirtualItems.isVirtual(item), item.archivePath == nil else { return nil }
        return item
    }

    /// The one selected app bundle.
    static func application(in context: CommandContext) -> FileItem? {
        guard let item = singleFile(in: context), item.url.pathExtension.lowercased() == "app" else { return nil }
        return item
    }

    /// The selected font files, `nil` unless every targeted item is one.
    static func fonts(in context: CommandContext) -> [FileItem]? {
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }
        guard !files.isEmpty, files.count == context.items.count,
              files.allSatisfy({ ImageCommands.contentType(of: $0)?.conforms(to: .font) == true }) else { return nil }
        return files
    }

    /// The one selected document the text AI actions read.
    static func aiDocument(in context: CommandContext) -> FileItem? {
        guard let item = singleFile(in: context), !item.isFolderLike, let type = ImageCommands.contentType(of: item),
              let kind = DocumentTextKind.kind(of: type), kind != .image else { return nil }
        return item
    }

    /// Whether an app bundle lies in an Applications folder (Uninstall, DEV-190).
    func isInstalledApplication(_ item: FileItem, in context: CommandContext) -> Bool {
        let parent = item.url.parentFolder.commandPath
        let home = context.app.homeDirectory.appending(component: "Applications").commandPath
        return parent == "/Applications" || parent.hasPrefix("/Applications/") || parent == home || parent.hasPrefix(home + "/")
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if Self.settingsPanes[command] != nil || Self.systemApps[command] != nil { return .enabledIf(environment.systemLinks != nil) }
        switch command {
        case .toolsOpenInTerminal, .toolsOpenInTerminalTab:
            return .enabledIf(environment.terminal != nil && Self.terminalFolder(in: context) != nil)
        case .toolsRunInTerminal, .toolsRunInTerminalAsAdmin:
            guard let item = Self.singleFile(in: context), !item.isFolderLike, environment.terminal != nil else { return .hidden }
            let type = ImageCommands.contentType(of: item)
            let runnable = type?.conforms(to: .shellScript) == true || type?.conforms(to: .script) == true
                || ["command", "sh", "zsh", "bash", "tool"].contains(item.url.pathExtension.lowercased())
            return runnable ? .enabled : .hidden
        case .toolsInstallFont, .toolsInstallFontForAllUsers:
            return Self.fonts(in: context) != nil && environment.tools != nil ? .enabled : .hidden
        case .toolsCheckSecurity:
            return .enabledIf(environment.tools != nil && Self.singleFile(in: context) != nil && app.dialogs != nil)
        case .toolsOpenUsingRosetta:
            #if arch(arm64)
            return Self.application(in: context) != nil && environment.tools != nil ? .enabled : .hidden
            #else
            return .hidden
            #endif
        case .toolsAddToDock:
            guard let item = Self.singleFile(in: context) else { return .disabled }
            return .enabledIf(environment.tools != nil && item.kind != .volume)
        case .toolsUninstallApp:
            guard let item = Self.application(in: context), isInstalledApplication(item, in: context) else { return .hidden }
            let name = NameGenerator.split(item.displayName, isFolder: false).base
            return CommandState(title: .selection(.name(name)))
        case .toolsIntelligenceMenu:
            return .enabledIf(!aiActions(in: context).isEmpty)
        case .toolsSummarize, .toolsCreateFAQ:
            return .enabledIf(aiDocumentAvailable(in: context, action: .summarize))
        case .toolsAskAboutFile:
            return .enabledIf(aiDocumentAvailable(in: context, action: .askAboutFile) && environment.panels != nil)
        case .toolsQuickActions:
            if case .string(let payload)? = context.payload { return .enabledIf(!context.fileItems.isEmpty || payload.hasPrefix(QuickActionPayload.custom)) }
            if case .url? = context.payload { return .enabledIf(!context.fileItems.isEmpty) }
            return .enabledIf(environment.quickActions != nil)
        case .toolsCustomActions:
            if case .string(let raw)? = context.payload {
                return .enabledIf(UUID(uuidString: raw).flatMap { id in app.stores.customActions.actions.first { $0.id == id } }.map { $0.isEnabled && $0.isApproved } ?? false)
            }
            return .enabledIf(!app.stores.customActions.offeredActions(for: Self.customActionTarget(in: context)).isEmpty)
        case .toolsEditCustomActions:
            return .enabledIf(app.dialogs != nil)
        case .toolsFolderActionsSetup:
            guard environment.tools?.folderActionsSetupURL != nil else { return .hidden }
            return .enabledIf(Self.folder(in: context) != nil)
        case .toolsSystemMenu:
            return .enabled
        case .toolsDefaultApps:
            return .enabledIf(environment.panels != nil)
        case .toolsClearHistory:
            return .enabledIf(app.dialogs != nil)
        case .toolsAboutThisMac:
            return .enabledIf(app.dialogs != nil || environment.systemLinks != nil)
        default:
            return .disabled
        }
    }

    /// The AI actions that apply (DEV-130): images get the background actions and Visual Look
    /// Up, one document Summarize and Ask; disabled actions and an unavailable model hide them.
    private func aiActions(in context: CommandContext) -> [AppSettings.AIActionID] {
        let settings = context.app.settings
        guard settings[AppSettings.Keys.integrationsAiEnabled] else { return [] }
        let disabled = Set(settings[AppSettings.Keys.integrationsAiDisabledActions])
        var actions: [AppSettings.AIActionID] = []
        if let images = ImageCommands.images(in: context),
           images.allSatisfy({ item in ImageCommands.backgroundTypes.contains { ImageCommands.contentType(of: item)?.conforms(to: $0) == true } }) {
            actions.append(.removeBackground)
            if images.count == 1 { actions.append(.blurBackground) }
            if images.count == 1, environment.panels != nil { actions.append(.visualLookUp) }
        }
        if Self.aiDocument(in: context) != nil, environment.ai?.availability.isAvailable == true {
            actions += [.summarize, .askAboutFile]
        }
        return actions.filter { !disabled.contains($0) }
    }

    private func aiDocumentAvailable(in context: CommandContext, action: AppSettings.AIActionID) -> Bool {
        guard Self.aiDocument(in: context) != nil, let ai = environment.ai, ai.availability.isAvailable else { return false }
        let settings = context.app.settings
        return settings[AppSettings.Keys.integrationsAiEnabled] && !settings[AppSettings.Keys.integrationsAiDisabledActions].contains(action)
    }

    /// The target of the custom actions: the selection's types, else the background.
    static func customActionTarget(in context: CommandContext) -> CustomAction.Target {
        let items = context.fileItems
        guard !items.isEmpty else { return .background }
        let types = items.map { $0.isFolderLike ? UTType.folder : (ImageCommands.contentType(of: $0) ?? .data) }
        return .selection(contentTypes: types, containsFolders: items.contains(where: \.isFolderLike), containsFiles: items.contains { !$0.isFolderLike })
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let pane = Self.settingsPanes[command] {
            guard let links = environment.systemLinks else { return .unavailable }
            await links.open(pane)
            return .performed
        }
        if let systemApp = Self.systemApps[command] {
            guard let links = environment.systemLinks else { return .unavailable }
            do throws(ExplorerError) {
                try await links.open(systemApp)
            } catch {
                context.report(error)
            }
            return .performed
        }
        let terminalApp = app.settings[AppSettings.Keys.integrationsTerminalApp]
        switch command {
        case .toolsOpenInTerminal, .toolsOpenInTerminalTab:
            guard let folder = Self.terminalFolder(in: context), let terminal = environment.terminal else { return .unavailable }
            do throws(ExplorerError) {
                if command == .toolsOpenInTerminalTab {
                    try await terminal.openTab(at: folder, terminalBundleIdentifier: terminalApp)
                } else {
                    try await terminal.openWindow(at: folder, terminalBundleIdentifier: terminalApp)
                }
            } catch {
                context.report(error)
            }
        case .toolsRunInTerminal, .toolsRunInTerminalAsAdmin:
            guard let item = Self.singleFile(in: context), let terminal = environment.terminal else { return .unavailable }
            let quoted = CustomAction.shellQuoted(item.url.commandPath)
            let line = command == .toolsRunInTerminalAsAdmin ? "sudo " + quoted : quoted
            do throws(ExplorerError) {
                try await terminal.runCommand(line, in: item.url.parentFolder, terminalBundleIdentifier: terminalApp)
            } catch {
                context.report(error)
            }
        case .toolsInstallFont, .toolsInstallFontForAllUsers:
            return await installFonts(forAllUsers: command == .toolsInstallFontForAllUsers, in: context)
        case .toolsCheckSecurity:
            return await checkSecurity(in: context)
        case .toolsOpenUsingRosetta:
            guard let item = Self.application(in: context), let tools = environment.tools else { return .unavailable }
            do throws(ExplorerError) {
                try await tools.openUsingRosetta(item.url)
            } catch {
                context.report(error)
            }
        case .toolsAddToDock:
            return await addToDock(in: context)
        case .toolsUninstallApp:
            return await uninstallApp(in: context)
        case .toolsIntelligenceMenu, .toolsSystemMenu:
            return .performed
        case .toolsSummarize:
            return await summarize(in: context)
        case .toolsCreateFAQ:
            return await createFAQ(in: context)
        case .toolsAskAboutFile:
            guard let item = Self.aiDocument(in: context), let panels = environment.panels else { return .unavailable }
            panels.askAboutFile(item.url, anchor: context.dialogAnchor)
        case .toolsQuickActions:
            return await runQuickAction(in: context)
        case .toolsCustomActions:
            guard case .string(let raw)? = context.payload, let id = UUID(uuidString: raw) else { return .performed }
            return await runCustomAction(id, in: context)
        case .toolsEditCustomActions:
            app.dialogs?.showSettings(tab: .integrations)
        case .toolsFolderActionsSetup:
            guard let folder = Self.folder(in: context), let tools = environment.tools else { return .unavailable }
            do throws(ExplorerError) {
                try await tools.openFolderActionsSetup(for: folder)
            } catch {
                context.report(error)
            }
        case .toolsDefaultApps:
            guard let panels = environment.panels else { return .unavailable }
            panels.showDefaultApps()
        case .toolsClearHistory:
            return await clearHistory(in: context)
        case .toolsAboutThisMac:
            // PANE-162: the This Mac Properties window, the same one Properties on This Mac opens.
            if let dialogs = app.dialogs {
                dialogs.showProperties(PropertiesRequest(items: [], location: .thisMac))
            } else if let links = environment.systemLinks {
                await links.open(.about)
            } else {
                return .unavailable
            }
        default:
            return .unhandled
        }
        return .performed
    }

    // MARK: Fonts (CMD-253)

    /// Install Font: valid fonts are copied into `~/Library/Fonts` (undoable); for all users into
    /// `/Library/Fonts`, where the engine asks for the administrator (D-55). An invalid font
    /// copies nothing.
    private func installFonts(forAllUsers: Bool, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let fonts = Self.fonts(in: context), let tools = environment.tools else { return .unavailable }
        for font in fonts where !(await tools.isValidFont(font.url)) {
            let message = CommandTexts.invalidFont(font.displayName)
            if let dialogs = app.dialogs {
                _ = await dialogs.showAlert(AlertRequest(message: message, buttons: [.ok], style: .warning), anchor: context.dialogAnchor)
            } else {
                context.report(message, error: true)
            }
            return .performed
        }
        let destination = forAllUsers
            ? URL(filePath: "/Library/Fonts", directoryHint: .isDirectory)
            : app.homeDirectory.appending(components: "Library", "Fonts", directoryHint: .isDirectory)
        return .submitted(await app.operations.submit(.copy(sources: fonts.map(\.url), destination: destination), origin: context.origin(selects: false)))
    }

    // MARK: Security, Dock, uninstall

    /// Check Security… (DEV-170): signature, notarization, Gatekeeper and origin in an alert.
    private func checkSecurity(in context: CommandContext) async -> CommandResult {
        guard let item = Self.singleFile(in: context), let tools = environment.tools, let dialogs = context.app.dialogs else { return .unavailable }
        let report = await tools.assessSecurity(of: item.url)
        let lines = report.summaryLines(locale: LocalizationOverride.formattingLocale).joined(separator: "\n")
        _ = await dialogs.showAlert(AlertRequest(message: CommandTexts.securityTitle(item.displayName), informativeText: lines, buttons: [.ok]),
                                    anchor: context.dialogAnchor)
        return .performed
    }

    /// Add to Dock (D-54): kept behind the confirmation that the Dock restarts.
    private func addToDock(in context: CommandContext) async -> CommandResult {
        guard let item = Self.singleFile(in: context), let tools = environment.tools else { return .unavailable }
        if let dialogs = context.app.dialogs {
            let request = AlertRequest(message: CommandTexts.addToDockQuestion(item.displayName), informativeText: DockIntegration.confirmationMessage,
                                       buttons: [AlertButton(id: "add", title: CommandCatalog.title(of: .toolsAddToDock), role: .default), .cancel])
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "add" else { return .cancelled }
        }
        do throws(ExplorerError) {
            if try await tools.addToDock(item.url) == .alreadyInDock { context.report(CommandTexts.alreadyInDock(item.displayName)) }
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// Uninstall “App”… (DEV-190): after the confirmation the app goes to the Trash.
    private func uninstallApp(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let item = Self.application(in: context) else { return .unavailable }
        let name = NameGenerator.split(item.displayName, isFolder: false).base
        if let dialogs = app.dialogs {
            let request = AlertRequest(message: CommandTexts.uninstallAppQuestion(name), informativeText: CommandTexts.uninstallAppDetail,
                                       buttons: [AlertButton(id: "uninstall", title: CommandTexts.uninstallButton, role: .destructive), .cancel], style: .warning)
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "uninstall" else { return .cancelled }
        }
        return .submitted(await app.operations.submit(.moveToTrash(items: [item.url], confirmed: true), origin: context.origin(selects: false)))
    }

    // MARK: AI (DEV-135, DEV-136)

    /// Summarize (DEV-135): the app's panel offers the download of a cloud-only document, then
    /// streams the summary with [Copy] and [Save as Text…]. Without the panel the summary is
    /// collected in the background and shown in an alert with Copy.
    private func summarize(in context: CommandContext) async -> CommandResult {
        guard let item = Self.aiDocument(in: context), let ai = environment.ai else { return .unavailable }
        switch await environment.panels?.summarize(item.url, anchor: context.dialogAnchor) ?? .unsupported {
        case .completed: return .performed
        case .cancelled: return .cancelled
        case .unsupported: break
        }
        context.report(CommandTexts.summarizing(item.displayName))
        var summary = ""
        do {
            for try await event in ai.summarize(item.url, languageCode: Self.appLanguageCode) {
                switch event {
                case .text(let text), .finished(let text): summary = text
                default: continue
                }
            }
        } catch {
            context.report(error)
            return .performed
        }
        return await present(summary, title: CommandTexts.summaryTitle(item.displayName), in: context)
    }

    /// Create FAQ: the model answers the FAQ prompt about the document.
    private func createFAQ(in context: CommandContext) async -> CommandResult {
        guard let item = Self.aiDocument(in: context), let ai = environment.ai else { return .unavailable }
        context.report(CommandTexts.summarizing(item.displayName))
        var answer = ""
        do {
            for try await text in try await ai.answer(Self.faqPrompt, about: item.url, languageCode: Self.appLanguageCode) { answer = text }
        } catch {
            context.report(error.asExplorerError)
            return .performed
        }
        return await present(answer, title: CommandTexts.faqTitle(item.displayName), in: context)
    }

    /// The UI language code the AI answers in.
    static var appLanguageCode: String { LocalizationOverride.language ?? AIActions.appLanguageCode }

    private func present(_ text: String, title: String, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard !text.isEmpty else { return .performed }
        guard let dialogs = app.dialogs else {
            app.clipboard.copyText(text)
            return .performed
        }
        let request = AlertRequest(message: title, informativeText: text + "\n\n" + AIActions.onDeviceNote,
                                   buttons: [AlertButton(id: "copy", title: CommandTexts.copyButton), AlertButton.ok])
        if await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "copy" {
            app.clipboard.copyText(text)
            app.feedback.report(CommandTexts.textCopied, category: .clipboard, windowID: context.window?.id)
        }
        return .performed
    }

    // MARK: Quick Actions and custom actions (CMD-195, MAC-G009)

    /// A Quick Actions ▸ item: `.string("shortcut:<name>")`, a workflow `.url`,
    /// `.string("custom:<id>")` or `.string("markup")`.
    private func runQuickAction(in context: CommandContext) async -> CommandResult {
        let urls = context.fileItems.map(\.url)
        switch context.payload {
        case .string(let payload)? where payload.hasPrefix(QuickActionPayload.shortcut):
            guard let service = environment.quickActions else { return .unavailable }
            let name = String(payload.dropFirst(QuickActionPayload.shortcut.count))
            do throws(ExplorerError) {
                try await service.runShortcut(named: name, with: urls)
            } catch {
                await reportFailure(error, actionName: name, in: context)
            }
        case .string(let payload)? where payload.hasPrefix(QuickActionPayload.custom):
            guard let id = UUID(uuidString: String(payload.dropFirst(QuickActionPayload.custom.count))) else { return .unavailable }
            return await runCustomAction(id, in: context)
        case .string(QuickActionPayload.markup)?:
            _ = QuickActionService.markup(urls)
        case .url(let workflowURL)?:
            guard let service = environment.quickActions else { return .unavailable }
            let workflow = AutomatorWorkflow(url: workflowURL, name: NameGenerator.split(FileNameCodec.displayName(of: workflowURL), isFolder: false).base,
                                             acceptedContentTypes: [UTType.item.identifier])
            do throws(ExplorerError) {
                try await service.runWorkflow(workflow, with: urls)
            } catch {
                await reportFailure(error, actionName: workflow.name, in: context)
            }
        default:
            break
        }
        return .performed
    }

    /// Runs a custom action (CMD-195): an app opens the selection; a shell template runs with the
    /// shell-quoted paths in the current folder.
    private func runCustomAction(_ id: UUID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let action = app.stores.customActions.actions.first(where: { $0.id == id }), action.isEnabled, action.isApproved else { return .unavailable }
        let selection = context.fileItems.map(\.url)
        switch action.command {
        case .openWithApplication(let bundleIdentifier):
            guard let application = await InstalledApplications.url(forBundleIdentifier: bundleIdentifier) else {
                context.report(QuickActionService.failureText(for: ExplorerError(.notFound, itemName: action.name), actionName: action.name).message, error: true)
                return .performed
            }
            await app.openIntents.open(selection, withApplication: application, window: context.window)
        case .shell:
            guard let service = environment.quickActions, let folder = context.locationFolder ?? selection.first?.parentFolder,
                  let invocation = action.invocation(selection: selection, currentFolder: folder) else { return .unavailable }
            do throws(ExplorerError) {
                try await service.runCustomCommand(named: action.name, executable: invocation.executable, arguments: invocation.arguments,
                                                   workingDirectory: invocation.workingDirectory)
            } catch {
                await reportFailure(error, actionName: action.name, in: context)
            }
        }
        return .performed
    }

    /// "“Name” failed with exit status 3." with the first lines of the error output.
    private func reportFailure(_ error: ExplorerError, actionName: String, in context: CommandContext) async {
        let text = QuickActionService.failureText(for: error, actionName: actionName)
        guard let dialogs = context.app.dialogs else {
            context.report(text.message, error: true)
            return
        }
        _ = await dialogs.showAlert(AlertRequest(message: text.message, informativeText: text.details, buttons: [.ok], style: .warning),
                                    anchor: context.dialogAnchor)
    }

    // MARK: History (CMD-044, D-10)

    /// The confirmation of Clear MacExplorer History… (D-10, Appendix B §B.1.4): what is cleared,
    /// what is kept and the footnote about other apps; Cancel is the default.
    static var clearHistoryConfirmation: AlertRequest {
        let detail = [CommandTexts.clearHistoryDetail, CommandTexts.clearHistoryKept, CommandTexts.clearHistoryFootnote].joined(separator: "\n\n")
        return AlertRequest(message: CommandTexts.clearHistoryQuestion, informativeText: detail, buttons: [
            AlertButton(id: "cancel", title: AlertButton.cancel.title, role: .default),
            AlertButton(id: "clear", title: CommandTexts.clearButton, role: .destructive),
        ], style: .warning)
    }

    /// Clear History…: asks first (D-10; a ⌥-click skips the sheet, NAV-064), then clears the
    /// stores' history and the reopen stack.
    private func clearHistory(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        if !context.modifiers.contains(.option) {
            guard await dialogs.showAlert(Self.clearHistoryConfirmation, anchor: context.dialogAnchor).buttonID == "clear" else { return .cancelled }
        }
        app.clearHistory()
        return .performed
    }
}
