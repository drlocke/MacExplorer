import ExplorerCore
import Foundation

/// One tag of the registry (MAC-G022).
public struct TagRegistryEntry: Hashable, Codable, Sendable, Identifiable {
    /// The tag name as the registry spells it (titles, chips and history use this spelling).
    public var name: String
    /// The colour (0 none, 1 gray, 2 green, 3 purple, 4 blue, 5 yellow, 6 red, 7 orange).
    public var color: TagColor
    /// "Show in navigation pane" (Settings ▸ Navigation ▸ Tags).
    public var showInSidebar: Bool
    /// The position in the Favorite Tags strip (1…7), `nil` when not a favourite.
    public var favoriteSlot: Int?
    /// The last time the tag was applied from MacExplorer.
    public var lastUsed: Date?

    public init(name: String, color: TagColor = .none, showInSidebar: Bool = true, favoriteSlot: Int? = nil, lastUsed: Date? = nil) {
        self.name = name
        self.color = color
        self.showInSidebar = showInSidebar
        self.favoriteSlot = favoriteSlot
        self.lastUsed = lastUsed
    }

    /// The identity: the case- and normalization-folded name (like Finder).
    public var id: String { TagRef(name: name).normalizedName }

    /// The tag reference of the entry.
    public var tagRef: TagRef { TagRef(name: name, color: color) }

    private enum CodingKeys: String, CodingKey { case name, colorIndex, showInSidebar, favoriteSlot, lastUsed }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        color = (try? c.decodeIfPresent(Int.self, forKey: .colorIndex)).flatMap { $0.flatMap(TagColor.init(rawValue:)) } ?? .none
        showInSidebar = (try? c.decodeIfPresent(Bool.self, forKey: .showInSidebar)) ?? true
        let slot = try? c.decodeIfPresent(Int.self, forKey: .favoriteSlot)
        favoriteSlot = slot.flatMap { TagRegistryStore.favoriteSlots.contains($0) ? $0 : nil }
        lastUsed = try? c.decodeIfPresent(Date.self, forKey: .lastUsed)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(color.rawValue, forKey: .colorIndex)
        try c.encode(showInSidebar, forKey: .showInSidebar)
        try c.encodeIfPresent(favoriteSlot, forKey: .favoriteSlot)
        try c.encodeIfPresent(lastUsed, forKey: .lastUsed)
    }
}

/// The tag registry (MAC-G022, MAC-G023, SEARCH-G013 rule 2; `tags.json`, D-30).
///
/// Seeded at first launch and merged additively at every launch (``merge(_:)``): Finder's
/// favourite tags in order (its empty first placeholder is skipped), every tag in use (from the
/// Spotlight value list the caller supplies) and each tag's colour (from the xattr of one sample
/// item, or resolved by the system for tags without items). Entries the user made are never
/// removed by a merge, and changes made in MacExplorer are never written to Finder's tag
/// database.
public final class TagRegistryStore: PersistentStore {
    /// The Favorite Tags strip slots.
    public static let favoriteSlots = 1...7

    /// A tag in use, as reported by the Spotlight value list (`kMDItemUserTags`).
    public struct TagUsage: Hashable, Sendable {
        /// The name as stored on the items.
        public var name: String
        /// The number of items carrying it (shown in the All Tags view).
        public var itemCount: Int
        /// One item carrying the tag (its xattr gives the colour).
        public var sampleItem: URL?

        public init(name: String, itemCount: Int = 0, sampleItem: URL? = nil) {
            self.name = name
            self.itemCount = itemCount
            self.sampleItem = sampleItem
        }
    }

    /// The inputs of a merge.
    public struct Seed: Sendable {
        /// Finder's `FavoriteTagNames` (``FinderPreferencesReader/favoriteTagNames``).
        public var favoriteNames: [String]
        /// The tags in use.
        public var tagsInUse: [TagUsage]

        public init(favoriteNames: [String] = [], tagsInUse: [TagUsage] = []) {
            self.favoriteNames = favoriteNames
            self.tagsInUse = tagsInUse
        }
    }

    /// A removed entry with its position (undo).
    public struct RemovedTag: Hashable, Sendable {
        public var entry: TagRegistryEntry
        public var index: Int
    }

