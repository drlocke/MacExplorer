import Foundation

extension ViewSettingsResolver {
    /// The content of `view-settings.json` (Appendix B §B.4.6) and the pure operations of
    /// `ViewSettingsStore` on it.
    ///
    /// Entries store only the preset fields that differ from the folder's base preset (the
    /// subtree rule, user template default or built-in template), so Apply to Folders and Reset
    /// Folders take effect by clearing patches. Pinned entries store the complete preset, so no
    /// later template change reaches them (VIEWS-G248). Every mutation that can be undone once
    /// returns a `Snapshot` of what it changed.
    public struct Records: Hashable, Sendable {
        /// The file version this build writes.
        public static let currentVersion = 1

        /// One remembered folder (or virtual location, or library).
        public struct StoredEntry: Hashable, Sendable {
            /// The folder identity (`nil` for virtual locations and libraries).
            public var key: FolderKey?
            /// The stored folder type; `nil` when the type comes from a subtree rule.
            public var template: FolderTemplates.TemplateID?
            /// Where the stored type came from.
            public var folderTypeSource: ViewSettings.FolderTypeSource
            /// The preset fields that differ from the base preset (all fields when pinned).
            public var patch: ViewSettings.PresetPatch
            /// Collapsed group identifiers (not part of the preset).
            public var collapsedGroups: Set<String>
            /// "Always open in this view".
            public var pinned: Bool
            /// Remembered expanded folders (≤ 200).
            public var expandedFolders: [ViewSettings.ExpandedEntry]
            /// The custom folder picture.
            public var folderPicture: StoredBookmark?
            /// The last visit (LRU).
            public var lastUsed: Date?

            /// A stored entry.
            public init(
                key: FolderKey?,
                template: FolderTemplates.TemplateID?,
                folderTypeSource: ViewSettings.FolderTypeSource,
                patch: ViewSettings.PresetPatch = ViewSettings.PresetPatch(),
                collapsedGroups: Set<String> = [],
                pinned: Bool = false,
                expandedFolders: [ViewSettings.ExpandedEntry] = [],
                folderPicture: StoredBookmark? = nil,
                lastUsed: Date? = nil
            ) {
                self.key = key
                self.template = template
                self.folderTypeSource = folderTypeSource
                self.patch = patch
                self.collapsedGroups = collapsedGroups
                self.pinned = pinned
                self.expandedFolders = Array(expandedFolders.prefix(ViewSettings.maximumExpandedFolders))
                self.folderPicture = folderPicture
                self.lastUsed = lastUsed
            }
        }

        /// "Also apply this template to all subfolders" (`template`) and "Apply to Sub-folders"
        /// (`preset`) of one folder (B.4.5).
        public struct SubtreeRule: Hashable, Codable, Sendable {
            /// The folder the rule belongs to (it applies to the folders inside it).
            public var key: FolderKey
            /// The template descendants get ("Also apply this template to all subfolders").
            public var template: FolderTemplates.TemplateID?
            /// The preset descendants get ("Apply to Sub-folders").
            public var preset: ViewSettings.Preset?

            /// A subtree rule.
            public init(key: FolderKey, template: FolderTemplates.TemplateID? = nil, preset: ViewSettings.Preset? = nil) {
                self.key = key
                self.template = template
                self.preset = preset
            }

            private enum CodingKeys: String, CodingKey { case key, template = "folderType", preset }
        }

        /// The state that one undoable operation changed (VIEWS-G249): `nil` values mean
        /// "was absent".
        public struct Snapshot: Hashable, Sendable {
            /// Previous folder entries by storage ID.
            public var entries: [String: StoredEntry?] = [:]
            /// Previous library entries by library ID.
            public var libraries: [String: StoredEntry?] = [:]
            /// Previous virtual-location entries by template.
            public var virtualLocations: [String: StoredEntry?] = [:]
            /// Previous user template defaults by template.
            public var templateDefaults: [String: ViewSettings.Preset?] = [:]
            /// The previous rules, when the operation changed them.
            public var subtreeRules: [SubtreeRule]?

