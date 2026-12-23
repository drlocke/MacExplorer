import ExplorerCore
import ExplorerStores
import Foundation
import Observation

/// One use of Find Command or Folder… (PAL-001 … PAL-007): the typed text, the results and the
/// marked one.
///
/// The model keeps the command context of the moment before the panel opened, so every command
/// is offered, dimmed and run for the folder and the selection the user sees behind the panel.
/// Commands run through the ``CommandDispatcher``, which validates them again.
@Observable
public final class CommandFinderModel {
    /// The context before the panel opened.
    @ObservationIgnored public let context: CommandContext
    /// The groups of results.
    public private(set) var sections: [CommandFinderSection] = []
    /// The marked result.
    public private(set) var selectedIndex: Int?
    /// The results of all groups, in the order they are shown.
    public private(set) var results: [CommandFinderResult] = []

    /// The typed text.
    public var text: String {
        didSet {
            guard text != oldValue else { return }
            hasMovedSelection = false
            addresses = []
            update()
            loadAddresses()
        }
    }

    /// Completes typed paths (the address bar's suggestions; the panel connects it).
    @ObservationIgnored public var addressCompletions: ((String) async -> [CommandFinderAddress])? {
        didSet { loadAddresses() }
    }

    /// The most recently used entries offered while the field is empty.
    public static let recentLimit = 5
    /// The most suggestions offered while the field is empty.
    public static let suggestionLimit = 5
    /// How far Page Up and Page Down move.
    public static let pageSize = 6

    @ObservationIgnored private let finder: CommandFinder
    @ObservationIgnored private var app: AppModel { context.app }
    /// What an entry does.
    @ObservationIgnored private var actions: [CommandFinderEntry.ID: CommandFinderAction] = [:]
    /// The menu commands, for their titles and conditions.
    @ObservationIgnored private var menuCommands: [CommandFinderEntry.ID: CommandFinderCatalog.MenuCommand] = [:]
    @ObservationIgnored private var entries: [CommandFinderEntry] = []
    @ObservationIgnored private var menuEntries: [CommandFinder.Item] = []
    @ObservationIgnored private var resolvedItems: [CommandFinder.Item]
    @ObservationIgnored private var availabilities: [CommandFinderEntry.ID: CommandFinderAvailability] = [:]
    @ObservationIgnored private let menuContext: MenuLayout.Context
    @ObservationIgnored private let usage: [String: Double]
    @ObservationIgnored private let recentKeys: [String]
    @ObservationIgnored private var addresses: [CommandFinderAddress] = []
    @ObservationIgnored private var hasMovedSelection = false
    @ObservationIgnored private var addressTask: Task<Void, Never>?
    @ObservationIgnored private var loadingTask: Task<Void, Never>?

    /// A session for a context (``AppModel/makeCommandFinder(for:text:)``).
    init(finder: CommandFinder, context: CommandContext, text: String) {
        self.finder = finder
        self.context = context
        self.text = text
        menuContext = context.menuContext
        usage = context.app.stores.commandUsage.scores()
        recentKeys = context.app.stores.commandUsage.recentKeys
        resolvedItems = finder.lastResolvedItems
        collect()
        update()
        loadingTask = Task { [weak self] in await self?.load() }
    }

    /// Ends the session (the panel closed): nothing is loaded any more.
    public func end() {
        loadingTask?.cancel()
        addressTask?.cancel()
    }

    // MARK: Entries

    /// Puts the entries together; the order decides between equally good matches.
    private func collect() {
        entries.removeAll(keepingCapacity: true)
        actions.removeAll(keepingCapacity: true)
        func add(_ items: [CommandFinder.Item]) {
            for item in items where actions[item.entry.id] == nil {
                actions[item.entry.id] = item.action
                entries.append(item.entry)
            }
        }
        for command in finder.commands.commands {
            menuCommands[command.entry.id] = command
            add([CommandFinder.Item(entry: command.entry, action: .command(command.command, payload: nil))])
        }
        add(menuEntries)
        add(finder.immediateItems(in: context))
        add(resolvedItems)
        add(finder.settingItems())
    }

    /// Loads what the models have to look up: pins, recent folders, favorites and saved searches,
    /// and the items of the menus that are filled when they open.
    private func load() async {
        let resolved = await finder.resolveItems()
        guard !Task.isCancelled else { return }
        resolvedItems = resolved
        refresh()
        guard let menuItems = finder.menuItems else { return }
        var items: [CommandFinder.Item] = []
        for list in finder.commands.lists where list.conditions.allSatisfy(menuContext.evaluate) {
            for item in await menuItems(list, context) {
                guard let descriptor = CommandCatalog.descriptor(for: item.command), let payload = item.payload else { continue }
                let titles = CommandFinderCatalog.titles(of: item.title, prefix: list.prefix)
                let entry = CommandFinderEntry(id: .init(.command, item.command.rawValue + "|" + payload.finderKey),
                                               title: CommandFinderCatalog.title(item.title, prefix: list.prefix), detail: list.path,
                                               icon: item.icon ?? .symbol(descriptor.symbolName), otherTitles: titles)
                items.append(CommandFinder.Item(entry: entry, action: .command(item.command, payload: payload)))
            }
            guard !Task.isCancelled else { return }
        }
        menuEntries = items
        refresh()
    }

