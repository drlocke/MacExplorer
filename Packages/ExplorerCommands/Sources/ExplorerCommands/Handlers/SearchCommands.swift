import ExplorerCore
import ExplorerModel
import Foundation

/// The basic search commands (SRCH-002, SRCH-010 … SRCH-012, SRCH-030, SRCH-066, SRCH-074,
/// SRCH-079, SRCH-080, SRCH-086, SRCH-109, SEARCH-G002, SEARCH-G004): Find…, Find in This Mac,
/// Find in “Folder”, the Search In scopes, the Advanced Options toggles, Recent Searches, Clear
/// Search History, Close Search and Search in New Tab. Each tab owns its search
/// (``SearchSession``); the search field lives in the window chrome.
final class SearchCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The scope kind of each Search In item.
    static let scopeKinds: [CommandID: SearchScopeResolver.ScopeKind] = [
        .searchScopeThisMac: .thisMac, .searchScopeCurrentFolder: .currentFolderOnly, .searchScopeAllSubfolders: .currentFolder,
        .searchScopeShared: .shared,
    ]

    /// The setting behind each Advanced Options toggle.
    static let optionToggles: [CommandID: SettingKey<Bool>] = [
        .searchIncludeFileContents: AppSettings.Keys.searchAlwaysSearchContents,
        .searchIncludeSystemFiles: AppSettings.Keys.searchIncludeSystemFiles,
        .searchIncludeZippedFolders: AppSettings.Keys.searchIncludeCompressedFiles,
    ]

    let commandIDs: [CommandID] = [
        .searchMenu, .searchFind, .searchFindInThisMac, .searchFindInCurrentFolder, .searchScopeMenu, .searchOptionsMenu, .searchAdvancedMenu,
        .searchRecentSearches, .searchClearHistory, .searchClose, .searchInNewTab,
    ] + Array(SearchCommands.scopeKinds.keys).sorted() + Array(SearchCommands.optionToggles.keys).sorted()

    /// The location a search belongs to: the tab's location, or for a search tab its scope when
    /// that is a folder-like scope, else the location the search was started from (a search
    /// re-run in This Mac still belongs to the folder it started in).
    static func baseLocation(of tab: TabModel) -> Location {
        guard case .search(let request) = tab.location else { return tab.location }
        if case .followsSetting = request.scope.searchScopeRule { return request.scope }
        if let origin = tab.history.back.last?.location {
            if case .search = origin { return request.scope }
            return origin
        }
        return request.scope
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if let key = Self.optionToggles[command] { return .toggle(app.settings[key]) }
        if let kind = Self.scopeKinds[command] {
            guard let tab = context.tab, tab.search.isActive, let scope = tab.search.scope else { return .disabled }
            if kind == .shared, !app.hasSharedVolumes { return .disabled }
            let base = Self.baseLocation(of: tab)
            guard case .followsSetting = base.searchScopeRule else { return .toggle(false, isEnabled: kind == .thisMac) }
            return .toggle(SearchScopeResolver.kind(of: scope, at: base) == kind)
        }
        switch command {
        case .searchMenu, .searchOptionsMenu, .searchAdvancedMenu:
            return .enabled
        case .searchFind, .searchFindInThisMac:
            return .enabledIf(context.window?.chrome != nil)
        case .searchFindInCurrentFolder:
            guard let tab = context.tab, context.window?.chrome != nil else { return .disabled }
            let base = Self.baseLocation(of: tab)
            let name = app.titles.info(for: base, cachedTitle: nil).baseTitle
            guard case .followsSetting = base.searchScopeRule else { return CommandState(isEnabled: false, title: .selection(.name(name))) }
            return CommandState(title: .selection(.name(name)))
        case .searchScopeMenu:
            return .enabledIf(context.tab?.search.isActive ?? false)
        case .searchRecentSearches:
            if case .string = context.payload { return .enabledIf(context.tab != nil) }
            return .enabledIf(app.settings[AppSettings.Keys.privacySaveSearchHistory])
        case .searchClearHistory:
            return .enabledIf(!app.stores.searchHistory.storedEntries.isEmpty)
        case .searchClose:
            return .enabledIf(context.tab?.search.isActive ?? false)
        case .searchInNewTab:
            guard let tab = context.tab, context.window != nil else { return .disabled }
            if case .string(let text)? = context.payload { return .enabledIf(!text.trimmingCharacters(in: .whitespaces).isEmpty) }
            return .enabledIf(!tab.search.queryText.isEmpty)
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let key = Self.optionToggles[command] {
            let isOn = !app.settings[key]
            app.set(isOn, for: key)
            // SRCH-066: toggling during a search re-runs it.
            if let tab = context.tab, tab.search.isActive {
                await tab.search.changeOptions { options in
                    switch command {
                    case .searchIncludeFileContents: options.includesFileContents = isOn
                    case .searchIncludeSystemFiles: options.includesSystemFiles = isOn
                    default: options.includesArchives = isOn
                    }
                }
            }
            return .performed
        }
        if let kind = Self.scopeKinds[command] {
            guard let tab = context.tab else { return .unavailable }
            await tab.search.changeScope(SearchScopeResolver.scope(for: kind, at: Self.baseLocation(of: tab)), remember: kind)
            return .performed
        }
        switch command {
        case .searchMenu, .searchOptionsMenu, .searchAdvancedMenu, .searchScopeMenu:
            break
        case .searchFind:
            context.window?.chrome?.focusSearchField(query: nil)
        case .searchFindInThisMac:
            await find(in: .thisMac, kind: .thisMac, context: context)
        case .searchFindInCurrentFolder:
            guard let tab = context.tab else { return .unavailable }
            await find(in: SearchScope(location: Self.baseLocation(of: tab), includesSubfolders: true), kind: .currentFolder, context: context)
        case .searchRecentSearches:
            guard case .string(let query)? = context.payload, let tab = context.tab else { break }
            await tab.search.search(query, commit: true)
        case .searchClearHistory:
            app.stores.searchHistory.removeAll()
        case .searchClose:
            guard let tab = context.tab else { return .unavailable }
            await tab.search.close()
            tab.browserView?.focusItemList()
        case .searchInNewTab:
            return await searchInNewTab(context: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Find in This Mac / Find in “Folder” (SEARCH-G004): a typed query re-runs in the scope;
    /// otherwise the scope is preset for the next search (the placeholder names it) and the
    /// search field gets the focus.
    private func find(in scope: SearchScope, kind: SearchScopeResolver.ScopeKind, context: CommandContext) async {
        guard let tab = context.tab else { return }
        if tab.search.isActive, !tab.search.queryText.isEmpty {
            await tab.search.changeScope(scope, remember: kind)
        } else {
            tab.search.presetNextScope(scope, remember: kind)
        }
        context.window?.chrome?.focusSearchField(query: nil)
    }

    /// SRCH-109: a new tab next to the current one runs the typed query with the same scope.
    private func searchInNewTab(context: CommandContext) async -> CommandResult {
        guard let tab = context.tab, let window = context.window else { return .unavailable }
        let text: String = if case .string(let typed)? = context.payload { typed } else { tab.search.queryText }
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return .unavailable }
        let scope = tab.search.scope
        let newTab = window.openTab(at: Self.baseLocation(of: tab), policy: .after(tab.id), activate: true)
        await newTab.search.search(query, scope: scope, commit: true)
        return .performed
    }
}