            /// An empty snapshot.
            public init() {}

            /// Whether the operation changed nothing.
            public var isEmpty: Bool {
                entries.isEmpty && libraries.isEmpty && virtualLocations.isEmpty && templateDefaults.isEmpty && subtreeRules == nil
            }
        }

        /// The file version (B.4.6).
        public var version: Int
        /// Folder entries keyed by `FolderKey.storageID`.
        public var entries: [String: StoredEntry] { storage }
        private var storage: [String: StoredEntry]
        /// Storage IDs by folder path, so lookups by path stay O(1) with 10,000 entries.
        private var pathIndex: [String: String]
        /// User template defaults keyed by template raw value (Apply to Folders).
        public var templateDefaults: [String: ViewSettings.Preset]
        /// Subtree rules (B.4.5).
        public var subtreeRules: [SubtreeRule]
        /// Library views keyed by library ID (B.4.2).
        public var libraries: [String: StoredEntry]
        /// Virtual location views keyed by template raw value (D-66: all searches share one
        /// record, all tag views another).
        public var virtualLocations: [String: StoredEntry]

        /// Empty records (no remembered folder).
        public init() {
            version = Self.currentVersion
            storage = [:]
            pathIndex = [:]
            templateDefaults = [:]
            subtreeRules = []
            libraries = [:]
            virtualLocations = [:]
        }

        /// Records are equal when their content is; the path index is derived data.
        public static func == (lhs: Records, rhs: Records) -> Bool {
            lhs.version == rhs.version && lhs.storage == rhs.storage && lhs.templateDefaults == rhs.templateDefaults
                && lhs.subtreeRules == rhs.subtreeRules && lhs.libraries == rhs.libraries && lhs.virtualLocations == rhs.virtualLocations
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(version)
            hasher.combine(storage)
            hasher.combine(templateDefaults)
            hasher.combine(subtreeRules)
            hasher.combine(libraries)
            hasher.combine(virtualLocations)
        }

        /// The number of remembered folders (the LRU-bounded part).
        public var folderCount: Int { entries.count }

        /// All folder entries (unordered).
        public var allFolderEntries: [StoredEntry] { Array(entries.values) }

        /// Whether any pinned folder of `template` exists (the Apply to Folders alert then adds
        /// "Folders set to “Always open in this view” keep their settings.").
        public func hasPinnedEntries(of template: FolderTemplates.TemplateID) -> Bool {
            entries.values.contains { $0.pinned && $0.template == template }
                || virtualLocations[template.rawValue]?.pinned == true
        }

        // MARK: Lookup

        func storageID(for key: FolderKey) -> String? {
            if let id = key.identityID, storage[id] != nil { return id }
            if storage[key.pathID] != nil { return key.pathID }
            // An entry at the same path matches only when one side has no stable identity (a
            // different folder recreated at the path must not inherit the view).
            if let id = pathIndex[key.path], let entry = storage[id], entry.key?.hasStableIdentity == false || !key.hasStableIdentity {
                return id
            }
            return nil
        }

        private mutating func setEntry(_ entry: StoredEntry?, forID id: String) {
            if let oldPath = storage[id]?.key?.path, pathIndex[oldPath] == id { pathIndex.removeValue(forKey: oldPath) }
            storage[id] = entry
            if let path = entry?.key?.path { pathIndex[path] = id }
        }

        private mutating func replaceEntries(_ entries: [String: StoredEntry]) {
            storage = entries
            pathIndex = [:]
            for (id, entry) in entries {
                if let path = entry.key?.path { pathIndex[path] = id }
            }
        }

        /// The stored entry of a folder, library or virtual location.
        public func entry(for context: Context) -> StoredEntry? {
            if let library = context.library { return libraries[library.id.rawValue] }
            guard let key = context.key else { return virtualLocations[context.detectedTemplate.rawValue] }
            return storageID(for: key).flatMap { entries[$0] }
        }

