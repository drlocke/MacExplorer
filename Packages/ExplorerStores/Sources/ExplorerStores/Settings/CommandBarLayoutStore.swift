import ExplorerCore
import Foundation
import Synchronization

/// The user's command bar layout `ui.commandBar.items` (CMD-048, OPS-122, Appendix B §B.3.1,
/// D-17, D-30), persisted in its own versioned JSON file (`command-bar.json`).
///
/// A store without a file (or with an unreadable one) shows `CommandBarLayout.defaultItems`.
/// Stored layouts are cleaned with `CommandBarLayout.sanitized`: unknown, duplicate and
/// non-customizable Command IDs are dropped with a log entry (category `stores`) and "…" (See
/// more) is re-added when missing. The layout is global: every window observes ``changes()``.
public final class CommandBarLayoutStore: PersistentStore {
    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["items"]
        /// `nil` = the default layout (not customized).
        var items: [CommandID]?

        init(items: [CommandID]? = nil) { self.items = items }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if c.contains(.items) {
                items = c.decodeLossyArray(String.self, forKey: .items).map(CommandID.init(rawValue:))
            } else {
                items = nil
            }
        }
    }

    private let store: DocumentStore<Document>
    private let broadcaster = ChangeBroadcaster<[CommandID]>()
    private let observers = Mutex<[@Sendable () -> Void]>([])

    private init(store: DocumentStore<Document>) {
        self.store = store
        if let stored = store.document.items {
            let dropped = CommandBarLayout.sanitized(stored).dropped
            if !dropped.isEmpty {
                Log.stores.notice("command-bar.json: dropping \(dropped.map(\.rawValue).joined(separator: ", "), privacy: .public)")
            }
        }
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> CommandBarLayoutStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.commandBar)
        return CommandBarLayoutStore(store: await DocumentStore.open(configuration) { Document() })
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> CommandBarLayoutStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.commandBar)
        return CommandBarLayoutStore(store: DocumentStore.openSynchronously(configuration) { Document() })
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// Whether the user changed the layout.
    public var isCustomized: Bool { store.read { $0.items != nil } }

    /// The base items in bar order (sanitized stored layout, or the default layout).
    public var items: [CommandID] {
        store.read { document in
            document.items.map { CommandBarLayout.sanitized($0).items } ?? CommandBarLayout.defaultItems
        }
    }

    /// Changes of the items (the current items first).
    public func changes() -> AsyncStream<[CommandID]> {
        broadcaster.stream(initial: items)
    }

    func addObserver(_ observer: @escaping @Sendable () -> Void) {
        observers.withLock { $0.append(observer) }
    }

    private func publish() {
        broadcaster.yield(items)
        for observer in observers.withLock({ $0 }) { observer() }
    }

    /// Stores a layout (the Customize Command Bar sheet). The layout is sanitized first; the
    /// dropped IDs are returned. Storing the default layout clears the customization.
    @discardableResult
    public func setItems(_ items: [CommandID]) -> [CommandID] {
        let (clean, dropped) = CommandBarLayout.sanitized(items)
        let stored: [CommandID]? = clean == CommandBarLayout.defaultItems ? nil : clean
        if store.mutate({ $0.items = stored }).changed { publish() }
        return dropped
    }

    /// Adds a command at `index` (appended before "…" when `nil`).
    public func add(_ command: CommandID, at index: Int? = nil) {
        var current = items
        guard !current.contains(CommandCatalog.canonicalID(for: command)) else { return }
        let position = index ?? current.firstIndex(of: .viewSeeMore) ?? current.count
        current.insert(command, at: min(max(position, 0), current.count))
        setItems(current)
    }

    /// Removes a command ("…" cannot be removed).
    public func remove(_ command: CommandID) {
        let id = CommandCatalog.canonicalID(for: command)
        guard !CommandBarLayout.requiredItems.contains(id) else { return }
        setItems(items.filter { $0 != id })
    }

    /// Moves the item at `source` to `destination` (indices of the resulting list).
    public func move(from source: Int, to destination: Int) {
        var current = items
        guard current.indices.contains(source) else { return }
        let item = current.remove(at: source)
        current.insert(item, at: min(max(destination, 0), current.count))
        setItems(current)
    }

    /// *Restore Defaults* of the sheet (after its confirmation, D-10). Returns the previous
    /// layout for undo (`nil` when it was not customized).
    @discardableResult
    public func restoreDefaults() -> [CommandID]? {
        let previous = store.read(\.items)
        if store.mutate({ $0.items = nil }).changed { publish() }
        return previous
    }

    /// Undoes ``restoreDefaults()``.
    public func restoreLayout(_ previous: [CommandID]?) {
        if let previous { setItems(previous) } else { restoreDefaults() }
    }

    /// The explicit `ui.commandBar.items` value for the settings model (`nil` when default).
    public var settingValue: SettingValue? {
        store.read(\.items).map { _ in items.settingValue }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        publish()
    }
}
