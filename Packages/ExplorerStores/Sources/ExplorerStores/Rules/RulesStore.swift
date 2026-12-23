import ExplorerCore
import Foundation

/// The automatic rules in the user's order (RULE-001, `rules.json`), and what they did and
/// handled (``RuleHistory``, RULE-007, RULE-009, `rule-history.json`).
///
/// Two files: the rules are the user's work and change rarely, the history changes with every
/// handled item and can be lost without harm.
public final class RulesStore: PersistentStore {
    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["rules"]
        var rules: [FileRule] = []

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rules = c.decodeLossyArray(FileRule.self, forKey: .rules)
        }
    }

    struct HistoryDocument: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["history"]
        var history = RuleHistory()

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            history = (try? c.decodeIfPresent(RuleHistory.self, forKey: .history)) ?? RuleHistory()
        }
    }

    private let store: DocumentStore<Document>
    private let historyStore: DocumentStore<HistoryDocument>
    private let broadcaster = ChangeBroadcaster<[FileRule]>()

    private init(store: DocumentStore<Document>, historyStore: DocumentStore<HistoryDocument>) {
        self.store = store
        self.historyStore = historyStore
    }

    /// Opens the store, reading its files off the caller's thread.
    public static func open(_ environment: StoreEnvironment) async -> RulesStore {
        async let store = DocumentStore.open(environment.fileConfiguration(for: Document.self, fileName: StoreFileName.rules)) { Document() }
        async let history = DocumentStore.open(environment.fileConfiguration(for: HistoryDocument.self, fileName: StoreFileName.ruleHistory)) { HistoryDocument() }
        return await RulesStore(store: store, historyStore: history)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// The rules in order.
    public var rules: [FileRule] { store.read(\.rules) }

    /// What the rules did and handled.
    public var history: RuleHistory { historyStore.read(\.history) }

    /// Changes of the rules (the current ones first).
    public func changes() -> AsyncStream<[FileRule]> { broadcaster.stream(initial: rules) }

    /// Changes the rules.
    public func updateRules(_ body: (inout [FileRule]) -> Void) {
        let outcome = store.mutateReturningDocument { body(&$0.rules) }
        if outcome.changed { broadcaster.yield(outcome.document.rules) }
    }

    /// Changes the history.
    public func updateHistory(_ body: (inout RuleHistory) -> Void) {
        _ = historyStore.mutateReturningDocument { body(&$0.history) }
    }

    /// Empties the activity list (Clear MacExplorer History); the rules still know what they
    /// already handled.
    public func clearActivity() {
        updateHistory { $0.activities = [] }
    }

    public func flush() async {
        await store.flush()
        await historyStore.flush()
    }

    public func flushSynchronously() {
        store.flushSynchronously()
        historyStore.flushSynchronously()
    }

    public func reset() {
        store.reset()
        historyStore.reset()
        broadcaster.yield([])
    }
}