        /// The nearest ancestor rule of the folder (`withTemplate` selects rules that set a type;
        /// otherwise rules that carry a preset).
        public func nearestSubtreeRule(for context: Context, withTemplate: Bool) -> SubtreeRule? {
            guard let key = context.key else { return nil }
            return subtreeRules
                .filter { $0.key.contains(key) && (withTemplate ? $0.template != nil : $0.preset != nil) }
                .max { $0.key.path.count < $1.key.path.count }
        }

        // MARK: Recording

        private mutating func write(_ entry: StoredEntry?, for context: Context, into snapshot: inout Snapshot) {
            if let library = context.library {
                let id = library.id.rawValue
                if snapshot.libraries[id] == nil { snapshot.libraries[id] = .some(libraries[id]) }
                libraries[id] = entry
            } else if let key = context.key {
                let existing = storageID(for: key)
                let target = key.storageID
                for id in Set([existing, target].compactMap { $0 }) where snapshot.entries[id] == nil {
                    snapshot.entries[id] = .some(entries[id])
                }
                if let existing, existing != target { setEntry(nil, forID: existing) }
                setEntry(entry, forID: target)
            } else {
                let id = context.detectedTemplate.rawValue
                if snapshot.virtualLocations[id] == nil { snapshot.virtualLocations[id] = .some(virtualLocations[id]) }
                virtualLocations[id] = entry
            }
        }

        /// Records a folder's view after a change (layout, sort, columns, collapsed groups,
        /// expansion, folder picture). The preset is stored as a patch against `basePreset`, or in
        /// full for pinned folders. With `rememberFolderViews` off nothing is written unless the
        /// folder is pinned (B.4.6). The LRU bound `limit` (`advanced.viewSettingsLimit`) is
        /// enforced afterwards.
        @discardableResult
        public mutating func record(
            _ settings: ViewSettings,
            for context: Context,
            basePreset: ViewSettings.Preset,
            rememberFolderViews: Bool,
            limit: Int,
            date: Date
        ) -> Snapshot {
            var snapshot = Snapshot()
            let existing = entry(for: context)
            guard rememberFolderViews || settings.pinned || existing?.pinned == true else { return snapshot }
            let storedTemplate: FolderTemplates.TemplateID? = settings.folderTypeSource == .subtreeRule ? existing?.template : settings.template
            let source: ViewSettings.FolderTypeSource = settings.folderTypeSource == .subtreeRule
                ? existing?.folderTypeSource ?? .subtreeRule : settings.folderTypeSource
            let entry = StoredEntry(
                key: context.key,
                template: storedTemplate,
                folderTypeSource: source,
                patch: settings.pinned ? ViewSettings.PresetPatch(complete: settings.preset)
                    : ViewSettings.PresetPatch(from: basePreset, to: settings.preset),
                collapsedGroups: settings.collapsedGroups,
                pinned: settings.pinned,
                expandedFolders: settings.expandedFolders,
                folderPicture: settings.folderPicture,
                lastUsed: date
            )
            write(entry, for: context, into: &snapshot)
            evictLeastRecentlyUsed(limit: limit)
            return snapshot
        }

        /// Records a visit: stores the detected folder type of a folder without an entry (a
        /// detected type is not re-evaluated later, B.4.4 step 5; an `undetermined` one is) and
        /// updates `lastUsed`.
        public mutating func recordVisit(
            for context: Context,
            detectedTemplate: FolderTemplates.TemplateID,
            source: ViewSettings.FolderTypeSource,
            rememberFolderViews: Bool,
            limit: Int,
            date: Date
        ) {
            var snapshot = Snapshot()
            if var existing = entry(for: context) {
                existing.lastUsed = date
                if existing.folderTypeSource.allowsRedetection {
                    existing.template = detectedTemplate
                    existing.folderTypeSource = source
                }
                write(existing, for: context, into: &snapshot)
            } else {
                guard rememberFolderViews else { return }
                write(StoredEntry(key: context.key, template: detectedTemplate, folderTypeSource: source, lastUsed: date), for: context, into: &snapshot)
            }
            evictLeastRecentlyUsed(limit: limit)
        }

