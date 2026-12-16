import Darwin
import ExplorerCore
import Foundation

/// A change of the Windows-style attributes (DEV-163, DEV-164, PANE-136, VIEW-086): `nil`
/// leaves an attribute as it is.
public struct AttributeChange: Hashable, Sendable {
    /// Hidden (`UF_HIDDEN`).
    public var isHidden: Bool?
    /// Read-only (Locked, `uchg`).
    public var isLocked: Bool?
    /// Hide extension.
    public var hidesExtension: Bool?
    /// Excluded from Time Machine backups.
    public var isExcludedFromBackup: Bool?

    public init(isHidden: Bool? = nil, isLocked: Bool? = nil, hidesExtension: Bool? = nil, isExcludedFromBackup: Bool? = nil) {
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.hidesExtension = hidesExtension
        self.isExcludedFromBackup = isExcludedFromBackup
    }

    /// The keys of the undo record's metadata values.
    public enum Key {
        public static let isHidden = "attribute.isHidden"
        public static let isLocked = "attribute.isLocked"
        public static let hidesExtension = "attribute.hidesExtension"
        public static let isExcludedFromBackup = "attribute.isExcludedFromBackup"
        /// The tag names of ``SetTagsJob`` (distinct from the `PropertyWriter`'s "tags" key, whose
        /// values carry colors).
        public static let tags = "tagNames"

        /// Every key that ``SetAttributesJob`` and ``SetTagsJob`` record and undo restores itself.
        public static let all: Set<String> = [isHidden, isLocked, hidesExtension, isExcludedFromBackup, tags]
    }

    /// The localized list of changes for the confirmation ("Hidden, Read-only").
    public var summary: String {
        var parts: [String] = []
        if let isHidden { parts.append(isHidden ? loc("ops.attributes.setHidden") : loc("ops.attributes.clearHidden")) }
        if let isLocked { parts.append(isLocked ? loc("ops.attributes.setReadOnly") : loc("ops.attributes.clearReadOnly")) }
        if let hidesExtension { parts.append(hidesExtension ? loc("ops.attributes.setHideExtension") : loc("ops.attributes.clearHideExtension")) }
        if let isExcludedFromBackup { parts.append(isExcludedFromBackup ? loc("ops.attributes.setExcludeFromBackup") : loc("ops.attributes.clearExcludeFromBackup")) }
        return parts.joined(separator: ", ")
    }
}

/// The "Confirm Attribute Changes" question for folders (PANE-136).
public struct AttributeChangeConfirmation: Hashable, Sendable {
    public var change: AttributeChange

    public init(change: AttributeChange) {
        self.change = change
    }

    public static var title: String { loc("ops.attributes.confirm.title") }
    public var message: String { loc("ops.attributes.confirm.message \(change.summary)") }
    public static var thisFolderOnly: String { loc("ops.attributes.confirm.folderOnly") }
    public static var folderAndContents: String { loc("ops.attributes.confirm.recursive") }
    /// "Applying attributes…"
    public static var progressText: String { loc("ops.attributes.progress") }
    /// "An error occurred applying attributes to the file: %@"
    public static func errorMessage(name: String) -> String { loc("ops.attributes.error \(name)") }
    /// Whether a change needs the question: it applies to folders.
    public static func isNeeded(for items: [URL]) -> Bool {
        items.contains { (try? $0.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])).map { $0.isDirectory == true && $0.isPackage != true } ?? false }
    }
}

/// Applies attribute changes (DEV-163, DEV-164, PANE-136): to the items only, or recursively to
/// their contents ("Apply changes to this folder, subfolders and files") with progress.
/// Unlocking processes parents before children, locking children before parents. Undo restores
/// every item's previous values as one step.
public struct SetAttributesJob: OperationJob {
    public var items: [URL]
    public var change: AttributeChange
    public var appliesToContents: Bool
    public let services: OperationServices
    private let id = UUID()

    public init(items: [URL], change: AttributeChange, appliesToContents: Bool = false, services: OperationServices) {
        self.items = items
        self.change = change
        self.appliesToContents = appliesToContents
        self.services = services
    }

    public var kind: FileOperationKind { .setAttributes }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: appliesToContents ? .discovering : .running, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { items.map { $0.deletingLastPathComponent() } }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("attributes", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .setAttributes, initial: job.initialProgress)
            return try AttributeWriter(runtime: runtime).apply(job.change, to: job.items, recursive: job.appliesToContents)
        }
    }
}

