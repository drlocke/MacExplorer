import ExplorerCore
import Foundation

/// Export Settings… and Import Settings… (MAC-G075, Appendix B §B.5.8): a `.mexsettings` JSON
/// document (UTType `de.macexplorer.MacExplorer.settings`, conforming to `public.json`) with
/// `schemaVersion`, `appVersion`, `exportedAt` and the checked sections.
///
/// Never exported: `System` rows, `ui.*` state (including the command bar layout), caches,
/// window placement and any password (network favorites are URLs without password). Imports
/// show a ``Preview`` (sections and counts) and apply with Merge or Replace; the settings section
/// runs through the MAC-G073 migrations; pins resolve by bookmark first, then by path, and
/// unresolvable pins are imported as unavailable; imported custom actions stay disabled until
/// each command is approved.
public struct SettingsTransfer: Sendable {
    /// The file extension.
    public static let fileExtension = "mexsettings"
    /// The exported UTType identifier (declared in the app's `UTExportedTypeDeclarations`).
    public static let typeIdentifier = "de.macexplorer.MacExplorer.settings"
    /// The format marker inside the document.
    public static let formatName = "MacExplorer settings"

    /// The sections of the document (the export sheet's check boxes).
    public enum Section: String, CaseIterable, Codable, Hashable, Sendable {
        case settings
        case keyBindings
        case pins
        case tags
        case customActions
        case networkFavorites
        case servers
        case savedSearches

        /// The localized check box title.
        public var title: String { locDynamic(titleKey) }

        /// The String Catalog key of the title.
        public var titleKey: String {
            switch self {
            case .settings: locKey("transfer.section.settings")
            case .keyBindings: locKey("transfer.section.keyBindings")
            case .pins: locKey("transfer.section.pins")
            case .tags: locKey("transfer.section.tags")
            case .customActions: locKey("transfer.section.customActions")
            case .networkFavorites: locKey("transfer.section.networkFavorites")
            case .servers: locKey("transfer.section.servers")
            case .savedSearches: locKey("transfer.section.savedSearches")
            }
        }
    }

    /// Merge adds to the current data; Replace swaps the section's data.
    public enum ImportMode: String, Hashable, Sendable {
        case merge
        case replace
    }

    /// The settings section: the migratable document form.
    public struct SettingsSection: Codable, Hashable, Sendable {
        /// The schema version of the values (imports migrate from it).
        public var schemaVersion: Int
        /// The explicitly set `settings.v1` values (no `ui.*`, no `System` rows).
        public var values: [String: SettingValue]
    }

    /// The servers with their groups (SRV-001): addresses and user names, never passwords.
    public struct ServersSection: Codable, Hashable, Sendable {
        /// The groups in order.
        public var groups: [ServerGroup]
        /// The servers.
        public var servers: [ServerEntry]
    }

    /// An exported saved search file.
    public struct SavedSearchFile: Codable, Hashable, Sendable {
        /// The file name (`Report.savedSearch`).
        public var name: String
        /// The property list.
        public var data: Data
    }

    /// The document.
    public struct Document: Codable, Hashable, Sendable {
        /// ``SettingsTransfer/formatName``.
        public var format: String
        /// The settings schema version of the exporting build.
        public var schemaVersion: Int
        /// The version of the exporting app ("1.2 (34)").
        public var appVersion: String
        /// When the file was written.
        public var exportedAt: Date
        /// The settings section.
        public var settings: SettingsSection?
        /// The key bindings section (preset, overrides, preset-linked values).
        public var keyBindings: KeyBindingsStore.State?
        /// The Quick access pins (bookmark data plus path).
        public var pins: [QuickAccessPin]?
        /// The tag registry.
        public var tags: [TagRegistryEntry]?
        /// The custom actions (imported disabled until approved).
        public var customActions: [CustomAction]?
        /// Network favorites: URLs only, never passwords.
        public var networkFavorites: [URL]?
        /// The servers and groups.
        public var servers: ServersSection?
        /// The saved-search files.
        public var savedSearches: [SavedSearchFile]?

        /// The sections the document contains.
        public var sections: Set<Section> {
            var result = Set<Section>()
            if settings != nil { result.insert(.settings) }
            if keyBindings != nil { result.insert(.keyBindings) }
            if pins != nil { result.insert(.pins) }
            if tags != nil { result.insert(.tags) }
            if customActions != nil { result.insert(.customActions) }
            if networkFavorites != nil { result.insert(.networkFavorites) }
            if servers != nil { result.insert(.servers) }
            if savedSearches != nil { result.insert(.savedSearches) }
            return result
        }
    }

    /// The import preview: the sections with their item counts.
    public struct Preview: Hashable, Sendable {
        public var appVersion: String
        public var exportedAt: Date
        public var schemaVersion: Int
        /// The number of entries per contained section.
        public var counts: [Section: Int]
        /// The document was written by a newer schema (read best-effort).
        public var isFromNewerVersion: Bool