        /// Removes the least recently used unpinned folder entries until at most `limit` remain
        /// (pinned entries are exempt and do not count against evictable space).
        public mutating func evictLeastRecentlyUsed(limit: Int) {
            guard entries.count > limit else { return }
            let evictable = entries.filter { !$0.value.pinned }
                .sorted { ($0.value.lastUsed ?? .distantPast, $0.key) < ($1.value.lastUsed ?? .distantPast, $1.key) }
            var excess = entries.count - max(limit, 0)
            for (id, _) in evictable where excess > 0 {
                setEntry(nil, forID: id)
                excess -= 1
            }
        }

        /// Updates the stored path of a renamed or moved folder and of its descendants (entries
        /// and rules). Entries keyed by identifier keep their record either way; path-keyed
        /// entries are re-keyed.
        public mutating func folderMoved(from oldKey: FolderKey, to newKey: FolderKey) {
            let oldPrefix = oldKey.path == "/" ? "/" : oldKey.path + "/"
            func moved(_ path: String) -> String? {
                if path == oldKey.path { return newKey.path }
                guard path.hasPrefix(oldPrefix) else { return nil }
                return (newKey.path == "/" ? "" : newKey.path) + "/" + path.dropFirst(oldPrefix.count)
            }
            var updated: [String: StoredEntry] = [:]
            for (id, var entry) in entries {
                guard let key = entry.key, let newPath = moved(key.path) else {
                    updated[id] = entry
                    continue
                }
                let identity = key.path == oldKey.path ? (newKey.volume ?? key.volume, newKey.fileID ?? key.fileID) : (key.volume, key.fileID)
                let newEntryKey = FolderKey(volume: identity.0, fileID: identity.1, path: newPath)
                entry.key = newEntryKey
                updated[newEntryKey.storageID] = entry
            }
            replaceEntries(updated)
            subtreeRules = subtreeRules.map { rule in
                guard let newPath = moved(rule.key.path) else { return rule }
                var copy = rule
                copy.key = FolderKey(volume: rule.key.volume, fileID: rule.key.fileID, path: newPath)
                return copy
            }
        }

        /// Forgets a folder's entry (for example when the folder was deleted).
        public mutating func removeEntry(for context: Context) {
            var snapshot = Snapshot()
            write(nil, for: context, into: &snapshot)
        }

        // MARK: Undoable operations (B.4.5)

        private mutating func clearPresets(of template: FolderTemplates.TemplateID, into snapshot: inout Snapshot) {
            for (id, entry) in entries where !entry.pinned && entry.template == template && !entry.patch.isEmpty {
                if snapshot.entries[id] == nil { snapshot.entries[id] = .some(entry) }
                var cleared = entry
                cleared.patch = ViewSettings.PresetPatch()
                setEntry(cleared, forID: id)
            }
            let virtualID = template.rawValue
            if let entry = virtualLocations[virtualID], !entry.pinned, !entry.patch.isEmpty {
                if snapshot.virtualLocations[virtualID] == nil { snapshot.virtualLocations[virtualID] = .some(entry) }
                var cleared = entry
                cleared.patch = ViewSettings.PresetPatch()
                virtualLocations[virtualID] = cleared
            }
        }

        private mutating func setTemplateDefault(_ preset: ViewSettings.Preset?, for template: FolderTemplates.TemplateID, into snapshot: inout Snapshot) {
            let id = template.rawValue
            if snapshot.templateDefaults[id] == nil { snapshot.templateDefaults[id] = .some(templateDefaults[id]) }
            templateDefaults[id] = preset
        }

        /// Apply to Folders / Use as Defaults (VIEW-074): the folder's effective preset becomes the
        /// user template default of its type, and the preset fields of every unpinned entry of that
        /// type are cleared (entries keep type, source, pin, expansion and folder picture).
        @discardableResult
        public mutating func applyToFolders(of template: FolderTemplates.TemplateID, preset: ViewSettings.Preset) -> Snapshot {
            var snapshot = Snapshot()
            setTemplateDefault(preset.normalized(), for: template, into: &snapshot)
            clearPresets(of: template, into: &snapshot)
            return snapshot
        }

