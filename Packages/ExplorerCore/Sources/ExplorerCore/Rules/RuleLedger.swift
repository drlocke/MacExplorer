import Foundation

/// The two identities of an item for the rules (RULE-009), as stable hashes (no path is stored).
public struct RuleItemKey: Hashable, Sendable {
    /// The path.
    public var path: UInt64
    /// The path and the moment the item came to its folder: the same until it leaves.
    public var appearance: UInt64
    /// The path, size and modification date: new after every save.
    public var version: UInt64

    /// The keys of an item.
    public init(_ item: FileItem) {
        let path = Location.normalizedPath(item.url.path(percentEncoded: false))
        self.path = Self.path(of: item.url)
        appearance = Self.hash("a\0\(path)\0\(Self.seconds(item.dateAdded ?? item.dateCreated))")
        version = Self.hash("v\0\(path)\0\(item.isFolderLike ? 0 : item.size ?? 0)\0\(Self.seconds(item.dateModified))")
    }

    /// The path key of a URL.
    public static func path(of url: URL) -> UInt64 {
        hash(Location.normalizedPath(url.path(percentEncoded: false)))
    }

    /// The key a trigger goes by.
    public func handled(by event: RuleTrigger.Event) -> UInt64 {
        event == .itemAdded ? appearance : version
    }

    private static func seconds(_ date: Date?) -> Int64 {
        guard let date, abs(date.timeIntervalSince1970) < 1e12 else { return 0 }
        return Int64(date.timeIntervalSince1970.rounded(.down))
    }

    /// FNV-1a over the UTF-8 bytes: the same in every run.
    static func hash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }
}

/// Which rules already handled which item versions (RULE-009).
///
/// The results of a rule inherit the rules of the item they came from. So a rule never handles
/// the same version twice, and a circle of rules (A moves to B, B moves back to A) ends after one
/// round, because the item that comes back was already handled by the first rule.
public struct RuleLedger: Hashable, Codable, Sendable {
    /// The most item versions remembered; the oldest go first.
    public static let capacity = 20_000

    private struct Entry: Hashable, Codable, Sendable {
        var key: UInt64
        var rules: Set<UUID>
    }

    /// In the order they were recorded; ``index`` finds them.
    private var entries: [Entry] = []
    private var index: [UInt64: Int] = [:]

    /// An empty ledger.
    public init() {}

    /// The rules that handled an item or something it was made from.
    public func rules(for key: RuleItemKey) -> Set<UUID> {
        rules(key.appearance).union(rules(key.version))
    }

    private func rules(_ key: UInt64) -> Set<UUID> {
        index[key].map { entries[$0].rules } ?? []
    }

    /// Whether a rule already handled this version of an item.
    public func hasHandled(_ key: RuleItemKey, rule: UUID, event: RuleTrigger.Event) -> Bool {
        rules(key.handled(by: event)).contains(rule)
    }

    /// Records that rules handled an item.
    public mutating func record(_ key: RuleItemKey, rules: Set<UUID>) {
        guard !rules.isEmpty else { return }
        for key in [key.appearance, key.version] {
            if let position = index[key] {
                entries[position].rules.formUnion(rules)
            } else {
                index[key] = entries.count
                entries.append(Entry(key: key, rules: rules))
            }
        }
        if entries.count > Self.capacity { trim() }
    }

    /// Forgets a rule (deleted, changed, or turned on for the existing items).
    public mutating func forget(rule: UUID) {
        entries = entries.compactMap { entry in
            var entry = entry
            entry.rules.remove(rule)
            return entry.rules.isEmpty ? nil : entry
        }
        reindex()
    }

    private mutating func trim() {
        // A tenth at a time, so a full ledger is not rebuilt for every item.
        entries.removeFirst(entries.count - Self.capacity * 9 / 10)
        reindex()
    }

    private mutating func reindex() {
        index = Dictionary(entries.enumerated().map { ($1.key, $0) }) { _, new in new }
    }

    /// The number of remembered item versions.
    public var count: Int { entries.count }

    public init(from decoder: any Decoder) throws {
        entries = try decoder.singleValueContainer().decode([Entry].self)
        reindex()
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(entries)
    }
}