/// Sets, adds or removes Finder tags (D-24: the Windows Tags property). Undo restores the
/// previous tags.
public struct SetTagsJob: OperationJob {
    public enum Operation: Hashable, Sendable {
        case set([String])
        case add([String])
        case remove([String])
    }

    public var items: [URL]
    public var operation: Operation
    public let services: OperationServices
    private let id = UUID()

    public init(items: [URL], operation: Operation, services: OperationServices) {
        self.items = items
        self.operation = operation
        self.services = services
    }

    public var kind: FileOperationKind { .setTags }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, totalItems: items.count, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { items.map { $0.deletingLastPathComponent() } }

    /// The tags after applying `operation` to `current` (order kept, duplicates by case-folded
    /// name dropped).
    public static func tags(_ current: [String], applying operation: Operation) -> [String] {
        func folded(_ tag: String) -> String { tag.precomposedStringWithCanonicalMapping.lowercased() }
        switch operation {
        case .set(let tags):
            var seen = Set<String>()
            return tags.filter { seen.insert(folded($0)).inserted }
        case .add(let tags):
            var result = current
            var seen = Set(current.map(folded))
            for tag in tags where seen.insert(folded(tag)).inserted { result.append(tag) }
            return result
        case .remove(let tags):
            let removed = Set(tags.map(folded))
            return current.filter { !removed.contains(folded($0)) }
        }
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("tags", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .setTags, initial: job.initialProgress)
            var undoItems: [UndoRecord.Item] = []
            var affected: [URL] = []
            var skipped: [URL] = []
            var failures: [OperationFailure] = []
            var cancelled = false
            var edit = TagEdit()
            do {
                for url in job.items {
                    try runtime.checkpoint()
                    let currentTags = AttributeWriter.finderTags(of: url)
                    let current = currentTags.map(\.name)
                    let new = Self.tags(current, applying: job.operation)
                    guard new != current else { continue }
                    let newTags = AttributeWriter.finderTags(named: new, keepingColorsOf: currentTags)
                    let result = try runtime.attempt(AttemptSubject(source: url)) { _ in try AttributeWriter.setTags(newTags, on: url) }
                    switch result {
                    case .done, .elevated:
                        edit.record(from: current, to: new)
                        let state = ItemStates.capture(url, services: job.services)
                        // The values carry the colours ("Name\n6"), so undo restores them too.
                        undoItems.append(UndoRecord.Item(
                            before: .path(state), after: .path(state),
                            metadataBefore: [AttributeChange.Key.tags: .array(currentTags.map { .string($0.userTagsEntry) })],
                            metadataAfter: [AttributeChange.Key.tags: .array(newTags.map { .string($0.userTagsEntry) })]
                        ))
                        affected.append(url)
                        runtime.advance(items: 1, current: url.lastPathComponent)
                    case .skipped(let failure):
                        skipped.append(url)
                        failures.append(failure)
                    }
                }
            } catch is CancellationError {
                cancelled = true
            }
            var outcome = OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
            if !undoItems.isEmpty {
                // "Remove Tag “Red”" / "Add Tag “Red”" for a single tag, otherwise "Change Tags"
                // (SRCH-110, SEARCH-G009).
                outcome.undo = UndoRecord(action: .tagEdit(adding: edit.added, removing: edit.removed), kind: .setTags, items: undoItems,
                                          date: job.services.now())
            }
            return outcome
        }
    }

    /// The tags the job added and removed, over all changed items: a tag is added when an item's
    /// new list has it and its old list does not, removed in the reverse case. Names compare
    /// like Finder (case- and normalization-insensitive); the first spelling is kept.
    struct TagEdit {
        private(set) var added: [String] = []
        private(set) var removed: [String] = []
        private var addedKeys = Set<String>()
        private var removedKeys = Set<String>()

        static func key(_ tag: String) -> String {
            tag.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: nil)
        }

        mutating func record(from old: [String], to new: [String]) {
            let oldKeys = Set(old.map(Self.key))
            let newKeys = Set(new.map(Self.key))
            for tag in new where !oldKeys.contains(Self.key(tag)) && addedKeys.insert(Self.key(tag)).inserted { added.append(tag) }
            for tag in old where !newKeys.contains(Self.key(tag)) && removedKeys.insert(Self.key(tag)).inserted { removed.append(tag) }
        }
    }
}

/// Reads and writes attributes and tags; also restores them for undo.
struct AttributeWriter {
    let runtime: JobRuntime