        /// "Use as Defaults for All Folders" (⌥, VIEWS-G249): Apply to Folders for every folder
        /// type of the file system (the five selectable types and Downloads). Virtual locations
        /// keep their own templates.
        @discardableResult
        public mutating func applyToAllFolderTypes(preset: ViewSettings.Preset) -> Snapshot {
            var snapshot = Snapshot()
            for template in FolderTemplates.TemplateID.userSelectable + [.downloads] {
                setTemplateDefault(preset.normalized(), for: template, into: &snapshot)
                clearPresets(of: template, into: &snapshot)
            }
            return snapshot
        }

        /// Reset Folders (VIEW-075): removes the user template default of the type and clears the
        /// preset fields of every unpinned entry of that type.
        @discardableResult
        public mutating func resetFolders(of template: FolderTemplates.TemplateID) -> Snapshot {
            var snapshot = Snapshot()
            if templateDefaults[template.rawValue] != nil { setTemplateDefault(nil, for: template, into: &snapshot) }
            clearPresets(of: template, into: &snapshot)
            return snapshot
        }

        /// Reset This Folder (`view.resetFolder`): clears the folder's preset fields and its pin,
        /// so it follows its type again.
        @discardableResult
        public mutating func resetThisFolder(_ context: Context) -> Snapshot {
            var snapshot = Snapshot()
            guard var entry = entry(for: context) else { return snapshot }
            entry.patch = ViewSettings.PresetPatch()
            entry.pinned = false
            write(entry, for: context, into: &snapshot)
            return snapshot
        }

        /// Reset All Folders… (`view.resetAllFolders`): clears entries, template defaults and
        /// subtree rules; pinned entries survive unless `includingPinned`. Not undoable.
        public mutating func resetAllFolders(includingPinned: Bool) {
            if includingPinned {
                replaceEntries([:])
                virtualLocations.removeAll()
                libraries.removeAll()
            } else {
                replaceEntries(storage.filter { $0.value.pinned })
                virtualLocations = virtualLocations.filter { $0.value.pinned }
                libraries = libraries.filter { $0.value.pinned }
            }
            templateDefaults.removeAll()
            subtreeRules.removeAll()
        }

        /// Apply to Sub-folders (VIEWS-G249): the preset reaches every remembered unpinned
        /// descendant (their preset fields are cleared so they follow the rule) and a subtree rule
        /// with the preset is stored for later-opened descendants.
        @discardableResult
        public mutating func applyToSubfolders(of key: FolderKey, preset: ViewSettings.Preset) -> Snapshot {
            var snapshot = Snapshot()
            snapshot.subtreeRules = subtreeRules
            for (id, entry) in entries where !entry.pinned {
                guard let entryKey = entry.key, key.contains(entryKey), !entry.patch.isEmpty else { continue }
                if snapshot.entries[id] == nil { snapshot.entries[id] = .some(entry) }
                var cleared = entry
                cleared.patch = ViewSettings.PresetPatch()
                setEntry(cleared, forID: id)
            }
            upsertRule(for: key) { $0.preset = preset.normalized() }
            return snapshot
        }

        private mutating func upsertRule(for key: FolderKey, _ update: (inout SubtreeRule) -> Void) {
            if let index = subtreeRules.firstIndex(where: { $0.key.storageID == key.storageID || $0.key.path == key.path }) {
                update(&subtreeRules[index])
                subtreeRules[index].key = key
            } else {
                var rule = SubtreeRule(key: key)
                update(&rule)
                subtreeRules.append(rule)
            }
        }

