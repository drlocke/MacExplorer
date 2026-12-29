import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation
import Observation

/// The server list of the app (SRV-001 … SRV-010): the entries, their changes with Undo, and the
/// status of the servers that were checked.
///
/// A check runs when a server is opened, when an overview is shown and on Check Again. There is
/// no timer: a server nobody looks at is never contacted (SRV-008).
@Observable
public final class ServerCenter {
    /// The servers and groups.
    public private(set) var list: ServerList
    /// The last status of the checked servers.
    public private(set) var statuses: [UUID: ServerStatus] = [:]

    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private let store: ServerListStore
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var checks: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private let observers = ObserverList<Void>()

    init(app: AppModel) {
        self.app = app
        store = app.stores.servers
        list = store.list
        let changes = store.changes()
        changesTask = Task { [weak self] in
            for await list in changes { self?.adopt(list) }
        }
    }

    func stop() {
        changesTask?.cancel()
        for check in checks.values { check.task.cancel() }
        checks.removeAll()
    }

    /// Observes the list and the statuses.
    public func addObserver(_ handler: @escaping () -> Void) -> ObserverToken { observers.add { _ in handler() } }

    private func adopt(_ new: ServerList) {
        guard new != list else { return }
        for old in list.servers {
            // The status of another address or other ways says nothing about this entry.
            let server = new.server(old.id)
            guard server?.address != old.address || server?.ways != old.ways else { continue }
            statuses[old.id] = nil
            checks.removeValue(forKey: old.id)?.task.cancel()
        }
        list = new
        observers.send(())
    }

    // MARK: Entries

    /// The server and way of a target; the default way for a whole server.
    public func entry(of target: ServerTarget) -> (server: ServerEntry, way: ServerWay?)? {
        switch target {
        case .server(let id): list.server(id).map { ($0, $0.defaultWay) }
        case .way(let way, let id): list.server(id).flatMap { server in server.way(way).map { (server, $0) } }
        case .group: nil
        }
    }

    /// The name of a target.
    public func name(of target: ServerTarget) -> String? {
        switch target {
        case .server(let id), .way(_, let id): list.server(id)?.name
        case .group(let id): list.group(id)?.name
        }
    }

    /// The servers an overview shows (`nil`: all).
    public func servers(ofOverview group: UUID?) -> [ServerEntry] { group.map { list.servers(in: $0) } ?? list.serversInOrder }

    /// An undoable change of the list; its name completes "Undo" in the Edit menu.
    public nonisolated enum Action: Hashable, Sendable {
        case addServer, editServer, addGroup, rename, move, remove, importServers

        /// Whether the change may bring servers or groups that the list did not have.
        var addsEntries: Bool { self == .addServer || self == .addGroup || self == .importServers }

        /// "Add Server", "Remove Server" …
        public var title: String {
            switch self {
            case .addServer: loc("servers.undo.addServer")
            case .editServer: loc("servers.undo.editServer")
            case .addGroup: loc("servers.undo.addGroup")
            case .rename: loc("servers.undo.rename")
            case .move: loc("servers.undo.move")
            case .remove: loc("servers.undo.remove")
            case .importServers: loc("servers.undo.import")
            }
        }
    }

    /// Changes the list as one step for Undo (⌘Z, SRV-010). Returns whether anything changed.
    @discardableResult
    public func update(_ action: Action, windowID: UUID? = nil, tabID: UUID? = nil, _ body: (inout ServerList) -> Void) -> Bool {
        guard let undo = store.update(body) else { return false }
        if action.addsEntries { unfoldNewEntries() }
        adopt(store.list)
        app?.undo.register(step(action.title, applying: undo), windowID: windowID, tabID: tabID)
        return true
    }

    /// The section and the groups of new entries unfold in the navigation pane, so their rows can
    /// be seen and renamed (PANE-169). Call it before the list is adopted.
    private func unfoldNewEntries() {
        let new = store.list
        let servers = new.servers.filter { list.server($0.id) == nil }
        guard !servers.isEmpty || new.groups.contains(where: { list.group($0.id) == nil }) else { return }
        app?.setNavigationSection(.servers, expanded: true)
        let folded = Set(servers.compactMap { new.groupID(of: $0) }.filter { new.group($0)?.isCollapsed == true })
        guard !folded.isEmpty else { return }
        store.update { list in
            for index in list.groups.indices where folded.contains(list.groups[index].id) { list.groups[index].isCollapsed = false }
        }
    }