    struct Document: StoreDocument {
        static let currentVersion = 1
        static let knownKeys: Set<String> = ["tags", "seeded"]
        var tags: [TagRegistryEntry] = []
        var seeded = false

        init() {}
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            var seen = Set<String>()
            tags = c.decodeLossyArray(TagRegistryEntry.self, forKey: .tags).filter { seen.insert($0.id).inserted }
            seeded = (try? c.decodeIfPresent(Bool.self, forKey: .seeded)) ?? false
        }
    }

    private let store: DocumentStore<Document>
    private let environment: StoreEnvironment
    private let colorResolver: any TagColorResolving
    private let broadcaster = ChangeBroadcaster<[TagRegistryEntry]>()

    private init(store: DocumentStore<Document>, environment: StoreEnvironment, colorResolver: any TagColorResolving) {
        self.store = store
        self.environment = environment
        self.colorResolver = colorResolver
    }

    /// Opens the store, reading its file off the caller's thread.
    public static func open(_ environment: StoreEnvironment, colorResolver: any TagColorResolving = SystemTagColorProbe.standard) async -> TagRegistryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.tags)
        return TagRegistryStore(store: await DocumentStore.open(configuration) { Document() }, environment: environment, colorResolver: colorResolver)
    }

    /// Opens the store, blocking the caller while the file is read.
    public static func openSynchronously(_ environment: StoreEnvironment, colorResolver: any TagColorResolving = SystemTagColorProbe.standard) -> TagRegistryStore {
        let configuration = environment.fileConfiguration(for: Document.self, fileName: StoreFileName.tags)
        return TagRegistryStore(store: DocumentStore.openSynchronously(configuration) { Document() }, environment: environment, colorResolver: colorResolver)
    }

    public var loadStatus: StoreLoadStatus { store.status }

    /// Every tag in registry order.
    public var entries: [TagRegistryEntry] { store.read(\.tags) }

    /// Whether the first-launch seeding happened.
    public var isSeeded: Bool { store.read(\.seeded) }

    /// The Favorite Tags strip in slot order (the context-menu tag row, MAC-G023).
    public var favorites: [TagRegistryEntry] {
        entries.filter { $0.favoriteSlot != nil }.sorted { ($0.favoriteSlot ?? 0) < ($1.favoriteSlot ?? 0) }
    }

    /// The tags of the navigation pane's Tags section.
    public var sidebarTags: [TagRegistryEntry] { entries.filter(\.showInSidebar) }

    /// The registry as tag references (for `TagMatcher.canonicalTag(for:registry:)`).
    public var tagRefs: [TagRef] { entries.map(\.tagRef) }

    /// The entry of a name (case- and normalization-insensitive).
    public func entry(named name: String) -> TagRegistryEntry? {
        let id = TagRef(name: name).normalizedName
        return entries.first { $0.id == id }
    }

    /// The canonical spelling and colour of a tag name (SEARCH-G013 rule 2).
    public func canonicalTag(for name: String, occurrences: [String] = []) -> TagRef {
        TagMatcher.canonicalTag(for: name, color: entry(named: name)?.color ?? .none, registry: tagRefs, occurrences: occurrences)
    }

    /// Changes (the current entries first).
    public func changes() -> AsyncStream<[TagRegistryEntry]> { broadcaster.stream(initial: entries) }

    @discardableResult
    private func mutate<T>(_ body: (inout Document) -> T) -> T {
        let outcome = store.mutateReturningDocument(body)
        if outcome.changed { broadcaster.yield(outcome.document.tags) }
        return outcome.result
    }

    private static func cleanName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return nil }
        return trimmed
    }

    // MARK: Seeding (MAC-G022)

    /// The first-launch seeding and the additive merge of every launch. Colours are resolved off
    /// the caller's thread. Returns the names that were added.
    @discardableResult
    public func merge(_ seed: Seed) async -> [String] {
        let firstSeeding = !isSeeded
        let favorites = seed.favoriteNames.compactMap(Self.cleanName)
        var candidates: [(name: String, sample: URL?)] = favorites.map { ($0, nil) }
        for usage in seed.tagsInUse {
            guard let name = Self.cleanName(usage.name) else { continue }
            if let index = candidates.firstIndex(where: { TagMatcher.namesMatch($0.name, name) }) {
                if candidates[index].sample == nil { candidates[index].sample = usage.sampleItem }
            } else {
                candidates.append((name, usage.sampleItem))
            }
        }
        let known = Set(entries.map(\.id))
        let newCandidates = candidates.filter { !known.contains(TagRef(name: $0.name).normalizedName) }
        let resolver = colorResolver
        let colors = await store.file.worker.run {
            newCandidates.map { resolver.color(ofTag: $0.name, sampleItem: $0.sample) ?? .none }
        }
        return mutate { document -> [String] in
            var added: [String] = []
            let favoriteIDs = favorites.map { TagRef(name: $0).normalizedName }
            for (candidate, color) in zip(newCandidates, colors) {
                let id = TagRef(name: candidate.name).normalizedName
                guard !document.tags.contains(where: { $0.id == id }) else { continue }
                let isFavorite = favoriteIDs.contains(id)
                document.tags.append(TagRegistryEntry(name: candidate.name, color: color, showInSidebar: isFavorite))
                added.append(candidate.name)
            }
            // Favourite slots follow Finder's order at the first seeding; later merges only give
            // new favourites a free slot.
            for (offset, id) in favoriteIDs.enumerated() {
                guard let index = document.tags.firstIndex(where: { $0.id == id }), document.tags[index].favoriteSlot == nil else { continue }
                let wanted = offset + 1
                let used = Set(document.tags.compactMap(\.favoriteSlot))
                if firstSeeding, Self.favoriteSlots.contains(wanted), !used.contains(wanted) {
                    document.tags[index].favoriteSlot = wanted
                } else if added.contains(where: { TagRef(name: $0).normalizedName == id }),
                          let free = Self.favoriteSlots.first(where: { !used.contains($0) }) {
                    document.tags[index].favoriteSlot = free
                }
            }
            document.seeded = true
            return added
        }
    }

    // MARK: Editing

    /// Adds a tag (Tags… editor, Settings ▸ Navigation ▸ Tags). Returns the existing entry when
    /// the name is known.
    @discardableResult
    public func add(_ name: String, color: TagColor = .none, showInSidebar: Bool = true) -> TagRegistryEntry? {
        guard let clean = Self.cleanName(name) else { return nil }
        let date = environment.clock.now()
        return mutate { document -> TagRegistryEntry in
            let id = TagRef(name: clean).normalizedName
            if let existing = document.tags.first(where: { $0.id == id }) { return existing }
            let entry = TagRegistryEntry(name: clean, color: color, showInSidebar: showInSidebar, lastUsed: date)
            document.tags.append(entry)
            return entry
        }
    }

    /// Renames a tag in the registry (the items are renamed by a `PropertyWriter` job, D-26).
    /// Returns `false` when the new name is empty or belongs to another tag.
    @discardableResult
    public func rename(_ name: String, to newName: String) -> Bool {
        guard let clean = Self.cleanName(newName) else { return false }
        let oldID = TagRef(name: name).normalizedName
        let newID = TagRef(name: clean).normalizedName
        return mutate { document -> Bool in
            guard let index = document.tags.firstIndex(where: { $0.id == oldID }) else { return false }
            guard newID == oldID || !document.tags.contains(where: { $0.id == newID }) else { return false }
            document.tags[index].name = clean
            return true
        }
    }

    /// Recolours a tag in the registry.
    public func setColor(_ color: TagColor, for name: String) {
        edit(name) { $0.color = color }
    }

    /// "Show in navigation pane".
    public func setShowInSidebar(_ shown: Bool, for name: String) {
        edit(name) { $0.showInSidebar = shown }
    }

    private func edit(_ name: String, _ body: (inout TagRegistryEntry) -> Void) {
        let id = TagRef(name: name).normalizedName
        mutate { document in
            guard let index = document.tags.firstIndex(where: { $0.id == id }) else { return }
            body(&document.tags[index])
        }
    }

    /// Deletes a tag from the registry (a merge may add it again while items carry it).
    @discardableResult
    public func remove(_ name: String) -> RemovedTag? {
        let id = TagRef(name: name).normalizedName
        return mutate { document -> RemovedTag? in
            guard let index = document.tags.firstIndex(where: { $0.id == id }) else { return nil }
            return RemovedTag(entry: document.tags.remove(at: index), index: index)
        }
    }

    /// Undoes ``remove(_:)``.
    public func restore(_ removed: RemovedTag) {
        mutate { document in
            guard !document.tags.contains(where: { $0.id == removed.entry.id }) else { return }
            var entry = removed.entry
            if let slot = entry.favoriteSlot, document.tags.contains(where: { $0.favoriteSlot == slot }) { entry.favoriteSlot = nil }
            document.tags.insert(entry, at: min(max(removed.index, 0), document.tags.count))
        }
    }

    /// `tag.addToFavorites`: puts the tag into the first free slot. Returns `false` when the
    /// strip is full or the tag is unknown.
    @discardableResult
    public func addToFavorites(_ name: String) -> Bool {
        let id = TagRef(name: name).normalizedName
        return mutate { document -> Bool in
            guard let index = document.tags.firstIndex(where: { $0.id == id }) else { return false }
            if document.tags[index].favoriteSlot != nil { return true }
            let used = Set(document.tags.compactMap(\.favoriteSlot))
            guard let free = Self.favoriteSlots.first(where: { !used.contains($0) }) else { return false }
            document.tags[index].favoriteSlot = free
            return true
        }
    }

    /// `tag.removeFromFavorites`: frees the slot; later favourites move up.
    public func removeFromFavorites(_ name: String) {
        let id = TagRef(name: name).normalizedName
        mutate { document in
            guard let index = document.tags.firstIndex(where: { $0.id == id }), let slot = document.tags[index].favoriteSlot else { return }
            document.tags[index].favoriteSlot = nil
            for other in document.tags.indices {
                if let otherSlot = document.tags[other].favoriteSlot, otherSlot > slot { document.tags[other].favoriteSlot = otherSlot - 1 }
            }
        }
    }

    /// Moves a favourite to `slot` (the strip is reordered by drag).
    public func moveFavorite(_ name: String, toSlot slot: Int) {
        guard Self.favoriteSlots.contains(slot) else { return }
        let id = TagRef(name: name).normalizedName
        mutate { document in
            var order = document.tags.indices.filter { document.tags[$0].favoriteSlot != nil }
                .sorted { (document.tags[$0].favoriteSlot ?? 0) < (document.tags[$1].favoriteSlot ?? 0) }
            guard let position = order.firstIndex(where: { document.tags[$0].id == id }) else { return }
            let moving = order.remove(at: position)
            order.insert(moving, at: min(slot - 1, order.count))
            for (offset, index) in order.enumerated() { document.tags[index].favoriteSlot = offset + 1 }
        }
    }

    /// Records that tags were applied from MacExplorer (unknown names are added).
    public func recordUsage(of names: [String]) {
        let date = environment.clock.now()
        mutate { document in
            for name in names.compactMap(Self.cleanName) {
                let id = TagRef(name: name).normalizedName
                if let index = document.tags.firstIndex(where: { $0.id == id }) {
                    document.tags[index].lastUsed = date
                } else {
                    document.tags.append(TagRegistryEntry(name: name, lastUsed: date))
                }
            }
        }
    }

    // MARK: Transfer (MAC-G075)

    /// Imports exported entries: `replacing` swaps the registry; otherwise unknown names are
    /// added and known ones keep the user's current values.
    public func importEntries(_ imported: [TagRegistryEntry], replacing: Bool) {
        mutate { document in
            if replacing {
                var seen = Set<String>()
                document.tags = imported.filter { seen.insert($0.id).inserted }
            } else {
                var used = Set(document.tags.compactMap(\.favoriteSlot))
                for var entry in imported where !document.tags.contains(where: { $0.id == entry.id }) {
                    if let slot = entry.favoriteSlot, used.contains(slot) { entry.favoriteSlot = nil }
                    if let slot = entry.favoriteSlot { used.insert(slot) }
                    document.tags.append(entry)
                }
            }
            document.seeded = true
        }
    }

    public func flush() async { await store.flush() }
    public func flushSynchronously() { store.flushSynchronously() }

    public func reset() {
        store.reset()
        broadcaster.yield(entries)
    }
}
