import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The server list (SRV-001 … SRV-010): connecting over the ways in, managing servers and groups,
/// checking whether they answer, and taking over computers, shares and SSH hosts.
///
/// A command acts on the clicked server, group or way, else on the selected row of an overview,
/// else on the group the tab shows. Files open in MacExplorer; Terminal, Remote Desktop and Screen
/// Sharing open their app. Files and Terminal sign in with the password saved for their user
/// (SRV-011); the other apps ask themselves.
final class ServerCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .serverMenu, .serverShowAll, .serverNew, .serverNewGroup, .serverAdd, .serverImportSSH, .serverOpen, .serverConnect, .serverOpenInNewTab,
        .serverCheckAgain, .serverDisconnect, .serverCopyAddress, .serverEdit, .serverDuplicate, .serverRename, .serverMakeDefault, .serverMoveUp,
        .serverMoveDown, .serverRemove,
    ]

    // MARK: Targets

    static func target(in context: CommandContext) -> ServerTarget? {
        if let item = context.clickedItem ?? context.singleItem { return ServerItems.target(of: item) }
        guard context.items.isEmpty, case .servers(group: let group?)? = context.location, context.app.servers.list.group(group) != nil else { return nil }
        return .group(group)
    }

    /// The server and the way a connection uses. Connect Using ▸ names the way in the payload.
    private static func connection(in context: CommandContext) -> (server: ServerEntry, way: ServerWay?)? {
        guard let entry = target(in: context).flatMap(context.app.servers.entry(of:)) else { return nil }
        if case .string(let id)? = context.payload, let way = UUID(uuidString: id).flatMap(entry.server.way) { return (entry.server, way) }
        return entry
    }

    /// The servers Check Again asks: the target, the servers of its group, else those of the
    /// overview, else all.
    private static func serversToCheck(in context: CommandContext) -> [ServerEntry] {
        let servers = context.app.servers
        switch target(in: context) {
        case .group(let id)?: return servers.list.servers(in: id)
        case let target?: return servers.entry(of: target).map { [$0.server] } ?? []
        case nil: return servers.list.serversInOrder
        }
    }

    /// The server Add to Servers… starts with: a computer of the network with the services it
    /// offers, or the address of a share.
    static func candidate(in context: CommandContext) -> ServerEntry? {
        let app = context.app
        if let host = NetworkCommands.host(in: context) {
            let capabilities = app.network.host(for: host)?.capabilities
            var kinds: [ServerWayKind] = []
            if capabilities?.rdp == .capable { kinds.append(.remoteDesktop) }
            if app.network.host(for: host)?.hasFileSharing ?? true { kinds.append(.smb) }
            if capabilities?.screenSharing == true { kinds.append(.screenSharing) }
            if capabilities?.ssh == true { kinds.append(.ssh) }
            let system: ServerSystem = kinds.contains(.remoteDesktop) ? .windows : kinds.contains(.screenSharing) ? .mac : kinds == [.ssh] ? .linux : .nas
            return ServerEntry(name: host.name, address: app.network.connectionHost(for: host), system: system, ways: kinds.map { ServerWay(kind: $0) })
        }
        guard let url = NetworkCommands.shareURL(in: context), case .reading(let reading) = ServerAddressParser.parse(url.absoluteString) else { return nil }
        return reading.server
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let servers = app.servers
        /// Menus of a clicked entry leave out what it cannot do; the menu bar shows it dimmed.
        func offered(_ condition: Bool) -> CommandState { condition ? .enabled : context.surface == .contextMenu ? .hidden : .disabled }
        switch command {
        case .serverMenu, .serverShowAll: return .enabled
        case .serverNew, .serverImportSSH: return .enabledIf(app.dialogs != nil)
        case .serverNewGroup: return .enabledIf(context.window != nil)
        case .serverAdd: return offered(app.dialogs != nil && Self.candidate(in: context) != nil)
        case .serverCheckAgain: return .enabledIf(!Self.serversToCheck(in: context).isEmpty)
        default: break
        }
        guard let target = Self.target(in: context) else { return .disabled }
        let entry = servers.entry(of: target)
        switch command {
        case .serverOpen, .serverOpenInNewTab:
            if case .group = target {
                var state = CommandState.enabled
                state.title = .text(command == .serverOpen ? CommandTexts.openServerGroup : CommandTexts.openServerGroupInNewTab)
                return state
            }
            guard let way = Self.connection(in: context)?.way, way.kind.isKnown else { return .disabled }
            return command == .serverOpen ? .enabled : offered(way.kind.isFiles)
        case .serverConnect:
            guard case .server = target else { return offered(false) }
            return offered((entry?.server.usableWays.count ?? 0) > 1)
        case .serverDisconnect:
            return offered(environment.network != nil && entry.map { !servers.mountedVolumes(of: $0.server).isEmpty } == true)
        case .serverCopyAddress:
            return offered(entry != nil)
        case .serverEdit:
            return offered(entry != nil && app.dialogs != nil)
        case .serverDuplicate:
            if case .server = target { return .enabled }
            return offered(false)
        case .serverRename:
            if case .way = target { return offered(false) }
            return .enabledIf(context.window != nil)
        case .serverMakeDefault:
            guard case .way = target, let entry else { return offered(false) }
            return .enabledIf(entry.way?.id != entry.server.defaultWay?.id && entry.way?.kind.isKnown == true)
        case .serverMoveUp:
            return servers.position(of: target).map { .enabledIf($0.index > 0) } ?? offered(false)
        case .serverMoveDown:
            return servers.position(of: target).map { .enabledIf($0.index + 1 < $0.count) } ?? offered(false)
        case .serverRemove:
            if case .way = target { return offered(false) }
            return .enabledIf(app.dialogs != nil)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let servers = app.servers
        switch command {
        case .serverMenu, .serverConnect:
            return .performed
        case .serverShowAll:
            await show(.servers(group: nil), in: context)
            return .performed
        case .serverNew:
            var group: UUID?
            if case .group(let id)? = Self.target(in: context) { group = id }
            let system = ServerSystem.linux
            return await edit(ServerEntry(name: "", address: "", system: system, groupID: group, ways: system.suggestedWays.map { ServerWay(kind: $0) }),
                              isNew: true, in: context)
        case .serverNewGroup:
            return await addGroup(in: context)
        case .serverAdd:
            guard let candidate = Self.candidate(in: context) else { return .unavailable }
            return await edit(candidate, isNew: true, in: context)
        case .serverImportSSH:
            return await importSSHHosts(in: context)
        case .serverCheckAgain:
            checkAgain(Self.serversToCheck(in: context), in: context)
            return .performed
        case .serverOpen, .serverOpenInNewTab:
            let inNewTab = command == .serverOpenInNewTab
            if case .group(let id)? = Self.target(in: context) {
                await show(.servers(group: id), inNewTab: inNewTab, in: context)
                return .performed
            }
            guard let connection = Self.connection(in: context) else { return .unavailable }
            return await connect(to: connection.server, over: connection.way, inNewTab: inNewTab, in: context)
        default:
            break
        }
        guard let target = Self.target(in: context) else { return .unavailable }
        switch command {
        case .serverDisconnect:
            guard let server = servers.entry(of: target)?.server else { return .unavailable }
            return await NetworkCommands.disconnect(servers.mountedVolumes(of: server), removingMappings: false, in: context, environment: environment)
        case .serverCopyAddress:
            guard let entry = servers.entry(of: target) else { return .unavailable }
            app.clipboard.copyText(Self.addressText(of: target, entry: entry))
            app.feedback.report(CommandTexts.addressCopied, category: .clipboard, windowID: context.window?.id)
        case .serverEdit:
            guard let server = servers.entry(of: target)?.server else { return .unavailable }
            return await edit(server, isNew: false, in: context)
        case .serverDuplicate:
            guard case .server(let id) = target, let server = servers.list.server(id) else { return .unavailable }
            servers.update(.addServer, windowID: context.window?.id, tabID: context.tab?.id) { list in
                let copy = server.duplicated(name: list.uniqueName(server.name))
                list.save(copy)
                let siblings = list.servers(in: list.groupID(of: server))
                if let index = siblings.firstIndex(where: { $0.id == id }) { list.moveServer(copy.id, toGroup: list.groupID(of: server), at: index + 1) }
            }
        case .serverRename:
            return await rename(target, in: context)
        case .serverMakeDefault:
            guard case .way(let way, let id) = target else { return .unavailable }
            servers.update(.editServer, windowID: context.window?.id, tabID: context.tab?.id) { list in
                guard var server = list.server(id), let index = server.ways.firstIndex(where: { $0.id == way }) else { return }
                server.ways.insert(server.ways.remove(at: index), at: 0)
                list.save(server)
            }
        case .serverMoveUp, .serverMoveDown:
            guard let name = servers.name(of: target),
                  let position = servers.move(target, by: command == .serverMoveUp ? -1 : 1, windowID: context.window?.id, tabID: context.tab?.id)
            else { return .unavailable }
            app.announcements.announce(Announcement(category: .navigation, key: "server",
                                                    text: CommandTexts.itemMoved(name, position: position.index + 1, of: position.count),
                                                    priority: .medium, scope: context.window.map { .window($0.id) } ?? .global))
        case .serverRemove:
            return await remove(target, in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Checks again and says what was found, also to VoiceOver.
    private func checkAgain(_ checked: [ServerEntry], in context: CommandContext) {
        let servers = context.app.servers
        servers.check(checked, again: true)
        Task {
            var reachable = 0
            for server in checked where await servers.finishedStatus(of: server).reachability(of: server) == .reachable { reachable += 1 }
            if checked.count == 1, let server = checked.first {
                let status = servers.status(of: server)
                context.report(CommandTexts.serverChecked(server.name, [status.title(of: server), status.detail(of: server)].compactMap { $0 }.joined(separator: ". ")))
            } else {
                context.report(CommandTexts.serversChecked(reachable: reachable, of: checked.count))
            }
        }
    }

    /// The address of a way as a link, of a server its plain address.
    static func addressText(of target: ServerTarget, entry: (server: ServerEntry, way: ServerWay?)) -> String {
        guard case .way = target, let way = entry.way else { return entry.server.address }
        return url(of: way, in: entry.server)?.absoluteString ?? entry.server.address
    }

    private func show(_ location: Location, inNewTab: Bool = false, in context: CommandContext) async {
        if inNewTab, let window = context.window {
            window.openTab(at: location)
        } else if let tab = context.tab {
            await tab.navigate(to: location)
        } else {
            await context.app.openWindow(at: location)
        }
    }

    // MARK: Connecting (SRV-003)

    /// The address of a way, `nil` for values that must not reach another app.
    static func url(of way: ServerWay, in server: ServerEntry) -> URL? {
        guard ServerValidation.problem(of: server, way: way) == nil else { return nil }
        let port = way.port.flatMap(UInt16.init(exactly:))
        return switch way.kind {
        case .ssh:
            // The entry of ~/.ssh/config brings its user, port and keys.
            way.sshAlias.map { RemoteAccessLauncher.sshURL(host: $0, user: nil) } ?? RemoteAccessLauncher.sshURL(host: server.address, port: way.port, user: way.userName)
        case .screenSharing: RemoteAccessLauncher.screenSharingURL(host: server.address, port: port, user: way.userName)
        case .remoteDesktop: RemoteAccessLauncher.rdpURL(host: server.address, port: port ?? 3389)
        default: way.fileAddress(host: server.address)?.fullURL
        }
    }

    private func connect(to server: ServerEntry, over way: ServerWay?, inNewTab: Bool, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let way, way.kind.isKnown else {
            context.report(way?.kind.title ?? ServerFieldProblem.noWays.message, error: true)
            return .performed
        }
        if let problem = ServerValidation.problem(of: server, way: way) {
            context.report(problem.message, error: true)
            return .performed
        }
        // The check runs beside the connection, which never waits for it (SRV-008).
        app.servers.check([server])
        if way.kind.isFiles { return await openFiles(of: server, over: way, inNewTab: inNewTab, in: context) }
        guard let network = environment.network, let url = Self.url(of: way, in: server) else { return .unavailable }
        do throws(RemoteAccessFailure) {
            if way.kind == .ssh, let terminal = environment.terminal, let key = ServerPasswordKey(host: server.address, way: way),
               let password = await app.services.serverPasswords?.password(for: key) {
                do throws(ExplorerError) {
                    try await terminal.openSSH(key, port: way.port, password: password,
                                               terminalBundleIdentifier: app.settings[AppSettings.Keys.integrationsTerminalApp])
                } catch {
                    throw .openFailed(error)
                }
            } else if way.kind == .remoteDesktop {
                try await network.remoteDesktop(host: server.address, port: way.port.flatMap(UInt16.init(exactly:)), user: way.userName)
            } else {
                try await network.openRemoteAddress(url, screenSharingApp: app.settings[AppSettings.Keys.integrationsScreenSharingApp])
            }
        } catch {
            await NetworkCommands.reportRemoteAccessFailure(error, in: context)
            return .performed
        }
        // The app shows its own window; when the server does not answer, the reason is here.
        Task {
            let status = await app.servers.finishedStatus(of: server)
            if let reason = status.failureReason(of: way, in: server) { context.report(reason) }
        }
        return .performed
    }

    private func openFiles(of server: ServerEntry, over way: ServerWay, inNewTab: Bool, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let folder = app.servers.mountedFolder(of: way, in: server) {
            await show(.folder(at: folder), inNewTab: inNewTab, in: context)
            return .performed
        }
        // Without a share the page of the computer lists them.
        if way.kind == .smb, way.path.isEmpty, way.port == nil, way.userName == nil {
            await show(.networkHost(NetworkHost(name: server.name, hostName: server.address)), inNewTab: inNewTab, in: context)
            return .performed
        }
        guard let url = Self.url(of: way, in: server) else { return .unavailable }
        let connection = await NetworkCommands.connect(to: url, in: context, environment: environment) { _ in
            await app.servers.finishedStatus(of: server).failureReason(of: way, in: server)
        }
        switch connection {
        case .cancelled: return .cancelled
        case .failed, .openedRemoteAccess: return .performed
        case .mounted(_, let folder):
            await show(.folder(at: folder), inNewTab: inNewTab, in: context)
            return .performed
        }
    }

    // MARK: Managing (SRV-002, SRV-006)

    private func edit(_ server: ServerEntry, isNew: Bool, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        let list = app.servers.list
        let passwords = app.services.serverPasswords
        let saved = await passwords?.saved(among: list.passwordKeys) ?? []
        let request = ServerEditorRequest(server: server, isNew: isNew, groups: list.groups.map(\.name),
                                          groupName: list.groupID(of: server).flatMap(list.group)?.name ?? "", savedPasswords: saved)
        guard let result = await dialogs.editServer(request, anchor: context.dialogAnchor) else { return .cancelled }
        app.servers.update(isNew ? .addServer : .editServer, windowID: context.window?.id, tabID: context.tab?.id) { list in
            var saved = result.server
            let group = list.groupID(named: result.groupName)
            let moves = !isNew && list.server(saved.id).map { list.groupID(of: $0) != group } == true
            saved.groupID = group
            list.save(saved)
            if moves { list.moveServer(saved.id, toGroup: group) }
        }
        // A login the server no longer uses takes its password along.
        var changes = result.passwordChanges
        for key in saved.intersection(server.passwordKeys).subtracting(app.servers.list.passwordKeys) { changes[key] = .remove }
        do {
            try await passwords?.apply(changes)
        } catch {
            // The server is in the list all the same.
            context.report(error)
            return .performed
        }
        if isNew { context.report(CommandTexts.serverAdded(result.server.name)) }
        return .performed
    }

    /// A new group gets its name in the navigation pane, like a new folder.
    private func addGroup(in context: CommandContext) async -> CommandResult {
        let group = ServerGroup(name: Self.newGroupName(in: context.app.servers.list))
        context.app.servers.update(.addGroup, windowID: context.window?.id, tabID: context.tab?.id) { $0.groups.append(group) }
        return await rename(.group(group.id), in: context) == .performed ? .performed : .unavailable
    }

    static func newGroupName(in list: ServerList) -> String {
        let name = CommandTexts.newServerGroupName
        let taken = Set(list.groups.map { $0.name.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        return (2...).lazy.map { "\(name) (\($0))" }.first { !taken.contains($0.lowercased()) } ?? name
    }

    /// With a name: renames. Without one: edits the row in the navigation pane, shown first when
    /// it is hidden.
    private func rename(_ target: ServerTarget, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if case .string(let name)? = context.payload {
            return app.servers.rename(target, to: name, windowID: context.window?.id, tabID: context.tab?.id) ? .performed : .unavailable
        }
        guard let chrome = context.window?.chrome else { return .unavailable }
        for key in [AppSettings.Keys.uiNavigationPaneVisible, AppSettings.Keys.navigationPaneShowServers] where !app.settings[key] {
            app.set(true, for: key)
            await app.settle(key, at: true)
        }
        return chrome.beginRenamingServerEntry(target) ? .performed : .unavailable
    }

    /// Remove… (SRV-002): asks first. A group with servers offers both: keeping them in the list
    /// without a group (the default) or removing them too.
    private func remove(_ target: ServerTarget, in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs, let name = app.servers.name(of: target) else { return .unavailable }
        var request = AlertRequest(message: CommandTexts.removeServerQuestion(name), informativeText: CommandTexts.removeServerDetail,
                                   buttons: [AlertButton(id: "remove", title: CommandTexts.removeServerButton, role: .destructive), .cancel], style: .warning)
        if case .group(let id) = target {
            request.message = CommandTexts.removeServerGroupQuestion(name)
            let count = app.servers.list.servers(in: id).count
            if count > 0 {
                request.informativeText = CommandTexts.removeServerGroupDetail(servers: count)
                request.buttons = [
                    AlertButton(id: "keepServers", title: CommandTexts.removeServerGroupOnlyButton, role: .default),
                    AlertButton(id: "remove", title: CommandTexts.removeServerGroupAndServersButton, role: .destructive), .cancel,
                ]
            }
        }
        let removed: [ServerEntry] = switch target {
        case .server(let id): app.servers.list.server(id).map { [$0] } ?? []
        case .group(let id): app.servers.list.servers(in: id)
        case .way: []
        }
        let saved = await app.services.serverPasswords?.saved(among: removed.reduce(into: []) { $0.formUnion($1.passwordKeys) }) ?? []
        if !saved.isEmpty { request.informativeText = [request.informativeText, CommandTexts.removeServerPasswords].compactMap { $0 }.joined(separator: " ") }
        let answer = await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID
        guard answer == "remove" || answer == "keepServers" else { return .cancelled }
        app.servers.update(.remove, windowID: context.window?.id, tabID: context.tab?.id) { list in
            switch target {
            case .server(let id): list.removeServer(id)
            case .group(let id): list.removeGroup(id, keepingServers: answer == "keepServers")
            case .way: break
            }
        }
        // Another server with the same login keeps the password.
        do {
            let unused = saved.subtracting(app.servers.list.passwordKeys)
            try await app.services.serverPasswords?.apply(Dictionary(uniqueKeysWithValues: unused.map { ($0, .remove) }))
        } catch {
            context.report(error)
        }
        // The overview of a removed group shows nothing any more.
        if case .group(let id) = target {
            for tab in app.allTabs where tab.location == .servers(group: id) { await tab.replaceLocation(with: .servers(group: nil)) }
        }
        return .performed
    }

    // MARK: Taking over (SRV-009)

    private func importSSHHosts(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let dialogs = app.dialogs else { return .unavailable }
        let hosts: [SSHConfigHost]
        do {
            hosts = try await app.services.servers.sshConfig.hosts().filter { ServerValidation.isValidHost($0.alias) }
        } catch {
            context.report(error)
            return .performed
        }
        guard !hosts.isEmpty else {
            _ = await dialogs.showAlert(AlertRequest(message: CommandTexts.noSSHHosts, informativeText: CommandTexts.noSSHHostsDetail, buttons: [.ok]),
                                        anchor: context.dialogAnchor)
            return .performed
        }
        let list = app.servers.list
        let request = SSHImportRequest(hosts: hosts, existing: Set(list.servers.flatMap(\.ways).compactMap(\.sshAlias)), groups: list.groups.map(\.name))
        guard let result = await dialogs.chooseSSHHosts(request, anchor: context.dialogAnchor), !result.hosts.isEmpty else { return .cancelled }
        app.servers.update(.importServers, windowID: context.window?.id, tabID: context.tab?.id) { list in
            let group = list.groupID(named: result.groupName)
            for host in result.hosts {
                var server = host.server
                server.name = list.uniqueName(server.name)
                server.groupID = group
                list.save(server)
            }
        }
        context.report(CommandTexts.serversImported(result.hosts.count))
        return .performed
    }
}

extension DynamicCommandMenus {
    /// Connect Using ▸: the ways into the server, the default first.
    func serverWayEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard case .server(let id)? = ServerCommands.target(in: context), let server = context.app.servers.list.server(id) else { return [] }
        return server.usableWays.map { way in
            CommandMenuEntry(command: .serverOpen, title: server.title(of: way), payload: .string(way.id.uuidString), symbolName: way.kind.symbolName)
        }
    }
}