    func apply(_ change: AttributeChange, to items: [URL], recursive: Bool) throws -> OperationOutcome {
        let services = runtime.services
        var targets: [URL] = []
        for item in items {
            if recursive {
                targets.append(contentsOf: Self.orderedTree(item, parentsFirst: change.isLocked != true))
            } else {
                targets.append(item)
            }
        }
        runtime.context.setStatusDetail(nil)
        runtime.setTotals(items: targets.count, bytes: 0)
        var undoItems: [UndoRecord.Item] = []
        var affected: [URL] = []
        var skipped: [URL] = []
        var failures: [OperationFailure] = []
        var cancelled = false
        do {
            for url in targets {
                try runtime.checkpoint()
                let before = Self.values(of: url)
                let result = try runtime.attempt(AttemptSubject(source: url)) { _ in try Self.write(change, to: url) }
                switch result {
                case .done, .elevated:
                    let after = Self.values(of: url)
                    let state = ItemStates.capture(url, services: services)
                    undoItems.append(UndoRecord.Item(before: .path(state), after: .path(state),
                                                     metadataBefore: Self.metadata(before, for: change), metadataAfter: Self.metadata(after, for: change)))
                    affected.append(url)
                    runtime.advance(items: 1, current: url.lastPathComponent)
                case .skipped(let failure):
                    skipped.append(url)
                    failures.append(failure)
                }
            }
        } catch is CancellationError {
            cancelled = true
        }
        var outcome = OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
        if !undoItems.isEmpty { outcome.undo = UndoRecord(kind: .setAttributes, items: undoItems, date: services.now()) }
        return outcome
    }

