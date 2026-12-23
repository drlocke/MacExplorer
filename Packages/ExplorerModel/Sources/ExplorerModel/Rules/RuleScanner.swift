import ExplorerCore
import ExplorerSearch
import ExplorerSystem
import Foundation

/// Reads a watched folder and finds the items a rule matches (RULE-004). Both the live preview
/// and the runs use it, so the preview never shows something else than what a run does.
nonisolated struct RuleScanner: Sendable {
    /// What a folder holds.
    struct Listing: Sendable {
        /// Every item that is not hidden.
        var all: [FileItem] = []
        /// The items that may be handled: complete, no temporary names.
        var finished: [FileItem] = []
        /// More than ``RuleScanner/itemLimit`` items; the rest was not read.
        var isTruncated = false
    }

    /// The most items a rule looks at.
    static let itemLimit = 100_000

    let rule: FileRule
    let planner: RulePlanner
    let matcher: SearchMatcher
    let fileSystem: any FileSystemAccess
    let metadata: any MetadataLoading

    /// Reads the watched folder.
    @concurrent func list() async throws -> Listing {
        var listing = Listing()
        let options = DirectoryEnumerationOptions(isRecursive: rule.includesSubfolders, includesTags: matcher.readsTags || planner.readsTags)
        let folder = URL(filePath: rule.folderPath, directoryHint: .isDirectory)
        for try await batch in fileSystem.enumerate(folder, options: options) {
            try Task.checkCancellation()
            listing.all += batch.filter { !$0.isHidden }
            if listing.all.count >= Self.itemLimit {
                listing.isTruncated = true
                break
            }
        }
        let folders = Dictionary(grouping: listing.all) { $0.url.deletingLastPathComponent().modelPath }
        listing.finished = folders.keys.sorted().flatMap { RuleReadiness.finishedItems(in: folders[$0] ?? []) }
        return listing
    }

    /// The item with everything the conditions and actions read, or `nil` when it does not match.
    @concurrent func match(_ item: FileItem) async -> FileItem? {
        var item = RuleQueryCompiler.prepared(item)
        var keys = matcher.metadataKeys
        if planner.readsSource { keys.insert(.whereFrom) }
        if !keys.isEmpty {
            item.extra.merge(await metadata.values(for: item, keys: keys, allowsSpotlight: true)) { _, new in new }
        }
        if rule.conditions.readsScreenCaptureMarker,
           (try? await fileSystem.extendedAttribute("com.apple.metadata:" + RuleItemKind.screenCaptureAttribute, of: item.url)) != nil {
            item.extra[PropertyKey(RuleItemKind.screenCaptureAttribute)] = .bool(true)
        }
        if item.isCloudOnly {
            // RULE-014: reading the contents would download the file, so nothing is known about them.
            return cloudOnlyMatcher.hit(for: item, source: .crawler) == nil ? nil : item
        }
        guard matcher.query.restrictsContents else { return matcher.hit(for: item, source: .crawler) == nil ? nil : item }
        // Reading contents blocks, which the cooperative pool must not do.
        return await withCheckedContinuation { continuation in
            Self.contentQueue.async { [item, matcher] in
                continuation.resume(returning: matcher.hit(for: item, source: .crawler) == nil ? nil : item)
            }
        }
    }

    private var cloudOnlyMatcher: SearchMatcher {
        SearchMatcher(query: matcher.query.withoutContents(termsMatchContents: matcher.matchesContentsForTerms), settings: matcher.settings,
                      implicitFilter: matcher.implicitFilter)
    }

    private static let contentQueue = DispatchQueue(label: "de.macexplorer.model.rules.contents", qos: .utility)

    /// A signature of everything inside a folder; 0 for files. It changes while the folder is
    /// still being filled.
    @concurrent func contentSignature(of item: FileItem) async -> Int {
        guard item.isFolderLike else { return 0 }
        var hasher = Hasher()
        var count = 0
        let options = DirectoryEnumerationOptions(includesHiddenItems: true, isRecursive: true, descendsIntoPackages: true)
        do {
            for try await batch in fileSystem.enumerate(item.url, options: options) {
                for child in batch {
                    count += 1
                    hasher.combine(child.name)
                    hasher.combine(child.size)
                    hasher.combine(child.dateModified)
                }
                if count > 20_000 { break }
            }
        } catch {
            hasher.combine("unreadable")
        }
        hasher.combine(count)
        return hasher.finalize() | 1
    }
}

/// What a rule would do right now (RULE-007). Making it changes nothing.
public nonisolated struct RulePreview: Hashable, Sendable {
    /// One matching item.
    public struct Item: Hashable, Sendable, Identifiable {
        /// The item with its steps.
        public var plan: RulePlan
        /// What the conflict policy changes about the plan.
        public var conflict: Conflict?
        /// Why the rule leaves the item alone for now: it is only in the cloud, or its space
        /// cannot be freed yet (RULE-013, RULE-014).
        public var obstacle: String?

        public var id: String { plan.item.url.modelPath }
    }

    /// What happens because the name is taken in the target folder.
    public enum Conflict: Hashable, Sendable {
        /// Both stay; the item gets this name.
        case renamed(String)
        /// The item stays where it is.
        case skipped
        /// The item with the name goes to the Trash.
        case replaces
    }

    /// The matching items, at most ``RulesCenter/previewLimit``.
    public var items: [Item] = []
    /// How many items match.
    public var matchCount = 0
    /// How many items were looked at.
    public var itemCount = 0
    /// Why nothing can be shown.
    public var problem: RuleStatus?

    /// An empty preview.
    public init() {}

    /// Whether more items match than ``items`` holds.
    public var isTruncated: Bool { matchCount > items.count }
}

/// How a rule is doing (the line below its name, RULE-001, RULE-010).
public nonisolated enum RuleStatus: Hashable, Sendable {
    /// Turned off.
    case off
    /// Something is missing.
    case incomplete(RuleIssue)
    /// On and waiting.
    case active
    /// Working right now.
    case running
    /// Paused itself.
    case paused(RulePause)
    /// The folder is gone; the rule goes on when it is back.
    case folderMissing(String)
    /// The drive with the folder is not connected; the rule goes on when it is.
    case driveMissing(String)
    /// macOS does not let MacExplorer read the folder.
    case noPermission(String)
    /// The folder has more items than a rule looks at.
    case tooManyItems
    /// The last item could not be handled.
    case failed(String)
    /// The cloud does not free space (RULE-013).
    case cloudRefuses(String)

    /// The hint; `nil` when everything is fine.
    public var message: String? {
        switch self {
        case .off, .active: nil
        case .incomplete(let issue): issue.message
        case .running: loc("rules.status.running")
        case .paused(let pause): pause.message
        case .folderMissing(let name): loc("rules.status.folderMissing \(name)")
        case .driveMissing(let name): loc("rules.status.driveMissing \(name)")
        case .noPermission(let name): loc("rules.status.noPermission \(name)")
        case .tooManyItems: loc("rules.status.tooManyItems \(RuleScanner.itemLimit)")
        case .failed(let name): loc("rules.status.failed \(name)")
        case .cloudRefuses(let name): loc("rules.status.cloudRefuses \(name)")
        }
    }

    /// Whether the user should look at the rule.
    public var needsAttention: Bool {
        switch self {
        case .off, .active, .running, .driveMissing: false
        case .incomplete, .paused, .folderMissing, .noPermission, .tooManyItems, .failed, .cloudRefuses: true
        }
    }
}