/// What a folder looked like when a rule last saw it. Needed where the date an item was added is
/// not enough: for rules about changed items, and on drives that do not record that date.
public struct RuleBaseline: Hashable, Codable, Sendable {
    /// The known items: path hash → the version seen.
    public private(set) var items: [UInt64: UInt64] = [:]

    /// An empty baseline.
    public init() {}

    /// Whether an item is known, and in which version.
    public subscript(path: UInt64) -> UInt64? { items[path] }

    /// Remembers what a folder holds now. Items that are gone are forgotten, so they count as
    /// new when they come back.
    public mutating func update(with listing: [FileItem], event: RuleTrigger.Event) {
        items = Dictionary(listing.filter { Self.needsBaseline($0, event: event) }.map { item in
            let key = RuleItemKey(item)
            return (key.path, event == .itemChanged ? key.version : key.appearance)
        }) { _, new in new }
    }

    /// Takes over what an older baseline knew about some paths (nothing, if it did not know them).
    public mutating func keep(from old: RuleBaseline, for paths: Set<UInt64>) {
        for path in paths { items[path] = old.items[path] }
    }

    /// Whether an item can only be judged with a baseline.
    public static func needsBaseline(_ item: FileItem, event: RuleTrigger.Event) -> Bool {
        event == .itemChanged || item.dateAdded == nil
    }

    public init(from decoder: any Decoder) throws {
        // Pairs in one flat list keep the file small.
        let values = try decoder.singleValueContainer().decode([UInt64].self)
        for index in stride(from: 0, to: values.count - 1, by: 2) { items[values[index]] = values[index + 1] }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(items.sorted { $0.key < $1.key }.flatMap { [$0.key, $0.value] })
    }
}

public extension FileRule {
    /// What a rule without a baseline starts from: everything the folder holds now, so that items
    /// without a date added are left alone (RULE-008), or nothing if the user included them.
    func firstBaseline(for items: [FileItem]) -> RuleBaseline {
        var baseline = RuleBaseline()
        if !includesExistingItems { baseline.update(with: items, event: trigger.event) }
        return baseline
    }

    /// Whether the trigger is about an item (RULE-008): it appeared or changed after the rule was
    /// turned on, or the user included the existing items. Conditions and ledger are checked
    /// separately.
    func isTriggered(by item: FileItem, baseline: RuleBaseline) -> Bool {
        guard let activeSince else { return false }
        let key = RuleItemKey(item)
        // Dates have whole seconds on some drives.
        let start = activeSince.addingTimeInterval(-1)
        if trigger.event == .itemChanged {
            if let seen = baseline[key.path] { return seen != key.version && (item.dateModified ?? .distantFuture) >= start }
            return includesExistingItems && (item.dateAdded ?? item.dateCreated ?? .distantPast) < start
        }
        if includesExistingItems { return true }
        if let dateAdded = item.dateAdded { return dateAdded >= start }
        return baseline[key.path] != key.appearance
    }
}

/// Stops a rule that acts far too often (RULE-009): the same item again and again, or more items
/// than any folder normally gets.
public struct RuleRateGuard: Sendable {
    /// The observed time.
    public static let interval: TimeInterval = 600
    /// How often the same path may be handled within ``interval``.
    public static let sameItemLimit = 5
    /// The same for rules about changes: a document that is saved every few seconds is normal.
    public static let sameChangedItemLimit = 60
    /// How many items a rule may handle within ``interval``.
    public static let itemLimit = 2_000

    private var runs: [(path: UInt64, date: Date)] = []

    /// A guard for one rule.
    public init() {}

    /// Records that the rule is about to handle an item; returns why it has to pause instead.
    public mutating func record(_ key: RuleItemKey, event: RuleTrigger.Event = .itemAdded, at date: Date) -> RulePause.Reason? {
        runs.removeAll { date.timeIntervalSince($0.date) > Self.interval }
        if runs.count(where: { $0.path == key.path }) >= (event == .itemChanged ? Self.sameChangedItemLimit : Self.sameItemLimit) { return .sameItem }
        if runs.count >= Self.itemLimit { return .tooManyItems }
        runs.append((key.path, date))
        return nil
    }
}