    private func refresh() {
        collect()
        update()
    }

    private func loadAddresses() {
        addressTask?.cancel()
        let query = CommandFinderQuery(text)
        guard query.addressForm != .none, let addressCompletions else { return }
        addressTask = Task { [weak self] in
            let addresses = await addressCompletions(query.text)
            guard !Task.isCancelled, let self else { return }
            self.addresses = addresses
            self.update()
        }
    }

    // MARK: Results

    private func update() {
        let query = CommandFinderQuery(text)
        var sections: [CommandFinderSection]
        if query.isEmpty {
            sections = emptySections()
        } else if query.addressForm == .certain {
            sections = [addressSection(query)]
        } else {
            sections = CommandFinderRanking.sections(for: query, entries: entries, usage: { [usage] in usage[$0.description] ?? 0 }, availability: availability(of:))
        }
        if query.addressForm == .possible { sections.append(addressSection(query)) }
        if !query.isEmpty, query.addressForm != .certain, context.tab != nil { sections.append(searchSection(query)) }
        let marked = hasMovedSelection ? selectedResult?.id : nil
        self.sections = sections
        results = sections.flatMap(\.results)
        selectedIndex = marked.flatMap { id in results.firstIndex { $0.id == id } } ?? results.firstIndex(where: \.isAvailable) ?? (results.isEmpty ? nil : 0)
    }

    /// The empty field: what was used last, then what fits the selection.
    private func emptySections() -> [CommandFinderSection] {
        let byID = Dictionary(entries.map { ($0.id, $0) }) { first, _ in first }
        func results(_ ids: [CommandFinderEntry.ID], limit: Int, excluding shown: Set<CommandFinderEntry.ID> = []) -> [CommandFinderResult] {
            var results: [CommandFinderResult] = []
            for id in ids where !shown.contains(id) {
                guard results.count < limit else { break }
                guard let entry = byID[id] else { continue }
                let availability = availability(of: entry)
                if !availability.isHidden, availability.isAvailable { results.append(CommandFinderResult(entry: entry, availability: availability)) }
            }
            return results
        }
        let recent = results(recentKeys.compactMap { CommandFinderEntry.ID($0) }, limit: Self.recentLimit)
        let commands = context.items.isEmpty ? CommandFinderCatalog.folderSuggestions : CommandFinderCatalog.selectionSuggestions
        let suggestions = results(commands.map { .init(.command, $0.rawValue) }, limit: Self.suggestionLimit, excluding: Set(recent.map(\.id)))
        return [CommandFinderSection(.recent, results: recent), CommandFinderSection(.suggestions, results: suggestions)].filter { !$0.results.isEmpty }
    }

    /// The completions of a typed path, or the path itself while there are none.
    private func addressSection(_ query: CommandFinderQuery) -> CommandFinderSection {
        let completions = addresses.isEmpty
            ? [CommandFinderAddress(title: query.text, detail: loc("commandFinder.address.go"), text: query.text, icon: .symbol("arrow.right.circle"))]
            : addresses
        var results: [CommandFinderResult] = []
        for completion in completions {
            let id = CommandFinderEntry.ID(.address, completion.text)
            guard !results.contains(where: { $0.id == id }) else { continue }
            actions[id] = .address(completion.text)
            results.append(CommandFinderResult(entry: CommandFinderEntry(id: id, title: completion.title, detail: completion.detail, icon: completion.icon)))
        }
        return CommandFinderSection(.kind(.address), results: results)
    }

    /// The last row: the text as a search in the folder.
    private func searchSection(_ query: CommandFinderQuery) -> CommandFinderSection {
        let id = CommandFinderEntry.ID(.search, "")
        actions[id] = .search(query.text)
        let entry = CommandFinderEntry(id: id, title: loc("commandFinder.search \(query.text)"), detail: context.tab?.search.baseTitle ?? "",
                                       icon: .symbol("magnifyingglass"))
        return CommandFinderSection(.kind(.search), results: [CommandFinderResult(entry: entry)])
    }

    /// Whether an entry can be chosen; commands ask their handler, once per session.
    private func availability(of entry: CommandFinderEntry) -> CommandFinderAvailability {
        guard case .command(let command, let payload)? = actions[entry.id] else { return .available }
        if let known = availabilities[entry.id] { return known }
        let availability = availability(of: entry, command: command, payload: payload)
        availabilities[entry.id] = availability
        return availability
    }

