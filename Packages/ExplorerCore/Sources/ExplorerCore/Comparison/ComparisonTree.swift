import Foundation

/// An item of one side of a comparison (CMP-002).
public struct ComparisonEntry: Hashable, Sendable {
    /// What the item is; a package is compared like a folder.
    public enum Kind: Hashable, Sendable {
        /// A regular file.
        case file
        /// A folder.
        case folder
        /// A package: shown with its own icon, compared like a folder.
        case package
        /// A symbolic link with its target; links are compared by their target, never followed.
        case link(target: String)
        /// A socket, device or pipe: listed, never read.
        case special

        /// Whether the item has children in the comparison.
        public var isContainer: Bool { self == .folder || self == .package }
    }

    /// The name on disk.
    public var name: String
    /// What the item is.
    public var kind: Kind
    /// The size in bytes (0 for folders).
    public var size: Int64
    /// The modification date.
    public var modified: Date
    /// The contents are only in the cloud: comparing them would download the file.
    public var isCloudOnly: Bool

    /// An item.
    public init(name: String, kind: Kind, size: Int64 = 0, modified: Date = .distantPast, isCloudOnly: Bool = false) {
        self.name = name
        self.kind = kind
        self.size = size
        self.modified = modified
        self.isCloudOnly = isCloudOnly
    }
}

/// What is known about the contents of a pair.
public enum ComparisonVerdict: Hashable, Sendable {
    /// Only size and date were compared.
    case undecided
    /// The contents are the same.
    case equal
    /// The contents differ.
    case different
    /// A side could not be read.
    case unreadable
}

/// The state of a pair as the comparison shows and filters it (CMP-003).
public enum ComparisonState: String, Hashable, Sendable, CaseIterable, Codable {
    /// The same on both sides.
    case same
    /// Different, without a newer side.
    case different
    /// Different, the left item is newer.
    case leftNewer
    /// Different, the right item is newer.
    case rightNewer
    /// Only on the left side.
    case onlyLeft
    /// Only on the right side.
    case onlyRight
    /// A side could not be read.
    case unreadable

    /// Whether the state is a difference.
    public var isDifference: Bool { self != .same }
}

/// Two items with the same relative path, or one item without a counterpart.
public struct ComparisonPair: Hashable, Sendable {
    /// The path below the compared folders, with the names of the left side where both exist.
    public var relativePath: String
    /// The left item.
    public var left: ComparisonEntry?
    /// The right item.
    public var right: ComparisonEntry?
    /// The index of the parent pair, `nil` at the top level.
    public var parent: Int?
    /// The depth below the compared folders (0 = top level).
    public var depth: Int
    /// The index after the last descendant: descendants are `index + 1 ..< subtreeEnd`.
    public var subtreeEnd: Int
    /// The knowledge about the contents (files and links; folders derive their state).
    public var verdict: ComparisonVerdict
    /// The relative path on the right side where its spelling differs (case, Unicode form).
    public var rightRelativePath: String?

    /// A pair.
    public init(relativePath: String, left: ComparisonEntry?, right: ComparisonEntry?, parent: Int? = nil, depth: Int = 0, subtreeEnd: Int = 0,
                verdict: ComparisonVerdict = .undecided, rightRelativePath: String? = nil) {
        self.relativePath = relativePath
        self.left = left
        self.right = right
        self.parent = parent
        self.depth = depth
        self.subtreeEnd = subtreeEnd
        self.verdict = verdict
        self.rightRelativePath = rightRelativePath
    }

    /// The item of a side.
    public func entry(_ side: ComparisonSide) -> ComparisonEntry? { side == .left ? left : right }

    /// The relative path on a side.
    public func path(_ side: ComparisonSide) -> String { side == .right ? rightRelativePath ?? relativePath : relativePath }

    /// The displayed name.
    public var name: String { FileNameCodec.display(fromPOSIX: (left ?? right)?.name ?? "") }

    /// Whether the pair has children: a folder on every side that exists.
    public var isContainer: Bool {
        switch (left?.kind.isContainer, right?.kind.isContainer) {
        case (true?, true?), (true?, nil), (nil, true?): true
        default: false
        }
    }

    /// One side is a folder, the other a file or a link: they cannot replace each other.
    public var isKindMismatch: Bool {
        guard let left, let right else { return false }
        return Self.group(left.kind) != Self.group(right.kind)
    }