    /// Renames a server or a group; an empty name changes nothing.
    @discardableResult
    public func rename(_ target: ServerTarget, to name: String, windowID: UUID? = nil, tabID: UUID? = nil) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        return update(.rename, windowID: windowID, tabID: tabID) { list in
            switch target {
            case .server(let id), .way(_, let id):
                for index in list.servers.indices where list.servers[index].id == id { list.servers[index].name = name }
            case .group(let id):
                for index in list.groups.indices where list.groups[index].id == id { list.groups[index].name = name }
            }
        }
    }

    /// The position of a server among its siblings, or of a group, and their number.
    public func position(of target: ServerTarget) -> (index: Int, count: Int)? {
        switch target {
        case .server(let id):
            guard let server = list.server(id) else { return nil }
            let siblings = list.servers(in: list.groupID(of: server))
            return siblings.firstIndex { $0.id == id }.map { ($0, siblings.count) }
        case .group(let id): return list.groups.firstIndex { $0.id == id }.map { ($0, list.groups.count) }
        case .way: return nil
        }
    }

    /// Moves a server within its group or a group within the list by one place. Returns the new
    /// position.
    public func move(_ target: ServerTarget, by offset: Int, windowID: UUID? = nil, tabID: UUID? = nil) -> (index: Int, count: Int)? {
        guard let position = position(of: target), (0 ..< position.count).contains(position.index + offset) else { return nil }
        // Insertion positions count before the move.
        let destination = offset > 0 ? position.index + offset + 1 : position.index + offset
        update(.move, windowID: windowID, tabID: tabID) { list in
            switch target {
            case .server(let id): list.moveServer(id, toGroup: list.server(id).flatMap { list.groupID(of: $0) }, at: destination)
            case .group(let id): list.moveGroup(id, to: destination)
            case .way: break
            }
        }
        return self.position(of: target)
    }

    /// Keeps the server of an address the user connected to (SRV-009): a new entry, or one more
    /// way of the entry with the same address. Returns the entry, `nil` for an address no way
    /// in can use.
    @discardableResult
    public func keep(_ url: URL, windowID: UUID? = nil, tabID: UUID? = nil) -> ServerEntry? {
        guard case .reading(let reading) = ServerAddressParser.parse(url.absoluteString), let way = reading.way else { return nil }
        var server = list.servers.first { $0.address.caseInsensitiveCompare(reading.host) == .orderedSame } ?? reading.server
        if !server.hasWay(like: way) { server.ways.append(way) }
        update(.addServer, windowID: windowID, tabID: tabID) { $0.save(server) }
        return server
    }

    private func step(_ actionName: String, applying change: ServerListChange) -> ModelUndoStep {
        ModelUndoStep(actionName: actionName) { [weak self] in
            guard let self, let inverse = self.store.apply(change) else { return nil }
            self.adopt(self.store.list)
            return self.step(actionName, applying: inverse)
        }
    }

    /// Whether the navigation pane shows the servers of a group. This is no step for Undo.
    public func setCollapsed(_ isCollapsed: Bool, group id: UUID) {
        guard let group = list.group(id), group.isCollapsed != isCollapsed else { return }
        store.update { list in
            for index in list.groups.indices where list.groups[index].id == id { list.groups[index].isCollapsed = isCollapsed }
        }
        // The pane folded the row itself; its rows are the same.
        list = store.list
    }

    // MARK: Mounted files

    /// The mounted volumes of a server.
    public func mountedVolumes(of server: ServerEntry) -> [VolumeRecord] {
        app?.network.mountedVolumes(of: NetworkHost(name: server.address, hostName: server.address)) ?? []
    }

    /// The local folder of a file way that is mounted now.
    public func mountedFolder(of way: ServerWay, in server: ServerEntry) -> URL? {
        guard let app, let address = way.fileAddress(host: server.address) else { return nil }
        return NetworkPathParser.mountedURL(for: address, mounts: app.volumes.mountedShares)
    }

    /// Where files dropped on a target go: the folder of its first mounted file way.
    public func dropFolder(of target: ServerTarget) -> URL? {
        switch target {
        case .server(let id): list.server(id).flatMap { server in server.usableWays.lazy.compactMap { self.mountedFolder(of: $0, in: server) }.first }
        case .way: entry(of: target).flatMap { entry in entry.way.flatMap { mountedFolder(of: $0, in: entry.server) } }
        case .group: nil
        }
    }

    // MARK: Reachability (SRV-008)

    /// The status of a server; empty before its first check.
    public func status(of server: ServerEntry) -> ServerStatus { statuses[server.id] ?? ServerStatus() }

    /// Checks servers; a check that runs already is not started twice. `again` ignores what was
    /// found out in the last seconds.
    public func check(_ servers: [ServerEntry], again: Bool = false) {
        guard let checker = app?.services.servers.checker else { return }
        for server in servers {
            if checks[server.id] != nil {
                guard again else { continue }
                checks[server.id]?.task.cancel()
            }
            let token = UUID()
            if statuses[server.id] == nil || again { statuses[server.id] = .checking(server) }
            checks[server.id] = (token, Task { [weak self] in
                await withTaskGroup(of: (UUID, ServerWayStatus).self) { group in
                    for way in server.usableWays {
                        group.addTask { (way.id, await checker.status(of: way, host: server.address, ignoringCache: again)) }
                    }
                    for await (way, status) in group {
                        guard let self, self.checks[server.id]?.token == token else { continue }
                        self.statuses[server.id, default: ServerStatus()].ways[way] = status
                        self.observers.send(())
                    }
                }
                guard let self, self.checks[server.id]?.token == token else { return }
                self.checks[server.id] = nil
            })
        }
        observers.send(())
    }

    /// Waits for the running check of a server and returns its status.
    public func finishedStatus(of server: ServerEntry) async -> ServerStatus {
        if checks[server.id] == nil { check([server]) }
        await checks[server.id]?.task.value
        return status(of: server)
    }
}
