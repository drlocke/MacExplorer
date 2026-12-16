import ExplorerCore
import Foundation

/// Collects the changes a warm background tab receives until it becomes visible again
/// (TABS-G13 step 3): the catch-up then re-stats only the reported names, at most
/// ``capacity`` (2 000) per tab. Beyond the cap, or after an event that lost information
/// (`MustScanSubDirs`, dropped events), ``requiresRescan`` asks for a full re-enumeration diff.
public struct ChangeAccumulator: Sendable, Hashable {
    /// The largest number of distinct names kept before falling back to a full rescan.
    public static let defaultCapacity = 2_000

    private enum Change: Hashable, Sendable {
        case added, removed, modified
    }

    public let capacity: Int
    private var changes: [URL: Change] = [:]
    private var order: [URL] = []
    /// A full re-enumeration is needed.
    public private(set) var requiresRescan = false

    public init(capacity: Int = ChangeAccumulator.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// The number of distinct names waiting for a re-stat.
    public var pendingCount: Int { changes.count }

    /// Whether nothing is pending.
    public var isEmpty: Bool { changes.isEmpty && !requiresRescan }

    /// Adds a change set. The latest state of a name wins, except that a modification of a
    /// newly added item keeps it "added".
    public mutating func add(_ set: DirectoryChangeSet) {
        if set.requiresRescan { markRescan() }
        guard !requiresRescan else { return }
        for url in set.added { record(url, .added) }
        for url in set.modified { record(url, changes[url] == .added ? .added : .modified) }
        for url in set.removed { record(url, .removed) }
        if changes.count > capacity { markRescan() }
    }

    /// Returns the pending changes as one change set and resets the accumulator.
    public mutating func take() -> DirectoryChangeSet {
        defer {
            changes = [:]
            order = []
            requiresRescan = false
        }
        guard !requiresRescan else { return DirectoryChangeSet(requiresRescan: true) }
        var set = DirectoryChangeSet()
        for url in order {
            switch changes[url] {
            case .added?: set.added.append(url)
            case .removed?: set.removed.append(url)
            case .modified?: set.modified.append(url)
            case nil: break
            }
        }
        return set
    }

    private mutating func record(_ url: URL, _ change: Change) {
        if changes[url] == nil { order.append(url) }
        changes[url] = change
    }

    private mutating func markRescan() {
        requiresRescan = true
        changes = [:]
        order = []
    }
}
