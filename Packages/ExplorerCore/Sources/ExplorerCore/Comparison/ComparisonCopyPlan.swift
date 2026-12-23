import Foundation

/// What copying pairs to one side would change, shown before anything is written (CMP-008).
public struct ComparisonCopyPlan: Hashable, Sendable {
    /// What happens to an item.
    public enum Action: Hashable, Sendable {
        /// The item is new on the target side.
        case create
        /// The item replaces an older one.
        case replaceOlder
        /// The item replaces one with the same date.
        case replace
        /// The item replaces a newer one.
        case replaceNewer

        /// Whether an existing item is replaced.
        public var replaces: Bool { self != .create }
    }

    /// One copied item. A folder that is missing on the target side is copied as a whole.
    public struct Item: Hashable, Sendable {
        /// The relative path on the source side.
        public var sourcePath: String
        /// The relative path on the target side.
        public var targetPath: String
        /// What happens.
        public var action: Action
        /// Whether the item is a folder that is copied with its contents.
        public var isFolder: Bool
        /// The files and folders the item stands for.
        public var itemCount: Int
        /// The bytes to copy.
        public var size: Int64
        /// The replaced item, for the check that it is still the one the user saw.
        public var replaced: ComparisonEntry?

        /// An item.
        public init(sourcePath: String, targetPath: String, action: Action, isFolder: Bool = false, itemCount: Int = 1, size: Int64 = 0,
                    replaced: ComparisonEntry? = nil) {
            self.sourcePath = sourcePath
            self.targetPath = targetPath
            self.action = action
            self.isFolder = isFolder
            self.itemCount = itemCount
            self.size = size
            self.replaced = replaced
        }
    }

    /// The side the items are copied to.
    public var target: ComparisonSide
    /// The copied items in tree order.
    public var items: [Item]
    /// Pairs left out because a folder stands against a file.
    public var kindMismatches: [String]
    /// Pairs left out because a side could not be read.
    public var unreadable: [String]

    /// Whether nothing would be copied.
    public var isEmpty: Bool { items.isEmpty }
    /// The files and folders that are new on the target side.
    public var createdCount: Int { items.filter { !$0.action.replaces }.reduce(0) { $0 + $1.itemCount } }
    /// The replaced items.
    public var replacedCount: Int { items.filter(\.action.replaces).count }
    /// The replaced items that are newer than the copy.
    public var newerReplacedCount: Int { items.filter { $0.action == .replaceNewer }.count }
    /// All copied files and folders.
    public var totalCount: Int { createdCount + replacedCount }
    /// The bytes to copy.
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    /// Whether the user has to see the plan first: more than one item, or something is replaced.
    public var needsConfirmation: Bool { totalCount > 1 || replacedCount > 0 }

    /// The plan for copying `selection` (pair indices, folders with their contents) to `target`.
    /// Only pairs that `filter` shows are copied, so the plan never touches a hidden row.
    public init(tree: ComparisonTree, selection: some Sequence<Int>, to target: ComparisonSide, filter: Set<ComparisonState> = Set(ComparisonState.allCases)) {
        self.target = target
        items = []
        kindMismatches = []
        unreadable = []
        let source = target.other
        let pairs = tree.pairs
        var next = 0
        for start in Set(selection).sorted() where start >= next && pairs.indices.contains(start) {
            let end = max(pairs[start].subtreeEnd, start + 1)
            var index = start
            while index < end {
                let pair = pairs[index]
                let state = tree.states[index]
                let after = max(pair.subtreeEnd, index + 1)
                guard let entry = pair.entry(source) else {
                    index = after
                    continue
                }
                if state == .unreadable {
                    if filter.contains(state) { unreadable.append(pair.relativePath) }
                    index = after
                    continue
                }
                guard let existing = pair.entry(target) else {
                    if filter.contains(state) {
                        let contents = pairs[index ..< after]
                        items.append(Item(sourcePath: pair.path(source), targetPath: Self.targetPath(of: index, in: pairs, target: target),
                                          action: .create, isFolder: entry.kind.isContainer, itemCount: contents.count,
                                          size: contents.reduce(0) { $0 + ($1.entry(source)?.size ?? 0) }))
                    }
                    index = after
                    continue
                }
                if pair.isKindMismatch {
                    if filter.contains(state) { kindMismatches.append(pair.relativePath) }
                    index = after
                    continue
                }
                if pair.isContainer {
                    index += 1
                    continue
                }
                if state != .same, filter.contains(state) {
                    let action: Action = switch pair.newerSide {
                    case nil: .replace
                    case source: .replaceOlder
                    default: .replaceNewer
                    }
                    items.append(Item(sourcePath: pair.path(source), targetPath: pair.path(target), action: action, size: entry.size, replaced: existing))
                }
                index = after
            }
            next = end
        }
    }

    /// The path a missing item gets: below the target's spelling of the nearest folder that
    /// exists there.
    private static func targetPath(of index: Int, in pairs: [ComparisonPair], target: ComparisonSide) -> String {
        var names: [String] = []
        var current: Int? = index
        while let position = current {
            let pair = pairs[position]
            if pair.entry(target) != nil { return ([pair.path(target)] + names.reversed()).joined(separator: "/") }
            names.append((pair.left ?? pair.right)?.name ?? "")
            current = pair.parent
        }
        return names.reversed().joined(separator: "/")
    }
}
