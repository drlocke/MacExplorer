import ExplorerCore
import Foundation

/// The saved workspaces in the user's order (TAB-085, `workspaces.json`). Every window lists the
/// same workspaces (``changes()``). A workspace changes only when the user updates it.
public final class WorkspaceStore: PersistentStore {
    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["workspaces"]
        var workspaces: [Workspace] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            workspaces = c.decodeLossyArray(Workspace.self, forKey: .workspaces).filter { !$0.tabs.isEmpty }
        }
    }

    private let store: DocumentStore<Document>
    private let broadcaster = ChangeBroadcaster<[Workspace]>()

    private init(store: DocumentStore<Document>) {
        self.store = store
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> WorkspaceStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.workspaces)
        return WorkspaceStore(store: await DocumentStore.open(configuration) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The workspaces in order.
    public var workspaces: [Workspace] { store.read(\.workspaces) }

    /// Changes of the workspaces (the current ones first).
    public func changes() -> AsyncStream<[Workspace]> { broadcaster.stream(initial: workspaces) }

    /// A workspace by identity.
    public func workspace(_ id: UUID) -> Workspace? { workspaces.first { $0.id == id } }

    private func mutate(_ body: (inout [Workspace]) -> Void) {
        let outcome = store.mutateReturningDocument { body(&$0.workspaces) }
        if outcome.changed { broadcaster.yield(outcome.document.workspaces) }
    }

    /// Adds a workspace at the end, or replaces the one with the same identity in place.
    public func save(_ workspace: Workspace) {
        guard !workspace.tabs.isEmpty else { return }
        mutate { list in
            if let index = list.firstIndex(where: { $0.id == workspace.id }) { list[index] = workspace } else { list.append(workspace) }
        }
    }

    /// Renames a workspace; an empty name is refused.
    @discardableResult
    public func rename(_ id: UUID, to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, workspace(id) != nil else { return false }
        change(id) { $0.name = name }
        return true
    }

    /// Changes the symbol of a workspace.
    public func setSymbol(_ symbolName: String, for id: UUID) {
        change(id) { $0.symbolName = symbolName }
    }

    private func change(_ id: UUID, _ body: (inout Workspace) -> Void) {
        mutate { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            body(&list[index])
        }
    }

    /// Moves a workspace by a number of places (negative: up); returns its new index.
    @discardableResult
    public func move(_ id: UUID, by offset: Int) -> Int? {
        guard let index = workspaces.firstIndex(where: { $0.id == id }), workspaces.indices.contains(index + offset) else { return nil }
        mutate { list in
            guard let index = list.firstIndex(where: { $0.id == id }), list.indices.contains(index + offset) else { return }
            list.insert(list.remove(at: index), at: index + offset)
        }
        return index + offset
    }

    /// Removes a workspace. Its folders stay untouched.
    public func remove(_ id: UUID) {
        mutate { $0.removeAll { $0.id == id } }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        broadcaster.yield([])
    }
}
