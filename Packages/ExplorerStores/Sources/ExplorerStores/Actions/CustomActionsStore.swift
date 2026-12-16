import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// A user-defined Quick Action (CMD-195): name, symbol, target filter and command.
public struct CustomAction: Hashable, Codable, Sendable, Identifiable {
    /// Where the action is offered.
    public struct Targets: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Selected files.
        public static let files = Targets(rawValue: 1 << 0)
        /// Selected folders.
        public static let folders = Targets(rawValue: 1 << 1)
        /// The background of a folder (nothing selected).
        public static let background = Targets(rawValue: 1 << 2)

        public static let all: Targets = [.files, .folders, .background]
    }

    /// What the action does.
    public enum Command: Hashable, Codable, Sendable {
        /// "Open with app": the selection opens in the application with this bundle identifier.
        case openWithApplication(bundleIdentifier: String)
        /// A shell command template run with `/bin/zsh -lc` in the current folder; `%P` = the
        /// first selected path, `%F` = all selected paths, `%D` = the current folder (every
        /// substituted path is shell-quoted).
        case shell(template: String)
    }

    /// The target an action is asked about.
    public enum Target: Hashable, Sendable {
        /// A selection of items; `contentTypes` are their types (a folder is `.folder`).
        case selection(contentTypes: [UTType], containsFolders: Bool, containsFiles: Bool)
        /// The background of the current folder.
        case background
    }

    public var id: UUID
    public var name: String
    /// An SF Symbol name.
    public var symbolName: String
    public var targets: Targets
    /// UTType identifiers the selection must conform to (all items); empty = any type.
    public var contentTypes: [String]
    public var command: Command
    /// Whether the action appears in Quick Actions ▸.
    public var isEnabled: Bool
    /// Whether the user reviewed the command. Imported actions stay disabled until each command
    /// is approved (MAC-G075), because they run commands.
    public var isApproved: Bool
    public var dateAdded: Date

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "gearshape",
        targets: Targets = [.files],
        contentTypes: [String] = [],
        command: Command,
        isEnabled: Bool = true,
        isApproved: Bool = true,
        dateAdded: Date
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.targets = targets
        self.contentTypes = contentTypes
        self.command = command
        self.isEnabled = isEnabled
        self.isApproved = isApproved
        self.dateAdded = dateAdded
    }

    /// Whether the action is shown: enabled, approved and matching the target (actions whose
    /// filter does not match are hidden, CMD-195).
    public func isOffered(for target: Target) -> Bool {
        isEnabled && isApproved && applies(to: target)
    }

    /// Whether the filter matches the target.
    public func applies(to target: Target) -> Bool {
        switch target {
        case .background:
            return targets.contains(.background)
        case .selection(let types, let containsFolders, let containsFiles):
            if containsFolders && !targets.contains(.folders) { return false }
            if containsFiles && !targets.contains(.files) { return false }
            guard !contentTypes.isEmpty else { return true }
            let wanted = contentTypes.compactMap { UTType($0) }
            guard !wanted.isEmpty else { return true }
            return !types.isEmpty && types.allSatisfy { type in wanted.contains { type.conforms(to: $0) } }
        }
    }

    /// A path quoted for the shell (`'…'`, inner `'` as `'\''`).
    public static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The shell command line of a `shell` template with `%P`, `%F` and `%D` substituted
    /// (`%%` is a literal percent sign); `nil` for "Open with app" actions.
    public func commandLine(selection: [URL], currentFolder: URL) -> String? {
        guard case .shell(let template) = command else { return nil }
        let paths = selection.map { Self.shellQuoted($0.path) }
        var result = ""
        var iterator = template.makeIterator()
        while let character = iterator.next() {
            guard character == "%" else {
                result.append(character)
                continue
            }
            switch iterator.next() {
            case "P": result += paths.first ?? ""
            case "F": result += paths.joined(separator: " ")
            case "D": result += Self.shellQuoted(currentFolder.path)
            case "%": result += "%"
            case let other?: result += "%" + String(other)
            case nil: result += "%"
            }
        }
        return result
    }

    /// The process invocation of a `shell` action: `/bin/zsh -lc <command line>` in
    /// `currentFolder` (run by the Commands package through `ProcessRunning`).
    public func invocation(selection: [URL], currentFolder: URL) -> (executable: URL, arguments: [String], workingDirectory: URL)? {
        guard let line = commandLine(selection: selection, currentFolder: currentFolder) else { return nil }
        return (URL(fileURLWithPath: "/bin/zsh"), ["-lc", line], currentFolder)
    }
}

/// The custom actions and the enabled Shortcuts of Quick Actions ▸ (CMD-195, D-30;
/// `custom-actions.json`). Actions run only after an explicit user choice; nothing is imported
/// automatically, and imported actions stay disabled until their command is approved.
public final class CustomActionsStore: PersistentStore {
    /// The store content.
    public struct Snapshot: Hashable, Sendable {
        public var actions: [CustomAction]
        /// The Shortcuts the user enabled in Settings ▸ Integrations ▸ Quick Actions, in order.
        public var enabledShortcuts: [String]
    }

