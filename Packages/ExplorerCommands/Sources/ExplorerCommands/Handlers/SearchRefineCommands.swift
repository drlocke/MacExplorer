import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

/// The search commands beyond round 1 (SRCH-013, SRCH-040, SRCH-069, SRCH-075 … SRCH-078,
/// SRCH-081, SRCH-082, SRCH-089, SRCH-092, SEARCH-G016, D-58): Search Again In ▸, Custom…, the
/// Search Options ▸ refinements Date Modified, Kind, Size and Other Properties, Search Syntax…,
/// Change Indexed Locations…, Save Search… and Copy Search Link.
///
/// Refinement payloads: Date Modified `.integer(<index of AQSQueryEditor.dateModifiedChoices>)`
/// (``customRangePayload`` = Custom Range…), Kind `.string(<kind>)`, Size `.string(<bucket>)`,
/// Other Properties `.property(<key>)`. Search Again In: `.location(<scope>)`,
/// `.string("fileContents")`, `.string("internet")`, `.string("custom")`.
final class SearchRefineCommands: CommandHandler {
    let environment: CommandEnvironment
    /// The Spotlight state of volumes by mount point (Turn On Indexing, SRCH-102).
    var indexStatuses: [String: IndexStatus] = [:]
    /// The volumes whose state is being read.
    var probingIndexStatuses: Set<String> = []

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .searchSearchAgainIn, .searchScopeCustom, .searchDateModified, .searchKind, .searchSize, .searchOtherProperties, .searchSyntaxHelp,
        .searchChangeIndexedLocations, .searchSave, .searchCopyLink,
    ]

    /// Search Again In ▸ special payloads.
    enum AgainPayload {
        static let fileContents = "fileContents"
        static let internet = "internet"
        static let custom = "custom"
        static let connectorPrefix = "connector:"
        static let removeConnectorPrefix = "removeConnector:"

        /// Search Again In ▸ <connector> (SRCH-094).
        static func connector(_ id: UUID) -> String { connectorPrefix + id.uuidString }
        /// ⌥ Remove “<connector>”.
        static func removeConnector(_ id: UUID) -> String { removeConnectorPrefix + id.uuidString }

        /// The connector a payload names after `prefix`.
        static func connectorID(in payload: String, prefix: String) -> UUID? {
            guard payload.hasPrefix(prefix) else { return nil }
            return UUID(uuidString: String(payload.dropFirst(prefix.count)))
        }
    }

    /// Date Modified ▸ Custom Range….
    static let customRangePayload = -1

    /// The help anchor of Search Syntax….
    static let syntaxHelpAnchor = "search-syntax"

    /// The properties of Other Properties ▸ per folder type (SRCH-078).
    static func otherProperties(for folderType: FolderType) -> [PropertyKey] {
        switch folderType {
        case .pictures: [.dateTaken, .tags, .type, .name, .folderPath]
        case .music: [.album, .artist, .genre, .duration]
        case .videos: [.duration, .type, .name, .folderPath]
        case .documents: [.type, .name, .folderPath, .tags, .authors]
        default: [.type, .name, .folderPath, .tags]
        }
    }

    /// The folder type Other Properties ▸ follows (SRCH-078): the searched folder's type while
    /// results are shown (the results view itself has the Search Results type), else the
    /// tab's folder type.
    static func searchedFolderType(of tab: TabModel, app: AppModel) async -> FolderType {
        guard case .search(let request) = tab.location else { return tab.viewSettings.folderType }
        let location = request.scope
        switch location {
        case .folder:
            let resolved = await app.viewSettingsService.resolve(location, capabilities: .none, children: nil, volumeClass: app.volumeClass(for: location))
            return resolved.settings.folderType
        case .library(let id):
            return app.stores.libraries.library(id)?.optimizeFor.folderType ?? .generalItems
        default:
            return .generalItems
        }
    }

    /// A fixed scope of Search Again In ▸.
    struct AgainScope {
        var location: Location
        var title: String
        var symbolName: String?
    }

    /// The fixed scopes of Search Again In ▸ (SRCH-013) in menu order: This Mac, Home, iCloud
    /// Drive (when present), each browsable volume and Libraries (when shown).
    static func againScopes(in app: AppModel) -> [AgainScope] {
        var scopes = [
            AgainScope(location: .thisMac, title: app.titles.info(for: .thisMac, cachedTitle: nil).baseTitle, symbolName: Location.thisMac.symbolName),
            AgainScope(location: .home, title: app.titles.info(for: .home, cachedTitle: nil).baseTitle, symbolName: Location.home.symbolName),
        ]
        if let iCloud = app.providedFolders()[.iCloudDrive] {
            scopes.append(AgainScope(location: .folder(at: iCloud), title: app.displayName(ofFolder: iCloud), symbolName: "icloud"))
        }
        for volume in app.volumes.volumes where volume.isBrowsable {
            scopes.append(AgainScope(location: .folder(at: volume.mountPoint), title: VolumeNaming.displayName(for: volume), symbolName: nil))
        }
        if app.settings[AppSettings.Keys.navigationPaneShowLibraries] {
            scopes.append(AgainScope(location: .libraries, title: app.titles.info(for: .libraries, cachedTitle: nil).baseTitle,
                                     symbolName: Location.libraries.symbolName))
        }
        return scopes
    }

    /// The location a search started from: the history entry before the results (the scope may
    /// have moved elsewhere since), else the search's base location.
    static func searchOrigin(of tab: TabModel) -> Location {
        // Search Again In adds Back entries of the same search; the origin is the newest entry
        // that is no search.
        let origin = tab.history.back.reversed().first { entry in
            if case .search = entry.location { return false }
            return true
        }
        return origin?.location ?? SearchCommands.baseLocation(of: tab)
    }

    /// The query text of the tab's search (empty without one).
    private static func queryText(of tab: TabModel) -> String {
        tab.search.isActive ? tab.search.queryText : ""
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if command == .searchChangeIndexedLocations, case .url(let url)? = context.payload { return turnOnIndexingState(for: url, in: context) }
        guard let tab = context.tab else { return .disabled }
        let text = Self.queryText(of: tab)
        switch command {
        case .searchSearchAgainIn:
            if case .string(let raw)? = context.payload, let id = AgainPayload.connectorID(in: raw, prefix: AgainPayload.removeConnectorPrefix) {
                return .enabledIf(app.stores.searchConnectors.connector(withID: id) != nil)
            }
            guard tab.search.isActive, !text.isEmpty else { return .disabled }
            if case .string(let raw)? = context.payload, let id = AgainPayload.connectorID(in: raw, prefix: AgainPayload.connectorPrefix) {
                guard app.stores.searchConnectors.connector(withID: id) != nil, app.services.searchConnectors != nil else { return .disabled }
                return .toggle(tab.search.connector?.id == id)
            }
            switch context.payload {
            case .location(let location)?: return .toggle(tab.search.scope?.location == location)
            case .string(AgainPayload.internet)?: return .enabledIf(!app.settings[AppSettings.Keys.searchWebSearchURL].isEmpty)
            case .string(AgainPayload.custom)?: return .enabledIf(app.dialogs != nil)
            default: return .enabled
            }
        case .searchScopeCustom:
            guard tab.search.isActive, let scope = tab.search.scope else { return .disabled }
            let isStandard = SearchScopeResolver.kind(of: scope, at: Self.searchOrigin(of: tab)) != nil
                || (scope.includesSubfolders && Self.againScopes(in: app).contains { $0.location == scope.location })
            return .toggle(!isStandard, isEnabled: app.dialogs != nil)
        case .searchDateModified:
            guard case .integer(let index)? = context.payload else { return .enabled }
            guard index != Self.customRangePayload else { return .enabledIf(context.window?.chrome != nil) }
            guard AQSQueryEditor.dateModifiedChoices.indices.contains(index) else { return .disabled }
            return .toggle(AQSQueryEditor.activeDateModified(in: text) == AQSQueryEditor.dateModifiedChoices[index])
        case .searchKind:
            guard case .string(let raw)? = context.payload else { return .enabled }
            guard let kind = AQSKeywordTable.Kind(rawValue: raw) else { return .disabled }
            return .toggle(AQSQueryEditor.activeKind(in: text) == kind)
        case .searchSize:
            guard case .string(let raw)? = context.payload else { return .enabled }
            guard let bucket = AQSKeywordTable.SizeBucket(rawValue: raw) else { return .disabled }
            return .toggle(AQSQueryEditor.activeSize(in: text) == bucket)
        case .searchOtherProperties:
            return .enabledIf(context.window?.chrome != nil)
        case .searchSyntaxHelp:
            return .enabledIf(environment.panels != nil)
        case .searchChangeIndexedLocations:
            return .enabledIf(app.dialogs != nil)
        case .searchSave:
            return .enabledIf(savedSearch(in: context) != nil && app.dialogs != nil)
        case .searchCopyLink:
            return .enabledIf(searchLink(in: context) != nil)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if command == .searchChangeIndexedLocations, case .url(let url)? = context.payload { return await turnOnIndexing(for: url, in: context) }
        guard let tab = context.tab else { return .unavailable }
        switch command {
        case .searchSearchAgainIn:
            return await searchAgain(in: tab, context: context)
        case .searchScopeCustom:
            return await customScope(in: tab, context: context)
        case .searchDateModified:
            guard case .integer(let index)? = context.payload else { return .performed }
            if index == Self.customRangePayload {
                // SRCH-064: the date popover of the search field opens after the keyword.
                let keyword = (AQSKeywordTable.keyword(for: .dateModified, language: .current) ?? "datemodified") + ":"
                let text = AQSQueryEditor.removeFilter(.dateModified, in: Self.queryText(of: tab))
                context.window?.chrome?.focusSearchField(query: text.isEmpty ? keyword : text + " " + keyword)
                return .performed
            }
            guard AQSQueryEditor.dateModifiedChoices.indices.contains(index) else { return .unavailable }
            await refine(AQSQueryEditor.setDateModified(AQSQueryEditor.dateModifiedChoices[index], in: Self.queryText(of: tab)), in: tab)
        case .searchKind:
            guard case .string(let raw)? = context.payload, let kind = AQSKeywordTable.Kind(rawValue: raw) else { return .performed }
            await refine(AQSQueryEditor.setKind(kind, in: Self.queryText(of: tab)), in: tab)
        case .searchSize:
            guard case .string(let raw)? = context.payload, let bucket = AQSKeywordTable.SizeBucket(rawValue: raw) else { return .performed }
            await refine(AQSQueryEditor.setSize(bucket, in: Self.queryText(of: tab)), in: tab)
        case .searchOtherProperties:
            guard case .property(let key)? = context.payload else { return .performed }
            let text = Self.queryText(of: tab)
            let inserted = AQSQueryEditor.insertKeyword(for: key, in: text, atUTF16Offset: text.utf16.count)
            context.window?.chrome?.focusSearchField(query: inserted.text)
        case .searchSyntaxHelp:
            environment.panels?.showHelp(anchor: Self.syntaxHelpAnchor)
        case .searchChangeIndexedLocations:
            app.dialogs?.showSettings(tab: .search)
        case .searchSave:
            return await saveSearch(in: context)
        case .searchCopyLink:
            guard let link = searchLink(in: context) else { return .unavailable }
            app.clipboard.copyText(link.absoluteString)
            app.feedback.report(CommandTexts.addressCopied, category: .clipboard, windowID: context.window?.id)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Runs the refined query (a search starts when none runs yet).
    private func refine(_ text: String, in tab: TabModel) async {
        await tab.search.search(text, commit: true)
    }

    // MARK: Search Again In (SRCH-013, D-58)

    private func searchAgain(in tab: TabModel, context: CommandContext) async -> CommandResult {
        let app = context.app
        if case .string(let raw)? = context.payload {
            if let id = AgainPayload.connectorID(in: raw, prefix: AgainPayload.connectorPrefix) {
                guard let connector = app.stores.searchConnectors.connector(withID: id) else { return .unavailable }
                await tab.search.runConnector(connector)
                return .performed
            }
            if let id = AgainPayload.connectorID(in: raw, prefix: AgainPayload.removeConnectorPrefix) {
                return removeConnector(id, in: context)
            }
        }
        switch context.payload {
        case .location(let location)?:
            // A new Back entry: Back returns to the results of the previous scope.
            let kind: SearchScopeResolver.ScopeKind? = location == .thisMac ? .thisMac : nil
            await tab.search.changeScope(SearchScope(location: location, includesSubfolders: true), remember: kind, pushesHistoryEntry: true)
        case .string(AgainPayload.fileContents)?:
            await tab.search.changeOptions { $0.includesFileContents = true }
        case .string(AgainPayload.internet)?:
            guard let url = Self.webSearchURL(template: app.settings[AppSettings.Keys.searchWebSearchURL], query: tab.search.queryText) else {
                return .unavailable
            }
            _ = await app.services.applications.openWithDefaultHandler(url)
        case .string(AgainPayload.custom)?:
            return await customScope(in: tab, context: context)
        default:
            break
        }
        return .performed
    }

    /// ⌥ Remove “<connector>” (SRCH-094): the connector leaves the list; Edit ▸ Undo puts it
    /// back at its place.
    private func removeConnector(_ id: UUID, in context: CommandContext) -> CommandResult {
        let store = context.app.stores.searchConnectors
        guard let removed = store.remove(id) else { return .unavailable }
        context.app.undo.register(Self.restoringConnector(removed, store: store), windowID: context.window?.id, tabID: context.tab?.id)
        return .performed
    }

    /// The undo step of a removed connector; its redo removes it again.
    static func restoringConnector(_ removed: SearchConnectorStore.RemovedConnector, store: SearchConnectorStore) -> ModelUndoStep {
        ModelUndoStep(actionName: removed.connector.removeTitle) {
            store.restore(removed)
            return ModelUndoStep(actionName: removed.connector.removeTitle) {
                guard let again = store.remove(removed.connector.id) else { return nil }
                return restoringConnector(again, store: store)
            }
        }
    }

    /// The web search of Search Again In ▸ Internet: `%@` in the template becomes the
    /// percent-encoded query; nothing else is sent (never a local path).
    static func webSearchURL(template: String, query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, template.contains("%@") else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: template.replacingOccurrences(of: "%@", with: encoded))
    }

    /// Custom… (SRCH-013): the search re-runs in the chosen folders (several are searched
    /// together) as a new Back entry.
    private func customScope(in tab: TabModel, context: CommandContext) async -> CommandResult {
        guard let dialogs = context.app.dialogs else { return .unavailable }
        let request = FolderPickerRequest(purpose: .chooseFolder, initialFolder: tab.search.scope?.location.folderURL ?? Self.searchOrigin(of: tab).folderURL,
                                          allowsMultipleSelection: true)
        guard let folders = await dialogs.chooseFolders(request, anchor: context.dialogAnchor), !folders.isEmpty else { return .cancelled }
        let scope = folders.count == 1 ? SearchScope(location: .folder(at: folders[0]), includesSubfolders: true)
            : SearchScope.roots(folders.map { URL(filePath: $0.commandPath, directoryHint: .isDirectory) })
        await tab.search.changeScope(scope, pushesHistoryEntry: true)
        return .performed
    }

    // MARK: Save and link (SRCH-089, SRCH-092, SEARCH-G016)

    /// The saved search of the tab: its search, or its tag view.
    private func savedSearch(in context: CommandContext) -> SavedSearch? {
        guard let tab = context.tab else { return nil }
        let preset = tab.viewSettings.preset
        switch tab.location {
        case .search(let request):
            let query = context.app.services.search.parse(request.query)
            let settings = context.app.settings
            let options = SpotlightQueryCompiler.Options(
                nameMatching: settings[AppSettings.Keys.searchNameMatching], distinguishesDiacritics: settings[AppSettings.Keys.searchDistinguishDiacritics],
                fuzzyNames: settings[AppSettings.Keys.searchFuzzyNames], showsFileNameExtensions: settings[AppSettings.Keys.viewShowFileNameExtensions],
                includesHiddenItems: request.options.includesHiddenItems, includesSystemFiles: request.options.includesSystemFiles)
            let raw = SpotlightQueryCompiler(options: options).compile(query).queryString ?? ""
            return SavedSearch(request: request, view: preset, rawQuery: raw)
        case .tag(let tag):
            return SavedSearch.tagView(tag, view: preset)
        default:
            return nil
        }
    }

    /// Save Search… (SRCH-089): the save panel proposes the query (or tag) name in the Saved
    /// Searches folder; "Add to Quick access" pins the file (D-59).
    private func saveSearch(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let search = savedSearch(in: context), let dialogs = app.dialogs else { return .unavailable }
        let store = app.stores.savedSearches
        let request = SaveSearchRequest(request: search.request, suggestedName: SavedSearchStore.suggestedFileName(for: search),
                                        suggestedFolder: store.directory)
        guard let result = await dialogs.saveSearch(request, anchor: context.dialogAnchor) else { return .cancelled }
        do {
            // The tags entered in the save panel are set on the file (SRCH-089).
            try await store.write(search, to: result.url, tags: result.tags)
        } catch {
            context.report(error.asExplorerError)
            return .performed
        }
        if result.addsToQuickAccess { _ = await app.stores.quickAccess.pinSavedSearch(result.url) }
        return .performed
    }

    /// The link of Copy Search Link: the search URL, or the tag URL of a tag view.
    private func searchLink(in context: CommandContext) -> URL? {
        switch context.tab?.location {
        case .search(let request)?: SearchURLCodec.url(for: request)
        case .tag(let tag)?: SearchURLCodec.url(for: tag)
        default: nil
        }
    }
}
