import ExplorerCore
import ExplorerFileSystem
import Foundation

/// What opening a link did.
public nonisolated enum LinkOpenResult: Hashable, Sendable {
    /// The tab navigated to the target folder.
    case navigated(Location)
    /// The target file was opened.
    case openedFile(URL)
    /// An internet shortcut's address was opened.
    case openedAddress(URL)
    /// The user cancelled (Connect, the address confirmation).
    case cancelled
    /// The original is missing (DEV-178); `choice` is what the user chose in the alert.
    case broken(BrokenAliasChoice)
    /// Opening failed (the error was reported).
    case failed
}

/// Opens aliases, symbolic links and internet shortcuts (DEV-176, DEV-178, DEV-180, DEV-181):
///
/// - An alias to a folder navigates to the resolved target (the address bar shows the target);
///   a symbolic link to a folder keeps the link path. Files open with their app.
/// - An alias on an unmounted server asks "Connect to “server” to open “X”?" and then resolves
///   again with mounting allowed.
/// - Internet shortcuts open their address (unknown schemes ask first).
/// - A missing original (NAV-155, DEV-178) shows "The alias “X” can’t be opened because the
///   original item can’t be found." with Delete Alias (moves it to the Trash), Fix Alias… (runs
///   `file.fixAlias`, ``fixAlias(_:in:)``) and OK; a broken symbolic link shows "The item “X”
///   points to “target”, which can’t be found." with OK only.
///
/// The two specifications word the alias message differently (NAV-155: "The alias “X” can’t be
/// opened …", DEV-178: Finder's "The operation can’t be completed …"); CHECK's NAV-155 fixes
/// the exact text and DEV-178 only asks for "the Finder message", so NAV-155's wording is used.
public final class LinkOpening {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// "The alias “X” can’t be opened because the original item can’t be found." (NAV-155)
    public nonisolated static func brokenMessage(name: String) -> String { loc("link.broken.message \(name)") }

    /// "The item “X” points to “target”, which can’t be found." (NAV-155, broken symbolic links)
    public nonisolated static func brokenSymlinkMessage(name: String, target: String) -> String {
        loc("link.broken.symlink \(name) \(target)")
    }

    /// The message of a broken link: aliases and `.lnk` files name the alias, symbolic links name
    /// their recorded target; a link whose target is not recorded gets Finder's generic text.
    public nonisolated static func brokenMessage(for item: FileItem, rawTarget: String?) -> String {
        guard item.kind == .symlink else { return brokenMessage(name: item.displayName) }
        guard let rawTarget, !rawTarget.isEmpty else { return loc("link.broken.unknownTarget \(item.displayName)") }
        return brokenSymlinkMessage(name: item.displayName, target: FileNameCodec.display(rawTarget))
    }

    /// Opens a link item in a tab (navigations happen in `tab`; without a tab a window opens).
    @discardableResult
    public func open(_ item: FileItem, in tab: TabModel?) async -> LinkOpenResult {
        let action = await app.services.links.openAction(for: item)
        return await perform(action, for: item, in: tab)
    }

    private func perform(_ action: ExplorerFileSystem.LinkResolver.OpenAction, for item: FileItem, in tab: TabModel?) async -> LinkOpenResult {
        let anchor = DialogAnchor.window(tab?.window?.id)
        switch action {
        case .navigate(let url, _):
            let location = Location.folderLocation(app.userFacingURL(url))
            if let tab { await tab.navigate(to: location) } else { await app.openWindow(at: location) }
            return .navigated(location)
        case .openFile(let url):
            await app.openIntents.openFiles([url], window: tab?.window)
            return .openedFile(url)
        case .openAddress(let url, let requiresConfirmation):
            if requiresConfirmation {
                guard let dialogs = app.dialogs else { return .cancelled }
                let request = AlertRequest(message: loc("link.address.confirm \(url.absoluteString)"), informativeText: nil,
                                           buttons: [AlertButton(id: "open", title: loc("link.address.open"), role: .default), .cancel],
                                           style: .warning)
                guard await dialogs.showAlert(request, anchor: anchor).buttonID == "open" else { return .cancelled }
            }
            guard await app.services.applications.openWithDefaultHandler(url) else {
                app.feedback.report(loc("link.address.failed"), category: .feedback, kind: .error, windowID: tab?.window?.id, beep: true)
                return .failed
            }
            return .openedAddress(url)
        case .connect(let server, _):
            guard let dialogs = app.dialogs, await dialogs.confirmConnect(server: server, itemName: item.displayName, anchor: anchor) else {
                return .cancelled
            }
            do {
                let target = app.userFacingURL(try await app.services.links.resolveAliasForOpening(at: item.url, allowsMounting: true))
                let resolved = try await app.services.fileSystem.item(at: target)
                if resolved.isFolderLike {
                    let location = Location.folderLocation(target)
                    if let tab { await tab.navigate(to: location) } else { await app.openWindow(at: location) }
                    return .navigated(location)
                }
                await app.openIntents.openFiles([target], window: tab?.window)
                return .openedFile(target)
            } catch {
                let explorerError = error.asExplorerError
                if explorerError.kind == .cancelled || explorerError.kind == .network(.userCancelled) { return .cancelled }
                app.feedback.report(explorerError.message, category: .feedback, kind: .error, windowID: tab?.window?.id, beep: true)
                return .failed
            }
        case .connectToShare(let server, let share, let remainder):
            guard let dialogs = app.dialogs, await dialogs.confirmConnect(server: server, itemName: item.displayName, anchor: anchor),
                  let mounter = app.services.networkMounter,
                  let url = URL(string: "smb://" + server + "/" + (share.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? share)) else {
                return .cancelled
            }
            do {
                let mountPoint = try await mounter.mount(url)
                let target = remainder.isEmpty ? mountPoint : mountPoint.appending(path: remainder.replacingOccurrences(of: "\\", with: "/"))
                let location = Location.folderLocation(target)
                if let tab { await tab.navigate(to: location) } else { await app.openWindow(at: location) }
                return .navigated(location)
            } catch {
                let explorerError = error.asExplorerError
                if explorerError.kind == .network(.userCancelled) || explorerError.kind == .cancelled { return .cancelled }
                app.feedback.report(explorerError.message, category: .feedback, kind: .error, windowID: tab?.window?.id, beep: true)
                return .failed
            }
        case .broken(let rawTarget):
            guard let dialogs = app.dialogs else { return .broken(.ok) }
            let request = BrokenAliasRequest(alias: item.url, rawTarget: rawTarget, message: Self.brokenMessage(for: item, rawTarget: rawTarget),
                                             isAlias: item.kind == .alias)
            let choice = await dialogs.showBrokenAlias(request, anchor: anchor)
            switch choice {
            case .deleteAlias:
                await app.operations.moveToTrash([item.url], origin: OperationOrigin(windowID: tab?.window?.id, tabID: tab?.id, selectsResults: false))
            case .fixAlias:
                await fixAlias(item, in: tab)
            case .ok:
                break
            }
            return .broken(choice)
        }
    }

    /// Fix Alias… (`file.fixAlias`, DEV-177, DEV-178): runs the command for the alias through
    /// the dispatcher, so the one implementation of the Commands package chooses the new original
    /// and rewrites the alias (undoable).
    @discardableResult
    public func fixAlias(_ alias: FileItem, in tab: TabModel?) async -> Bool {
        let context = CommandContext(app: app, window: tab?.window, tab: tab, surface: .dialog, targetKind: .alias, clickedItem: alias, items: [alias])
        return await app.dispatcher.perform(.fileFixAlias, in: context) == .performed
    }
}