        /// The sections in display order.
        public var sections: [Section] { Section.allCases.filter { counts[$0] != nil } }
    }

    /// What an import did.
    public struct ImportResult: Hashable, Sendable {
        public var importedSections: Set<Section> = []
        /// The setting keys written.
        public var settingKeys: Set<String> = []
        /// Pins whose target could not be resolved (imported as unavailable, listed to the user).
        public var unresolvedPins: [QuickAccessPin] = []
        /// Imported custom actions waiting for review.
        public var actionsAwaitingApproval: [CustomAction] = []
        /// Saved search files written.
        public var savedSearchFiles: [URL] = []
    }

    let settings: SettingsStore
    let keyBindings: KeyBindingsStore
    let quickAccess: QuickAccessStore
    let tags: TagRegistryStore
    let customActions: CustomActionsStore
    let networkLocations: NetworkLocationStore
    let servers: ServerListStore
    let savedSearches: SavedSearchStore
    let appVersion: String
    let clock: StoreClock

    public init(
        settings: SettingsStore,
        keyBindings: KeyBindingsStore,
        quickAccess: QuickAccessStore,
        tags: TagRegistryStore,
        customActions: CustomActionsStore,
        networkLocations: NetworkLocationStore,
        servers: ServerListStore,
        savedSearches: SavedSearchStore,
        appVersion: String,
        clock: StoreClock = .system
    ) {
        self.settings = settings
        self.keyBindings = keyBindings
        self.quickAccess = quickAccess
        self.tags = tags
        self.customActions = customActions
        self.networkLocations = networkLocations
        self.servers = servers
        self.savedSearches = savedSearches
        self.appVersion = appVersion
        self.clock = clock
    }

    // MARK: Export

    /// The document with the checked sections.
    public func makeDocument(sections: Set<Section>) async -> Document {
        var document = Document(format: Self.formatName, schemaVersion: SettingsMigration.currentSchemaVersion, appVersion: appVersion, exportedAt: clock.now())
        if sections.contains(.settings) {
            // Only settings.v1 rows: key binding rows travel in their own section, ui.* and
            // System rows never.
            let values = settings.exportableValues.filter { key, _ in AppSettings.descriptor(forKey: key)?.storage == .settingsDocument }
            document.settings = SettingsSection(schemaVersion: settings.storedSettings.schemaVersion, values: values)
        }
        if sections.contains(.keyBindings) { document.keyBindings = keyBindings.state }
        if sections.contains(.pins) { document.pins = quickAccess.pins }
        if sections.contains(.tags) { document.tags = tags.entries }
        if sections.contains(.customActions) { document.customActions = customActions.actions }
        if sections.contains(.networkFavorites) { document.networkFavorites = networkLocations.exportableURLs }
        if sections.contains(.servers) { document.servers = ServersSection(groups: servers.list.groups, servers: servers.list.servers) }
        if sections.contains(.savedSearches) {
            var files: [SavedSearchFile] = []
            for url in await savedSearches.savedSearchFiles() {
                if let data = try? Data(contentsOf: url) { files.append(SavedSearchFile(name: url.lastPathComponent, data: data)) }
            }
            document.savedSearches = files
        }
        return document
    }

    /// The `.mexsettings` bytes of the checked sections.
    public func export(sections: Set<Section>) async throws -> Data {
        let document = await makeDocument(sections: sections)
        do {
            let encoder = JSONCoding.encoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            return try encoder.encode(document)
        } catch {
            throw ExplorerError(.writeFailed, underlyingDescription: String(describing: error))
        }
    }

    /// Writes the export to `url` atomically.
    public func export(sections: Set<Section>, to url: URL) async throws {
        let data = try await export(sections: sections)
        let worker = BlockingWorker(label: "de.macexplorer.stores.transfer")
        try await worker.runThrowing {
            do {
                try data.write(to: url, options: [.atomic])
            } catch {
                throw ExplorerError(error, url: url)
            }
        }
    }

    // MARK: Import

    /// Decodes a `.mexsettings` document; `nil` when the data is not one.
    public static func decode(_ data: Data) -> Document? {
        guard let document = try? JSONCoding.decode(Document.self, from: data), document.format == formatName else { return nil }
        return document
    }