        /// "Optimize this folder for" (VIEW-073): sets the folder's type with source `user` and
        /// resets its preset fields to the new type's template unless the folder is pinned. With
        /// `alsoSubfolders`, one subtree rule stores the type for all descendants.
        @discardableResult
        public mutating func optimizeFolder(
            _ context: Context,
            for template: FolderTemplates.TemplateID,
            alsoSubfolders: Bool,
            limit: Int,
            date: Date
        ) -> Snapshot {
            var snapshot = Snapshot()
            var entry = entry(for: context) ?? StoredEntry(key: context.key, template: nil, folderTypeSource: .user)
            entry.template = template
            entry.folderTypeSource = .user
            if !entry.pinned { entry.patch = ViewSettings.PresetPatch() }
            entry.lastUsed = date
            write(entry, for: context, into: &snapshot)
            if alsoSubfolders, let key = context.key {
                snapshot.subtreeRules = subtreeRules
                upsertRule(for: key) { $0.template = template }
            }
            evictLeastRecentlyUsed(limit: limit)
            return snapshot
        }

        /// The custom folder picture of Properties ▸ Customize (PANE-139). Unlike view changes it is
        /// written whatever `view.rememberFolderViews` says, and the resolver reads it either way,
        /// so OK never drops the chosen picture. A folder without an entry gets one with its
        /// detected type and no preset fields (it keeps following its template); `nil` (Restore
        /// Default) removes the picture and keeps every other field of the entry. Returns an empty
        /// snapshot when the folder already has that picture.
        @discardableResult
        public mutating func setFolderPicture(_ picture: StoredBookmark?, for context: Context, limit: Int, date: Date) -> Snapshot {
            var snapshot = Snapshot()
            let existing = entry(for: context)
            guard existing?.folderPicture != picture else { return snapshot }
            var entry = existing ?? StoredEntry(key: context.key, template: context.detectedTemplate, folderTypeSource: context.detectedSource)
            if let key = context.key { entry.key = key }
            entry.folderPicture = picture
            entry.lastUsed = date
            write(entry, for: context, into: &snapshot)
            evictLeastRecentlyUsed(limit: limit)
            return snapshot
        }

        /// "Always open in this view" (VIEWS-G248). Pinning stores the complete effective preset;
        /// unpinning keeps the current view as a patch against `basePreset`.
        @discardableResult
        public mutating func setPinned(
            _ pinned: Bool,
            for context: Context,
            effective settings: ViewSettings,
            basePreset: ViewSettings.Preset,
            limit: Int,
            date: Date
        ) -> Snapshot {
            var copy = settings
            copy.pinned = pinned
            var snapshot = Snapshot()
            let entry = StoredEntry(
                key: context.key,
                template: settings.folderTypeSource == .subtreeRule ? nil : settings.template,
                folderTypeSource: settings.folderTypeSource,
                patch: pinned ? ViewSettings.PresetPatch(complete: copy.preset) : ViewSettings.PresetPatch(from: basePreset, to: copy.preset),
                collapsedGroups: copy.collapsedGroups,
                pinned: pinned,
                expandedFolders: copy.expandedFolders,
                folderPicture: copy.folderPicture,
                lastUsed: date
            )
            write(entry, for: context, into: &snapshot)
            evictLeastRecentlyUsed(limit: limit)
            return snapshot
        }

        /// Reverts one operation (Edit ▸ Undo).
        public mutating func restore(_ snapshot: Snapshot) {
            for (id, entry) in snapshot.entries { setEntry(entry, forID: id) }
            for (id, entry) in snapshot.libraries { libraries[id] = entry }
            for (id, entry) in snapshot.virtualLocations { virtualLocations[id] = entry }
            for (id, preset) in snapshot.templateDefaults { templateDefaults[id] = preset }
            if let rules = snapshot.subtreeRules { subtreeRules = rules }
        }
    }
}

// MARK: - Codable (B.4.6 shape)

extension ViewSettingsResolver.Records: Codable {
    private enum CodingKeys: String, CodingKey { case version, entries, templateDefaults, subtreeRules, libraries, virtualLocations }

    private struct EntryRecord: Codable {
        var key: ViewSettingsResolver.FolderKey?
        var settings: StoredSettings
        var lastUsed: String?
    }

