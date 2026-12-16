import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation

/// The `app.*` commands (CMD-500, CMD-377, DEV-192, TAB-031, SRCH-093): About, Settings, the
/// default file browser, Services, Hide/Show All, Quit and the two global shortcuts.
final class AppCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .appAbout, .appSettings, .appMakeDefaultFileBrowser, .appServices, .appHide, .appHideOthers, .appShowAll, .appQuit,
        .appGlobalNewWindow, .appGlobalSearch,
    ]

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .appAbout, .appSettings:
            return .enabledIf(context.app.dialogs != nil)
        case .appMakeDefaultFileBrowser:
            guard let browser = environment.defaultFileBrowser, context.app.dialogs != nil else { return .disabled }
            let isDefault = browser.isDefault ?? false
            var state = CommandState(checkState: isDefault ? .on : .off, title: isDefault ? .selection(.variant(.alternate)) : nil)
            if let issue = browser.launchLocationIssue {
                // MAC-G077: a copy on a disk image or a translocated path never changes system
                // defaults; the item says why it is dimmed.
                state.isEnabled = false
                state.toolTip = issue.message
                state.unavailableMessage = issue.message
            }
            return state
        case .appServices:
            // The submenu is the system's Services menu; a payload runs a service with the folder.
            return .enabledIf(context.payload == nil || (environment.services != nil && serviceFolder(in: context) != nil))
        case .appHide, .appHideOthers, .appShowAll, .appQuit, .appGlobalNewWindow, .appGlobalSearch:
            return .enabled
        default:
            return .disabled
        }
    }

    /// The tab Settings opens on (VIEW-097): a tab named by the payload (`.string("general")`,
    /// Tools ▸ Folder Options… passes it), the General tab from the command bar's "…" ▸
    /// Options, otherwise the last selected tab (⌘,).
    static func settingsTab(in context: CommandContext) -> SettingsTab? {
        if case .string(let raw)? = context.payload, let tab = SettingsTab(rawValue: raw) { return tab }
        return context.surface == .commandBar ? .general : nil
    }

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        switch command {
        case .appAbout:
            context.app.dialogs?.showAbout()
        case .appSettings:
            context.app.dialogs?.showSettings(tab: Self.settingsTab(in: context))
        case .appMakeDefaultFileBrowser:
            return await toggleDefaultFileBrowser(in: context)
        case .appServices:
            guard case .string(let name)? = context.payload, let services = environment.services, let folder = serviceFolder(in: context) else {
                return .unavailable
            }
            guard await services.perform(service: name, withFolder: folder) else {
                context.report(CommandTexts.serviceFailed(name), error: true)
                return .performed
            }
        case .appHide:
            environment.application.hide()
        case .appHideOthers:
            environment.application.hideOthers()
        case .appShowAll:
            environment.application.unhideAll()
        case .appQuit:
            environment.application.terminate()
        case .appGlobalNewWindow:
            await globalNewWindow(in: context)
        case .appGlobalSearch:
            environment.application.activate()
            let window: WindowModel
            if let front = context.app.targetWindow {
                window = front
            } else {
                window = await context.app.openWindow(at: await context.app.startLocations.resolve().location)
            }
            environment.application.bringToFront(windowID: window.id)
            window.chrome?.focusSearchField(query: nil)
        default:
            return .unhandled
        }
        return .performed
    }

    /// The folder a Services item runs with: the one selected folder, else the current folder.
    private func serviceFolder(in context: CommandContext) -> URL? {
        if let item = context.singleItem, item.isFolderLike { return item.url }
        return context.items.isEmpty ? context.locationFolder : nil
    }

    /// DEV-192: the sheet lists what changes and what stays with Finder; nothing changes without
    /// the user's click. A copy that runs from a disk image or a translocated path refuses
    /// without asking (MAC-G077).
    private func toggleDefaultFileBrowser(in context: CommandContext) async -> CommandResult {
        guard let browser = environment.defaultFileBrowser, let dialogs = context.app.dialogs else { return .unavailable }
        await browser.refresh()
        if let issue = browser.launchLocationIssue {
            // MAC-G077: refused before any question, with the info bar's reason.
            context.report(issue.message, error: true)
            return .unavailable
        }
        let isDefault = browser.isDefault ?? false
        let request: AlertRequest
        if isDefault {
            request = AlertRequest(message: CommandTexts.restoreFinderQuestion, informativeText: CommandTexts.restoreFinderDetail,
                                   buttons: [AlertButton(id: "restore", title: CommandTexts.restoreFinderButton, role: .default), .cancel])
        } else {
            let changes = DefaultFileViewerService.changedBehaviours.map { "• " + $0 }.joined(separator: "\n")
            let stays = DefaultFileViewerService.behavioursStayingWithFinder.map { "• " + $0 }.joined(separator: "\n")
            request = AlertRequest(message: CommandTexts.makeDefaultQuestion, informativeText: CommandTexts.makeDefaultDetail(changes: changes, stays: stays),
                                   buttons: [AlertButton(id: "makeDefault", title: CommandTexts.makeDefaultButton, role: .default), .cancel])
        }
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor)
        guard answer.buttonID != AlertButton.cancel.id else { return .cancelled }
        do throws(ExplorerError) {
            if isDefault { try await browser.restoreFinder() } else { try await browser.makeDefault() }
        } catch where !isDefault && error.kind == .protectedBySystem {
            // macOS refuses other folder handlers (macOS 26.6.2 and later); reveal requests work.
            context.report(CommandTexts.makeDefaultRevealOnly)
        } catch {
            context.report(error)
        }
        return .performed
    }

    /// TAB-031 / NAV-122: activates the app and follows `general.globalShortcut.opens`; without
    /// a window every choice opens a new window at the start location.
    private func globalNewWindow(in context: CommandContext) async {
        environment.application.activate()
        let app = context.app
        let choice = app.settings[AppSettings.Keys.generalGlobalShortcutOpens]
        if let front = app.targetWindow, choice != .newWindow {
            if choice == .newTabInFrontWindow { await front.newTab() }
            environment.application.bringToFront(windowID: front.id)
            return
        }
        let window = await app.openWindow(at: await app.startLocations.resolve().location)
        environment.application.bringToFront(windowID: window.id)
    }
}
