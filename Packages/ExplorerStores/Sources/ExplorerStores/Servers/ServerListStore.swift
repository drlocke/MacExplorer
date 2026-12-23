import ExplorerCore
import Foundation

/// The servers and their groups (SRV-001, `servers.json`). Every window shows the same list
/// (``changes()``). It holds no passwords.
public final class ServerListStore: PersistentStore {
    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["groups", "servers"]
        var groups: [ServerGroup] = []
        var servers: [ServerEntry] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            groups = c.decodeLossyArray(ServerGroup.self, forKey: .groups)
            servers = c.decodeLossyArray(ServerEntry.self, forKey: .servers)
        }

        var list: ServerList {
            get { ServerList(groups: groups, servers: servers) }
            set {
                groups = newValue.groups
                servers = newValue.servers
            }
        }
    }

    private let store: DocumentStore<Document>
    private let broadcaster = ChangeBroadcaster<ServerList>()

    private init(store: DocumentStore<Document>) {
        self.store = store
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> ServerListStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.servers)
        return ServerListStore(store: await DocumentStore.open(configuration) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The list.
    public var list: ServerList { store.read(\.list) }

    /// Changes of the list (the current one first).
    public func changes() -> AsyncStream<ServerList> { broadcaster.stream(initial: list) }

    /// Changes the list. Returns what undoes the change with ``apply(_:)``, `nil` when nothing
    /// changed.
    @discardableResult
    public func update(_ body: (inout ServerList) -> Void) -> ServerListChange? {
        var undo = ServerListChange()
        let outcome = store.mutateReturningDocument { document in
            let before = document.list
            var after = before
            body(&after)
            undo = after.changes(to: before)
            if !undo.isEmpty { document.list = after }
        }
        guard outcome.changed, !undo.isEmpty else { return nil }
        broadcaster.yield(outcome.document.list)
        return undo
    }

    /// Applies a change (Undo, Redo) and returns the one that reverts it. Entries changed since
    /// stay as they are now.
    @discardableResult
    public func apply(_ change: ServerListChange) -> ServerListChange? { update { $0.apply(change) } }

    /// Takes over an exported list (MAC-G075): entries with the same identity are replaced, a group
    /// with the name of an existing one joins it.
    public func importList(_ imported: ServerList, replacing: Bool) {
        update { list in
            guard !replacing else {
                list = imported
                return
            }
            var groupIDs: [UUID: UUID] = [:]
            for group in imported.groups {
                if list.group(group.id) != nil {
                    groupIDs[group.id] = group.id
                } else if let same = list.groups.first(where: { $0.name.caseInsensitiveCompare(group.name) == .orderedSame }) {
                    groupIDs[group.id] = same.id
                } else {
                    list.groups.append(group)
                    groupIDs[group.id] = group.id
                }
            }
            for var server in imported.servers {
                server.groupID = server.groupID.flatMap { groupIDs[$0] }
                list.save(server)
            }
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        broadcaster.yield(ServerList())
    }
}