    private static func group(_ kind: ComparisonEntry.Kind) -> Int {
        switch kind {
        case .file: 0
        case .folder, .package: 1
        case .link: 2
        case .special: 3
        }
    }

    /// The side with the newer date, `nil` when the dates are equal (2 s tolerance: FAT drives
    /// store even seconds only).
    public var newerSide: ComparisonSide? {
        guard let left, let right else { return nil }
        let difference = left.modified.timeIntervalSince(right.modified)
        guard abs(difference) > ComparisonTree.dateTolerance else { return nil }
        return difference > 0 ? .left : .right
    }

    /// The state of the pair itself; the state of a folder comes from ``ComparisonTree/states``.
    public var ownState: ComparisonState {
        guard let left else { return .onlyRight }
        guard let right else { return .onlyLeft }
        if verdict == .unreadable { return .unreadable }
        if isKindMismatch { return .different }
        if isContainer { return .same }
        switch verdict {
        case .equal: return .same
        case .undecided where left.size == right.size && newerSide == nil: return .same
        default:
            switch newerSide {
            case .left: return .leftNewer
            case .right: return .rightNewer
            case nil: return .different
            }
        }
    }

    /// Whether the contents have to be read to know whether the pair is the same.
    public var needsContentComparison: Bool {
        guard verdict == .undecided, let left, let right, left.kind == .file, right.kind == .file else { return false }
        return left.size == right.size && !left.isCloudOnly && !right.isCloudOnly
    }
}

/// The aligned trees of two folders (CMP-002): the pairs in display order (depth first, folders
/// before files, natural name order), with the state of every pair.
public struct ComparisonTree: Hashable, Sendable {
    /// Dates that differ by at most this much count as equal.
    public static let dateTolerance: TimeInterval = 2

    /// The pairs, depth first.
    public private(set) var pairs: [ComparisonPair]
    /// The state per pair. A folder on both sides is ``ComparisonState/different`` when anything
    /// in it differs.
    public private(set) var states: [ComparisonState]
    /// Whether the state of the pair rests on size and date only (folders: of any descendant).
    public private(set) var unverified: [Bool]

    /// The tree of `pairs`.
    public init(pairs: [ComparisonPair] = []) {
        self.pairs = pairs
        states = []
        unverified = []
        recompute()
    }

    /// Stores contents results and updates the states.
    public mutating func apply(_ verdicts: [Int: ComparisonVerdict]) {
        guard !verdicts.isEmpty else { return }
        for (index, verdict) in verdicts where pairs.indices.contains(index) { pairs[index].verdict = verdict }
        recompute()
    }

    private mutating func recompute() {
        states = pairs.map(\.ownState)
        unverified = pairs.map { pair in
            pair.verdict == .undecided && pair.left != nil && pair.right != nil && !pair.isContainer && !pair.isKindMismatch
                && pair.left?.size == pair.right?.size
        }
        // Children come after their parent, so one pass from the end carries the states up.
        for index in pairs.indices.reversed() {
            guard let parent = pairs[index].parent else { continue }
            if unverified[index] { unverified[parent] = true }
            if states[index] != .same, states[parent] == .same { states[parent] = .different }
        }
    }

    /// The indices of the direct children of a pair (`nil` = the top level).
    public func children(of index: Int?) -> [Int] {
        var result: [Int] = []
        var next = index.map { $0 + 1 } ?? 0
        let end = index.map { pairs[$0].subtreeEnd } ?? pairs.count
        while next < end {
            result.append(next)
            next = max(pairs[next].subtreeEnd, next + 1)
        }
        return result
    }

    /// The files and links per state; folders count only when they exist on one side.
    public var counts: [ComparisonState: Int] {
        var result: [ComparisonState: Int] = [:]
        for (index, pair) in pairs.enumerated() where Self.counts(pair) { result[states[index], default: 0] += 1 }
        return result
    }

    /// Whether a pair is counted: everything except readable folders that exist on both sides.
    static func counts(_ pair: ComparisonPair) -> Bool {
        !pair.isContainer || pair.left == nil || pair.right == nil || pair.verdict == .unreadable
    }

    /// The number of counted pairs that differ.
    public var differenceCount: Int { counts.reduce(0) { $0 + ($1.key.isDifference ? $1.value : 0) } }