    private func availability(of entry: CommandFinderEntry, command: CommandID, payload: CommandPayload?) -> CommandFinderAvailability {
        let menuCommand = menuCommands[entry.id]
        guard menuCommand?.conditions.allSatisfy(menuContext.evaluate) ?? true else { return .hidden }
        var context = context
        context.payload = payload
        let state = app.dispatcher.state(of: command, in: context)
        guard !state.isHidden else { return .hidden }
        var title: String?
        if let menuCommand {
            title = CommandFinderCatalog.title(app.dispatcher.title(of: command, selection: menuCommand.title, state: state, context: context),
                                               prefix: menuCommand.prefix)
        }
        return CommandFinderAvailability(isAvailable: state.isEnabled, reason: state.isEnabled ? nil : state.unavailableMessage ?? state.toolTip,
                                         title: title == entry.title ? nil : title, isOn: state.isChecked)
    }

    /// The shortcut of an entry in the current key bindings.
    public func shortcut(of entry: CommandFinderEntry) -> String? {
        entry.command.flatMap { app.keyBindings.displayString(for: $0, inTrash: context.isInTrash) }
    }

    // MARK: Selection

    /// The marked result.
    public var selectedResult: CommandFinderResult? {
        selectedIndex.flatMap { results.indices.contains($0) ? results[$0] : nil }
    }

    /// Whether a result can open in a new tab (⌘↩).
    public func opensInNewTab(_ result: CommandFinderResult) -> Bool {
        actions[result.id]?.opensInNewTab ?? false
    }

    /// Marks a result.
    public func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        hasMovedSelection = true
        selectedIndex = index
    }

    /// Moves the mark, stopping at both ends.
    public func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        select(min(max((selectedIndex ?? -1) + offset, 0), results.count - 1))
    }

    /// The text Tab and → put into the field: the marked completion of a typed path, or the path of
    /// the marked folder. `nil` when there is nothing to complete.
    public var completion: String? {
        guard let result = selectedResult else { return nil }
        switch actions[result.id] {
        case .address(let completion): return completion == text ? nil : completion
        case .folder(let location):
            guard let path = location.folderURL?.modelPath else { return nil }
            return app.breadcrumbContext.presentedPath(path) + (path == "/" ? "" : "/")
        default: return nil
        }
    }

    // MARK: Running

    /// Runs a result: the panel closes first. A result that cannot be chosen does nothing.
    @discardableResult
    public func run(_ result: CommandFinderResult, inNewTab: Bool = false) async -> CommandResult {
        guard result.isAvailable, let action = actions[result.id] else { return .unavailable }
        let performed = await perform(action, inNewTab: inNewTab && action.opensInNewTab)
        if result.id.kind.isRemembered, performed == .performed || performed == .cancelled { app.stores.commandUsage.record(result.id.description) }
        return performed
    }

    private func perform(_ action: CommandFinderAction, inNewTab: Bool) async -> CommandResult {
        var context = context
        context.modifiers = inNewTab ? .command : []
        let command: CommandID
        switch action {
        case .command(let id, let payload):
            command = id
            context.payload = payload
        case .folder(let location):
            command = .goFindCommandOrFolder
            context.payload = .location(location)
        case .file(let url):
            command = .goFindCommandOrFolder
            context.payload = .url(url)
        case .tab(let id):
            command = .goFindCommandOrFolder
            context.payload = .tab(id)
        case .workspace(let id):
            guard let workspace = app.stores.workspaces.workspace(id) else { return .unavailable }
            command = .workspaceOpen
            context.clickedItem = WorkspaceItems.item(for: workspace)
        case .server(let id):
            guard let server = app.servers.list.server(id) else { return .unavailable }
            command = .serverOpen
            context.clickedItem = ServerItems.item(for: server)
        case .setting(let destination):
            guard let dialogs = app.dialogs else { return .unavailable }
            dialogs.showSettings(destination)
            return .performed
        case .address(let text):
            command = .goGoToFolder
            context.payload = .string(text)
        case .search(let text):
            command = .searchRecentSearches
            context.payload = .string(text)
        }
        return await app.dispatcher.perform(command, in: context)
    }
}

private extension CommandPayload {
    /// The payload as a part of an entry's identity.
    var finderKey: String {
        switch self {
        case .url(let url): url.modelPath
        case .property(let key): key.rawValue
        case .string(let text): text
        case .integer(let number): String(number)
        case .tag(let tag): tag.normalizedName
        case .location(let location): location.identityKey
        default: String(describing: self)
        }
    }
}

public extension AppModel {
    /// Starts a use of Find Command or Folder… for a context.
    func makeCommandFinder(for context: CommandContext, text: String = "") -> CommandFinderModel {
        CommandFinderModel(finder: commandFinder, context: context, text: text)
    }
}