    /// The preview of a document (sections with counts). Throws `corrupt` for other files.
    public static func preview(of data: Data) throws -> Preview {
        guard let document = decode(data) else { throw ExplorerError(.corrupt) }
        var counts: [Section: Int] = [:]
        if let settings = document.settings { counts[.settings] = settings.values.count }
        if let bindings = document.keyBindings { counts[.keyBindings] = bindings.bindings.count }
        if let pins = document.pins { counts[.pins] = pins.count }
        if let tags = document.tags { counts[.tags] = tags.count }
        if let actions = document.customActions { counts[.customActions] = actions.count }
        if let urls = document.networkFavorites { counts[.networkFavorites] = urls.count }
        if let section = document.servers { counts[.servers] = section.servers.count }
        if let files = document.savedSearches { counts[.savedSearches] = files.count }
        return Preview(
            appVersion: document.appVersion,
            exportedAt: document.exportedAt,
            schemaVersion: document.schemaVersion,
            counts: counts,
            isFromNewerVersion: document.schemaVersion > SettingsMigration.currentSchemaVersion
        )
    }

    /// The localized preview line of a section ("Settings: 12").
    public static func previewLine(for section: Section, count: Int) -> String {
        loc("transfer.preview.line \(section.title) \(count)")
    }

    /// Imports the chosen sections of a document with Merge or Replace.
    public func importDocument(_ data: Data, sections: Set<Section>, mode: ImportMode) async throws -> ImportResult {
        guard let document = Self.decode(data) else { throw ExplorerError(.corrupt) }
        var result = ImportResult()
        let replacing = mode == .replace
        let wanted = sections.intersection(document.sections)

        if wanted.contains(.settings), let section = document.settings {
            let migrated = SettingsMigration.migrate(AppSettings(schemaVersion: section.schemaVersion, values: section.values))
            let values = migrated.settings.values.filter { key, _ in AppSettings.descriptor(forKey: key)?.storage == .settingsDocument }
            result.settingKeys = settings.importValues(values, replacing: replacing)
            result.importedSections.insert(.settings)
        }
        if wanted.contains(.keyBindings), let state = document.keyBindings {
            if replacing {
                keyBindings.replace(with: state)
            } else {
                var merged = keyBindings.state
                merged.presetName = state.presetName
                for (command, bindings) in state.bindings { merged.bindings[command] = bindings }
                for (key, value) in state.linkedSettings { merged.linkedSettings[key] = value }
                keyBindings.replace(with: merged)
            }
            result.importedSections.insert(.keyBindings)
        }
        if wanted.contains(.pins), let pins = document.pins {
            if replacing { quickAccess.replacePins([]) }
            result.unresolvedPins = await quickAccess.importPins(pins.map(\.target)).unresolved
            result.importedSections.insert(.pins)
        }
        if wanted.contains(.tags), let entries = document.tags {
            tags.importEntries(entries, replacing: replacing)
            result.importedSections.insert(.tags)
        }
        if wanted.contains(.customActions), let actions = document.customActions {
            result.actionsAwaitingApproval = customActions.importActions(actions, replacing: replacing)
            result.importedSections.insert(.customActions)
        }
        if wanted.contains(.networkFavorites), let urls = document.networkFavorites {
            networkLocations.importFavoriteServers(urls, replacing: replacing)
            result.importedSections.insert(.networkFavorites)
        }
        if wanted.contains(.servers), let section = document.servers {
            servers.importList(ServerList(groups: section.groups, servers: section.servers), replacing: replacing)
            result.importedSections.insert(.servers)
        }
        if wanted.contains(.savedSearches), let files = document.savedSearches {
            result.savedSearchFiles = try await writeSavedSearches(files, replacing: replacing)
            result.importedSections.insert(.savedSearches)
        }
        return result
    }

    private func writeSavedSearches(_ files: [SavedSearchFile], replacing: Bool) async throws -> [URL] {
        let directory = savedSearches.directory
        let worker = BlockingWorker(label: "de.macexplorer.stores.transfer")
        return try await worker.runThrowing {
            var written: [URL] = []
            let fileManager = FileManager.default
            do {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            } catch {
                throw ExplorerError(error, url: directory)
            }
            for file in files {
                let name = (file.name as NSString).lastPathComponent
                guard !name.isEmpty, !name.hasPrefix(".") else { continue }
                var target = directory.appendingPathComponent(name, isDirectory: false) // posix-name: file name stored in the export archive
                if fileManager.fileExists(atPath: target.path) && !replacing {
                    // Merge keeps existing files: the import gets a numbered name.
                    let stem = (name as NSString).deletingPathExtension
                    let ext = (name as NSString).pathExtension
                    var counter = 2
                    repeat {
                        target = directory.appendingPathComponent("\(stem) (\(counter))" + (ext.isEmpty ? "" : ".\(ext)"), isDirectory: false) // posix-name: numbered archive name
                        counter += 1
                    } while fileManager.fileExists(atPath: target.path)
                }
                do {
                    try file.data.write(to: target, options: [.atomic])
                    written.append(target)
                } catch {
                    throw ExplorerError(error, url: target)
                }
            }
            return written
        }
    }
}