    private struct StoredSettings: Codable {
        var folderType: FolderTemplates.TemplateID?
        var folderTypeSource: ViewSettings.FolderTypeSource?
        var preset: ViewSettings.PresetPatch?
        var collapsedGroups: [String]?
        var pinned: Bool?
        var expandedFolders: [ViewSettings.ExpandedEntry]?
        var folderPicture: StoredBookmark?
    }

    /// Decodes one element at a time and skips elements that fail (tolerant decoding); each skip
    /// is logged in the `stores` category.
    struct Lossy<Element: Decodable>: Decodable {
        var elements: [Element]
        /// The number of elements that could not be decoded.
        var droppedCount: Int

        init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            var result: [Element] = []
            var dropped = 0
            while !container.isAtEnd {
                do {
                    result.append(try container.decode(Element.self))
                } catch {
                    dropped += 1
                    Log.stores.error("View settings: dropped an undecodable \(String(describing: Element.self), privacy: .public): \(ExplorerError.logDescription(of: error), privacy: .private)")
                    _ = try? container.decode(SettingValue.self)
                }
            }
            elements = result
            droppedCount = dropped
        }
    }

    private static let dateFormat = Date.ISO8601FormatStyle()

    private static func record(_ entry: StoredEntry) -> EntryRecord {
        EntryRecord(
            key: entry.key,
            settings: StoredSettings(
                folderType: entry.template,
                folderTypeSource: entry.folderTypeSource,
                preset: entry.patch.isEmpty ? nil : entry.patch,
                collapsedGroups: entry.collapsedGroups.isEmpty ? nil : entry.collapsedGroups.sorted(),
                pinned: entry.pinned ? true : nil,
                expandedFolders: entry.expandedFolders.isEmpty ? nil : entry.expandedFolders,
                folderPicture: entry.folderPicture
            ),
            lastUsed: entry.lastUsed.map { $0.formatted(dateFormat) }
        )
    }

    private static func entry(_ record: EntryRecord) -> StoredEntry {
        StoredEntry(
            key: record.key,
            template: record.settings.folderType,
            folderTypeSource: record.settings.folderTypeSource ?? .detected,
            patch: record.settings.preset ?? ViewSettings.PresetPatch(),
            collapsedGroups: Set(record.settings.collapsedGroups ?? []),
            pinned: record.settings.pinned ?? false,
            expandedFolders: record.settings.expandedFolders ?? [],
            folderPicture: record.settings.folderPicture,
            lastUsed: record.lastUsed.flatMap { try? Date($0, strategy: dateFormat) }
        )
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        let decoded = try c.decodeIfPresent(Lossy<EntryRecord>.self, forKey: .entries)?.elements ?? []
        for record in decoded {
            guard let key = record.key else { continue }
            var entry = Self.entry(record)
            entry.key = key
            setEntry(entry, forID: key.storageID)
        }
        let defaults = (try? c.decodeIfPresent([String: ViewSettings.Preset].self, forKey: .templateDefaults)) ?? nil
        templateDefaults = (defaults ?? [:]).filter { FolderTemplates.TemplateID(rawValue: $0.key) != nil }
        subtreeRules = try c.decodeIfPresent(Lossy<SubtreeRule>.self, forKey: .subtreeRules)?.elements ?? []
        let libraryRecords = (try? c.decodeIfPresent([String: EntryRecord].self, forKey: .libraries)) ?? nil
        libraries = (libraryRecords ?? [:]).mapValues(Self.entry)
        let virtualRecords = (try? c.decodeIfPresent([String: EntryRecord].self, forKey: .virtualLocations)) ?? nil
        virtualLocations = (virtualRecords ?? [:]).filter { FolderTemplates.TemplateID(rawValue: $0.key) != nil }.mapValues(Self.entry)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        let sorted = entries.sorted { $0.key < $1.key }.map { Self.record($0.value) }
        try c.encode(sorted, forKey: .entries)
        try c.encode(templateDefaults, forKey: .templateDefaults)
        try c.encode(subtreeRules, forKey: .subtreeRules)
        try c.encode(libraries.mapValues(Self.record), forKey: .libraries)
        try c.encode(virtualLocations.mapValues(Self.record), forKey: .virtualLocations)
    }
}