    /// A removed action with its position (undo).
    public struct RemovedAction: Hashable, Sendable {
        public var action: CustomAction
        public var index: Int
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["actions", "enabledShortcuts"]
        var actions: [CustomAction] = []
        var enabledShortcuts: [String] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            actions = c.decodeLossyArray(CustomAction.self, forKey: .actions)
            enabledShortcuts = c.decodeLossyArray(String.self, forKey: .enabledShortcuts)
        }

        var snapshot: Snapshot { Snapshot(actions: actions, enabledShortcuts: enabledShortcuts) }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let broadcaster = ChangeBroadcaster<Snapshot>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment) {
        self.store = store
        self.environment = environment
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> CustomActionsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.customActions)
        return CustomActionsStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment) -> CustomActionsStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.customActions)
        return CustomActionsStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    public var snapshot: Snapshot { store.read(\.snapshot) }
    /// Every custom action in order.
    public var actions: [CustomAction] { store.read(\.actions) }
    /// The enabled Shortcuts in order.
    public var enabledShortcuts: [String] { store.read(\.enabledShortcuts) }

    /// The actions Quick Actions ▸ offers for a target (enabled, approved, matching).
    public func offeredActions(for target: CustomAction.Target) -> [CustomAction] {
        actions.filter { $0.isOffered(for: target) }
    }

    /// The imported actions that wait for review.
    public var actionsAwaitingApproval: [CustomAction] { actions.filter { !$0.isApproved } }

    /// Changes (the current content first).
    public func changes() -> AsyncStream<Snapshot> { broadcaster.stream(initial: snapshot) }

    @discardableResult
    private func mutate<T>(_ body: (inout Document) -> T) -> T {
        let outcome = store.mutateReturningDocument(body)
        if outcome.changed { broadcaster.yield(outcome.document.snapshot) }
        return outcome.result
    }

    // MARK: Actions

    /// Adds an action the user created (it is approved, since the user wrote it).
    @discardableResult
    public func add(name: String, symbolName: String = "gearshape", targets: CustomAction.Targets = [.files], contentTypes: [String] = [], command: CustomAction.Command) -> CustomAction {
        let action = CustomAction(name: name, symbolName: symbolName, targets: targets, contentTypes: contentTypes, command: command, dateAdded: environment.clock.now())
        mutate { $0.actions.append(action) }
        return action
    }

    /// Replaces an action (editing keeps its approval only when the command is unchanged).
    public func update(_ action: CustomAction) {
        mutate { document in
            guard let index = document.actions.firstIndex(where: { $0.id == action.id }) else { return }
            var updated = action
            if document.actions[index].command != action.command && !document.actions[index].isApproved { updated.isApproved = false }
            document.actions[index] = updated
        }
    }

    /// Enables or disables an action (an unapproved action cannot be enabled).
    public func setEnabled(_ enabled: Bool, for id: UUID) {
        mutate { document in
            guard let index = document.actions.firstIndex(where: { $0.id == id }) else { return }
            guard !enabled || document.actions[index].isApproved else { return }
            document.actions[index].isEnabled = enabled
        }
    }

    /// Approves the command of an imported action after the user reviewed it (MAC-G075); the
    /// action is enabled.
    public func approve(_ id: UUID) {
        mutate { document in
            guard let index = document.actions.firstIndex(where: { $0.id == id }) else { return }
            document.actions[index].isApproved = true
            document.actions[index].isEnabled = true
        }
    }

    /// Removes an action; returns it for undo.
    @discardableResult
    public func remove(_ id: UUID) -> RemovedAction? {
        mutate { document -> RemovedAction? in
            guard let index = document.actions.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedAction(action: document.actions.remove(at: index), index: index)
        }
    }

    /// Undoes ``remove(_:)``.
    public func restore(_ removed: RemovedAction) {
        mutate { document in
            guard !document.actions.contains(where: { $0.id == removed.action.id }) else { return }
            document.actions.insert(removed.action, at: min(max(removed.index, 0), document.actions.count))
        }
    }

    /// Moves an action within the list.
    public func move(from source: Int, to destination: Int) {
        mutate { document in
            guard document.actions.indices.contains(source) else { return }
            let action = document.actions.remove(at: source)
            document.actions.insert(action, at: min(max(destination, 0), document.actions.count))
        }
    }

    /// Imports actions (MAC-G075): every imported action gets a new identity and stays disabled
    /// and unapproved until its command is reviewed. `replacing` removes the current actions
    /// first. Returns the imported actions.
    @discardableResult
    public func importActions(_ imported: [CustomAction], replacing: Bool) -> [CustomAction] {
        let date = environment.clock.now()
        let prepared = imported.map { action -> CustomAction in
            var copy = action
            copy.id = UUID()
            copy.isApproved = false
            copy.isEnabled = false
            copy.dateAdded = date
            return copy
        }
        mutate { document in
            if replacing { document.actions.removeAll() }
            document.actions.append(contentsOf: prepared)
        }
        return prepared
    }

    // MARK: Shortcuts

    /// Enables or disables a Shortcut from the Shortcuts app for Quick Actions ▸.
    public func setShortcutEnabled(_ enabled: Bool, name: String) {
        mutate { document in
            if enabled {
                if !document.enabledShortcuts.contains(name) { document.enabledShortcuts.append(name) }
            } else {
                document.enabledShortcuts.removeAll { $0 == name }
            }
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        broadcaster.yield(snapshot)
    }
}
