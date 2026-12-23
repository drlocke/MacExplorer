import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The address bar commands (NAV-015 … NAV-064, NAV-G003): Edit Address, Show Address History,
/// Copy Address (as Text), Paste and Go and Delete Address Bar History; plus the execution of
/// every typed address (NAV-046 … NAV-052) that the model returns as
/// `AddressPerformResult.needsHandler`: terminals, apps with arguments, URLs, shares to mount,
/// System Settings and AirDrop.
final class AddressCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .addressEdit, .addressShowHistory, .addressMenu, .addressCopyAddress, .addressCopyAddressAsText, .addressPasteAndGo, .addressClearHistory,
    ]

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .addressEdit, .addressShowHistory:
            return .enabledIf(context.window?.chrome != nil)
        case .addressMenu:
            return .enabled
        case .addressCopyAddress, .addressCopyAddressAsText:
            guard let location = addressLocation(in: context) else { return .disabled }
            return .enabledIf(location != .home)
        case .addressPasteAndGo:
            let pasteboard = context.app.services.pasteboard
            return .enabledIf(context.tab != nil && pasteboard.availableType(from: [.string, .fileURL]) != nil)
        case .addressClearHistory:
            return .enabledIf(!context.app.stores.addressHistory.entries.isEmpty)
        default:
            return .disabled
        }
    }

    /// The location an address command acts on: the clicked segment or tab, else the tab's.
    private func addressLocation(in context: CommandContext) -> Location? {
        if let tab = context.clickedTabID.flatMap(context.app.tab(withID:)) { return tab.location }
        return context.location
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .addressEdit:
            guard let chrome = context.window?.chrome else { return .unavailable }
            chrome.focusAddressBar(editing: true, text: nil)
        case .addressShowHistory:
            // F4 (NAV-063): the history drop-down (a chrome without one opens the field in edit
            // mode, where ↓ shows the history).
            guard let chrome = context.window?.chrome else { return .unavailable }
            chrome.showAddressHistory()
        case .addressMenu:
            break
        case .addressCopyAddress:
            guard let location = addressLocation(in: context) else { return .unavailable }
            copyAddress(of: location, in: context)
        case .addressCopyAddressAsText:
            guard let location = addressLocation(in: context) else { return .unavailable }
            app.clipboard.copyText(app.editText(for: location))
            app.feedback.report(CommandTexts.addressCopied, category: .clipboard, windowID: context.window?.id)
        case .addressPasteAndGo:
            let pasteboard = app.services.pasteboard
            let text = pasteboard.string(forType: .string) ?? pasteboard.readFileURLs().first?.path(percentEncoded: false)
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .unavailable }
            return await Self.go(to: text.trimmingCharacters(in: .whitespacesAndNewlines), in: context, environment: environment)
        case .addressClearHistory:
            app.stores.addressHistory.removeAll()
        default:
            return .unhandled
        }
        return .performed
    }

    /// Copy Address (NAV-018, NAV-G003): a folder goes on the pasteboard as a file (pasting it
    /// copies the folder) plus its POSIX path as text; virtual locations as their address text.
    private func copyAddress(of location: Location, in context: CommandContext) {
        let app = context.app
        guard let url = location.folderURL else {
            app.clipboard.copyText(app.editText(for: location))
            app.feedback.report(CommandTexts.addressCopied, category: .clipboard, windowID: context.window?.id)
            return
        }
        let item = FileItem(url: url, displayName: app.displayName(ofFolder: url), kind: .folder)
        guard app.clipboard.copy([item], windowID: context.window?.id) else { return }
        app.services.pasteboard.setString(url.commandPath, forType: .string)
    }

    // MARK: Typed addresses (NAV-046 … NAV-052)

    /// Resolves typed text against the tab's location and performs it (the address bar commits
    /// through `go.goToFolder` with the text as payload; ⌘ opens folders in a new tab). The text
    /// is recorded in the typed-path history; a failure shows the can't-find sheet (NAV-052).
    static func go(to text: String, in context: CommandContext, environment: CommandEnvironment) async -> CommandResult {
        let app = context.app
        guard let tab = context.tab ?? app.targetWindow?.activeTab else {
            await app.openWindow()
            return .performed
        }
        let resolution = await tab.resolveAddress(text)
        if context.modifiers.contains(.command), case .navigate(let location, let selecting, _) = resolution, let window = tab.window {
            window.openTab(at: location, activate: true, selecting: selecting)
            _ = app.stores.addressHistory.record(text, resolvedTarget: app.editText(for: location))
            return .performed
        }
        switch await tab.perform(resolution, recordsHistoryText: text) {
        case .navigated:
            return .performed
        case .opened:
            _ = app.stores.addressHistory.record(text, resolvedTarget: text)
            return .performed
        case .needsHandler(let resolution):
            return await perform(resolution, text: text, tab: tab, context: context, environment: environment)
        case .notFound(let notFound):
            return await showNotFound(notFound, tab: tab, context: context)
        }
    }

    /// Performs the resolutions the model leaves to the command layer.
    static func perform(_ resolution: AddressResolution, text: String, tab: TabModel, context: CommandContext,
                        environment: CommandEnvironment) async -> CommandResult {
        let app = context.app
        let terminal = app.settings[AppSettings.Keys.integrationsTerminalApp]
        do throws(ExplorerError) {
            switch resolution {
            case .openTerminal(let folder):
                guard let launcher = environment.terminal else { return .unavailable }
                try await launcher.openWindow(at: folder, terminalBundleIdentifier: terminal)
            case .runInTerminal(let command, let folder):
                guard let launcher = environment.terminal else { return .unavailable }
                try await launcher.runCommand(command, in: folder, terminalBundleIdentifier: terminal)
            case .launchApp(let url, let arguments):
                if let launcher = environment.launcher {
                    try await launcher.launch(url, arguments: arguments)
                } else {
                    await app.openIntents.openFiles([url], window: tab.window)
                }
            case .openURL(let url), .openSystemSettings(let url):
                guard await app.services.applications.openWithDefaultHandler(url) else {
                    return await showNotFound(AddressResolution.NotFound(input: text, reason: .noHandler), tab: tab, context: context)
                }
                if let scheme = url.scheme?.lowercased(), scheme == "ftp" || scheme == "ftps" {
                    // NAV-048: the note names the app that opened the address.
                    let handler = await app.services.applications.defaultApplication(forURLScheme: scheme)
                    context.report(handler.map { CommandTexts.ftpNote(openedIn: $0.name) } ?? CommandTexts.ftpNote)
                }
            case .mount(let url, let innerPath):
                guard let mounter = app.services.networkMounter else { return .unavailable }
                let mountPoint: URL
                do {
                    // NAV-049: the connection sheet with Cancel is shown while the share mounts.
                    mountPoint = try await ConnectionProgress.mount(url, mounter: mounter, environment: environment, anchor: context.dialogAnchor).mountPoint
                } catch {
                    let failure = error.asExplorerError
                    if failure.kind == .network(.userCancelled) || failure.kind == .cancelled { return .cancelled }
                    // NAV-049: an unreachable server shows "MacExplorer can’t find “\\server”.".
                    if failure.kind == .network(.unreachable) || failure.kind == .network(.invalidAddress) {
                        return await showNotFound(AddressResolution.NotFound(input: Self.typedServer(text, url: url)), tab: tab, context: context)
                    }
                    throw failure
                }
                let target = innerPath.isEmpty ? mountPoint : mountPoint.appending(path: innerPath, directoryHint: .isDirectory)
                await tab.navigate(to: .folder(at: target))
            case .openAirDrop:
                await app.openIntents.openFiles([GoCommands.airDropApplication], window: tab.window)
            case .navigate, .reload, .openFile, .newWindow:
                _ = await tab.perform(resolution, recordsHistoryText: text)
                return .performed
            case .notFound(let notFound):
                return await showNotFound(notFound, tab: tab, context: context)
            }
        } catch {
            context.report(error)
            return .performed
        }
        if !text.isEmpty { _ = app.stores.addressHistory.record(text, resolvedTarget: text) }
        return .performed
    }

    /// The address the can't-find sheet names for a server that cannot be reached: the typed
    /// text, else the server as a UNC name ("\\\\server").
    static func typedServer(_ text: String, url: URL) -> String {
        guard text.isEmpty else { return text }
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return url.absoluteString }
        return "\\\\" + host
    }

    /// NAV-052: the can't-find sheet of the dialogs ("MacExplorer can’t find “%@”." with the
    /// reason's hint and, for a close match, [Go to “%@”]); without dialogs the message goes to
    /// the window's feedback.
    static func showNotFound(_ notFound: AddressResolution.NotFound, tab: TabModel, context: CommandContext) async -> CommandResult {
        Log.nav.notice("Address not found: \(notFound.input, privacy: .private)")
        guard let dialogs = context.app.dialogs else {
            context.report(CommandTexts.cantFind(notFound.input), error: true)
            return .unavailable
        }
        guard await dialogs.showCantFind(notFound, anchor: .window(tab.window?.id)), let suggestion = notFound.suggestion else { return .unavailable }
        await tab.navigate(to: suggestion.target)
        return .performed
    }
}