    /// An item and everything below it: parents before children (unlocking, hiding) or children
    /// before parents (locking, PANE-136). Links are not followed.
    static func orderedTree(_ root: URL, parentsFirst: Bool) -> [URL] {
        var result: [URL] = [root]
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [], errorHandler: { _, _ in true }) {
            for case let url as URL in enumerator { result.append(url) }
        }
        return parentsFirst ? result : result.reversed()
    }

    struct Values {
        var isHidden: Bool
        var isLocked: Bool
        var hidesExtension: Bool
        var isExcludedFromBackup: Bool
    }

    static func values(of url: URL) -> Values {
        let keys: Set<URLResourceKey> = [.isHiddenKey, .isUserImmutableKey, .hasHiddenExtensionKey, .isExcludedFromBackupKey]
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let values = try? fresh.resourceValues(forKeys: keys)
        var info = stat()
        let flags = lstat(url.path, &info) == 0 ? info.st_flags : 0
        return Values(
            isHidden: flags & UInt32(UF_HIDDEN) != 0,
            isLocked: values?.isUserImmutable ?? (flags & UInt32(UF_IMMUTABLE) != 0),
            hidesExtension: values?.hasHiddenExtension ?? false,
            isExcludedFromBackup: values?.isExcludedFromBackup ?? false
        )
    }

    static func metadata(_ values: Values, for change: AttributeChange) -> [String: SettingValue] {
        var result: [String: SettingValue] = [:]
        if change.isHidden != nil { result[AttributeChange.Key.isHidden] = .bool(values.isHidden) }
        if change.isLocked != nil { result[AttributeChange.Key.isLocked] = .bool(values.isLocked) }
        if change.hidesExtension != nil { result[AttributeChange.Key.hidesExtension] = .bool(values.hidesExtension) }
        if change.isExcludedFromBackup != nil { result[AttributeChange.Key.isExcludedFromBackup] = .bool(values.isExcludedFromBackup) }
        return result
    }

    /// Writes an attribute change (the locked flag last so the other changes still apply).
    static func write(_ change: AttributeChange, to url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        var flags = info.st_flags
        let wasLocked = flags & UInt32(UF_IMMUTABLE) != 0
        if wasLocked, change.isHidden != nil || change.hidesExtension != nil || change.isExcludedFromBackup != nil {
            guard lchflags(url.path, flags & ~UInt32(UF_IMMUTABLE)) == 0 else { throw ExplorerError.posix(errno, url: url) }
            flags &= ~UInt32(UF_IMMUTABLE)
        }
        if let hidden = change.isHidden {
            flags = hidden ? flags | UInt32(UF_HIDDEN) : flags & ~UInt32(UF_HIDDEN)
            guard lchflags(url.path, flags) == 0 else { throw ExplorerError.posix(errno, url: url) }
        }
        var values = URLResourceValues()
        var hasValues = false
        if let hides = change.hidesExtension {
            values.hasHiddenExtension = hides
            hasValues = true
        }
        if let excluded = change.isExcludedFromBackup {
            values.isExcludedFromBackup = excluded
            hasValues = true
        }
        if hasValues {
            var mutable = url
            do {
                try mutable.setResourceValues(values)
            } catch {
                throw ExplorerError(error, url: url)
            }
        }
        let locked = change.isLocked ?? wasLocked
        let final = locked ? flags | UInt32(UF_IMMUTABLE) : flags & ~UInt32(UF_IMMUTABLE)
        if final != flags || locked != wasLocked {
            guard lchflags(url.path, final) == 0 else { throw ExplorerError.posix(errno, url: url) }
        }
    }

    /// Restores the attribute and tag values of an undo record (``AttributeChange/Key/all``);
    /// other keys are ignored here (``UndoJob`` hands them to the injected restorer).
    static func restore(_ values: [String: SettingValue], on url: URL) throws {
        var change = AttributeChange()
        change.isHidden = values[AttributeChange.Key.isHidden]?.boolValue
        change.isLocked = values[AttributeChange.Key.isLocked]?.boolValue
        change.hidesExtension = values[AttributeChange.Key.hidesExtension]?.boolValue
        change.isExcludedFromBackup = values[AttributeChange.Key.isExcludedFromBackup]?.boolValue
        if let entries = values[AttributeChange.Key.tags]?.arrayValue?.compactMap(\.stringValue) {
            // Tags first: a lock restored below would refuse them. Entries are "Name\n<colour>"
            // (bare names in records of earlier versions keep the colours the item has now).
            let current = finderTags(of: url)
            let tags = entries.map { entry in
                let tag = FinderTag(userTagsEntry: entry)
                return entry.contains("\n") ? tag : finderTags(named: [tag.name], keepingColorsOf: current)[0]
            }
            try unlocked(url) { try setTags(tags, on: url) }
        }
        if change != AttributeChange() { try write(change, to: url) }
    }

    /// Runs `body` with the item's lock lifted when it is locked (a locked item refuses tag
    /// writes); the lock is set again afterwards, also when `body` fails.
    private static func unlocked(_ url: URL, _ body: () throws -> Void) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_flags & UInt32(UF_IMMUTABLE) != 0 else { return try body() }
        guard lchflags(url.path, info.st_flags & ~UInt32(UF_IMMUTABLE)) == 0 else { throw ExplorerError.posix(errno, url: url) }
        defer { _ = lchflags(url.path, info.st_flags) }
        try body()
    }

    /// The tag names of an item.
    static func tags(of url: URL) -> [String] {
        finderTags(of: url).map(\.name)
    }

    /// The tags of an item with their colours from `_kMDItemUserTags`. A label-only file (a
    /// Finder label, no tag attribute) has the tag Finder shows for the label: the label's name
    /// with its colour.
    static func finderTags(of url: URL) -> [FinderTag] {
        if (try? WriterXattr.get(FinderTag.userTagsAttributeName, of: url, followLinks: false)) != nil {
            return (try? FinderMetadataWriter.tags(of: url)) ?? []
        }
        let label = FinderMetadataWriter.label(of: url)
        guard label != .none else { return [] }
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let names = (try? fresh.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
        return names.map { FinderTag(name: $0, color: names.count == 1 ? label : .none) }
    }

    /// Tags named `names`, each with the colour of the tag of the same name in `existing`
    /// (compared like tag names); new names have no colour.
    static func finderTags(named names: [String], keepingColorsOf existing: [FinderTag]) -> [FinderTag] {
        names.map { name in FinderTag(name: name, color: existing.first { TagMatcher.namesMatch($0.name, name) }?.color ?? .none) }
    }

    /// Writes tag names; the names keep the colours they have on the item.
    static func setTags(_ names: [String], on url: URL) throws {
        try setTags(finderTags(named: names, keepingColorsOf: finderTags(of: url)), on: url)
    }

    /// Writes the tags with their colours as `_kMDItemUserTags` and the legacy label
    /// (``FinderMetadataWriter/setTags(_:on:)``). The `tagNamesKey` setter is never used: it
    /// writes every tag without its colour (MAC-G021, MAC-G023).
    static func setTags(_ tags: [FinderTag], on url: URL) throws {
        try FinderMetadataWriter.setTags(FinderMetadataWriter.deduplicated(tags), on: url)
    }
}