    /// The pairs that stay visible when only `filter` is shown: matching pairs and their parents.
    public func matches(_ filter: Set<ComparisonState>) -> [Bool] {
        var result = [Bool](repeating: false, count: pairs.count)
        for index in pairs.indices.reversed() {
            if !result[index], Self.counts(pairs[index]) { result[index] = filter.contains(states[index]) }
            // An empty folder on both sides is shown with the same items.
            if !result[index], !Self.counts(pairs[index]), pairs[index].subtreeEnd <= index + 1 { result[index] = filter.contains(states[index]) }
            if result[index], let parent = pairs[index].parent { result[parent] = true }
        }
        return result
    }

    /// The visible rows: the pairs of `filter` whose parents are all in `expanded`.
    public func visibleRows(filter: Set<ComparisonState>, expanded: Set<String>) -> [Int] {
        let shown = filter.count == ComparisonState.allCases.count ? [Bool](repeating: true, count: pairs.count) : matches(filter)
        var rows: [Int] = []
        var index = 0
        while index < pairs.count {
            let pair = pairs[index]
            if !shown[index] {
                index = max(pair.subtreeEnd, index + 1)
                continue
            }
            rows.append(index)
            index = pair.isContainer && !expanded.contains(pair.relativePath) ? max(pair.subtreeEnd, index + 1) : index + 1
        }
        return rows
    }

    /// The folders on both sides that contain differences: the comparison opens them.
    public var foldersWithDifferences: Set<String> {
        var result: Set<String> = []
        for (index, pair) in pairs.enumerated() where pair.isContainer && pair.left != nil && pair.right != nil && states[index] != .same {
            result.insert(pair.relativePath)
        }
        return result
    }

    /// The index of the pair with a relative path.
    public func index(of relativePath: String) -> Int? { pairs.firstIndex { $0.relativePath == relativePath } }

    /// The next or previous counted difference after `index` in tree order, without wrapping.
    public func difference(after index: Int?, forward: Bool, filter: Set<ComparisonState>) -> Int? {
        let isTarget: (Int) -> Bool = { Self.counts(self.pairs[$0]) && self.states[$0].isDifference && filter.contains(self.states[$0]) }
        if forward { return ((index ?? -1) + 1 ..< max(pairs.count, (index ?? -1) + 1)).first(where: isTarget) }
        return (0 ..< min(index ?? pairs.count, pairs.count)).last(where: isTarget)
    }

    // MARK: Alignment

    /// Pairs the items of two folders by name: first the exact name (in any Unicode form), then
    /// names that differ only in case. Folders come first, then natural name order.
    public static func align(left: [ComparisonEntry], right: [ComparisonEntry]) -> [(left: ComparisonEntry?, right: ComparisonEntry?)] {
        var rightByName: [String: Int] = [:]
        for (index, entry) in right.enumerated() { rightByName[entry.name.precomposedStringWithCanonicalMapping] = index }
        var used = Set<Int>()
        var partners = [Int?](repeating: nil, count: left.count)
        for (index, entry) in left.enumerated() {
            guard let partner = rightByName[entry.name.precomposedStringWithCanonicalMapping] else { continue }
            partners[index] = partner
            used.insert(partner)
        }
        var folded: [String: [Int]] = [:]
        for index in right.indices where !used.contains(index) { folded[fold(right[index].name), default: []].append(index) }
        for index in left.indices where partners[index] == nil {
            // Two candidates that differ only in case stay unpaired: either choice would be a guess.
            guard let candidates = folded[fold(left[index].name)], candidates.count == 1, let partner = candidates.first, !used.contains(partner) else { continue }
            partners[index] = partner
            used.insert(partner)
        }
        var result: [(left: ComparisonEntry?, right: ComparisonEntry?)] = left.indices.map { index in (left[index], partners[index].map { right[$0] }) }
        for index in right.indices where !used.contains(index) { result.append((nil, right[index])) }
        let keys = result.map { pair -> (Bool, String) in
            let entry = pair.left ?? pair.right
            return (entry?.kind.isContainer ?? false, entry?.name ?? "")
        }
        return result.indices.sorted { a, b in
            if keys[a].0 != keys[b].0 { return keys[a].0 }
            let order = keys[a].1.localizedStandardCompare(keys[b].1)
            return order == .orderedSame ? a < b : order == .orderedAscending
        }.map { result[$0] }
    }

    private static func fold(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }
}
