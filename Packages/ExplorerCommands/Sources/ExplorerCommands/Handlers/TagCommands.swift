import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation

/// The tag commands (MAC-G020 … MAC-G024, SEARCH-G013, SEARCH-G014, CMD-257, D-24, D-26): the
/// Tags colour row with the seven favourite tags, Tags…, Remove All Tags, Add to / Remove from
/// Favorite Tags, Rename Tag…, Tag Color ▸, Delete Tag… and Show All Items with This Color.
///
/// Tag changes on items run as ExplorerOperations `PropertyWriteJob`s (progress, one undo step,
/// errors per item); renaming, recolouring and deleting a tag rewrite every item that carries it
/// (found with the tag query of ExplorerSearch) and the registry (`TagRegistryStore`).
final class TagCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The favourite-tag toggles in slot order (slot 1 … 7).
    static let favoriteToggles: [CommandID] = [
        .fileToggleFavoriteTag1, .fileToggleFavoriteTag2, .fileToggleFavoriteTag3, .fileToggleFavoriteTag4, .fileToggleFavoriteTag5,
        .fileToggleFavoriteTag6, .fileToggleFavoriteTag7,
    ]

    var commandIDs: [CommandID] {
        [.fileTags, .fileEditTags, .fileRemoveAllTags, .tagAddToFavorites, .tagRemoveFromFavorites, .navRenameTag, .navDeleteTag,
         .navTagColor, .searchShowAllWithColor] + Self.favoriteToggles
    }

    /// The favourite tag of a slot (1 … 7) of the Tags colour row; the menus draw its colour.
    static func favoriteTag(slot: Int, in app: AppModel) -> TagRef? {
        app.stores.tags.favorites.first { $0.favoriteSlot == slot }?.tagRef
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        if let index = Self.favoriteToggles.firstIndex(of: command) {
            return favoriteToggleState(slot: index + 1, in: context)
        }
        let app = context.app
        switch command {
        case .fileTags:
            return .enabledIf(canEditTags(in: context))
        case .fileEditTags:
            return .enabledIf(canEditTags(in: context) && environment.panels != nil)
        case .fileRemoveAllTags:
            return .enabledIf(canEditTags(in: context) && context.fileItems.contains { !$0.tags.isEmpty })
        case .tagAddToFavorites, .tagRemoveFromFavorites:
            guard let tag = Self.targetTag(in: context), let entry = app.stores.tags.entry(named: tag.name) else { return .hidden }
            let isFavorite = entry.favoriteSlot != nil
            if command == .tagAddToFavorites {
                guard !isFavorite else { return .hidden }
                return .enabledIf(app.stores.tags.favorites.count < TagRegistryStore.favoriteSlots.count)
            }
            return isFavorite ? .enabled : .hidden
        case .navRenameTag:
            guard Self.targetTag(in: context) != nil else { return .disabled }
            if case .string = context.payload { return .enabled }
            return .enabledIf(app.dialogs != nil)
        case .navDeleteTag:
            return .enabledIf(Self.targetTag(in: context) != nil && app.dialogs != nil)
        case .navTagColor:
            guard let tag = Self.targetTag(in: context) else { return .disabled }
            if let raw = Self.colorIndex(in: context.payload) {
                let current = app.stores.tags.entry(named: tag.name)?.color ?? tag.color
                return .toggle(current.rawValue == raw, isEnabled: TagColor(rawValue: raw) != nil)
            }
            return .enabled
        case .searchShowAllWithColor:
            guard let tag = Self.targetTag(in: context) else { return .disabled }
            let color = app.stores.tags.entry(named: tag.name)?.color ?? tag.color
            return .enabledIf(color != .none && context.tab != nil)
        default:
            return .disabled
        }
    }

    /// Tags can be edited on real items outside archives while no rename field is editing
    /// (MAC-G024).
    private func canEditTags(in context: CommandContext) -> Bool {
        guard !context.fileItems.isEmpty, context.fileItems.count == context.items.count, context.archiveFree else { return false }
        if context.focus == .renameField || (context.tab?.rename.isEditing ?? false) { return false }
        return true
    }

    private func favoriteToggleState(slot: Int, in context: CommandContext) -> CommandState {
        guard let tag = Self.favoriteTag(slot: slot, in: context.app) else { return .hidden }
        var state = CommandState(isEnabled: canEditTags(in: context), title: .text(tag.name), tagColor: tag.color)
        let carrying = context.fileItems.filter { item in item.tags.contains { $0.reference == tag } }.count
        if carrying > 0 { state.checkState = carrying == context.fileItems.count ? .on : .mixed }
        return state
    }

    /// The tag a registry command acts on: the clicked tag row, token or tag view, else the
    /// tab's tag view.
    static func targetTag(in context: CommandContext) -> TagRef? {
        if case .tag(let tag)? = context.clickedLocation { return tag }
        if let item = context.clickedItem, case .location(.tag(let tag))? = VirtualItems.target(of: item) { return tag }
        if case .tag(let tag)? = context.tab?.location { return tag }
        return nil
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let index = Self.favoriteToggles.firstIndex(of: command) {
            guard let tag = Self.favoriteTag(slot: index + 1, in: app) else { return .unavailable }
            return await toggle(tag, in: context)
        }
        switch command {
        case .fileTags:
            return .performed
        case .fileEditTags:
            guard let panels = environment.panels else { return .unavailable }
            panels.editTags(of: context.fileItems.map(\.url), anchor: context.dialogAnchor)
        case .fileRemoveAllTags:
            let targets = context.fileItems.filter { !$0.tags.isEmpty }.map(\.url)
            guard !targets.isEmpty else { return .unavailable }
            return .submitted(await app.operations.submit(.writeProperties(targets: targets, changes: [.tags([])]), origin: context.origin(selects: false)))
        case .tagAddToFavorites:
            guard let tag = Self.targetTag(in: context) else { return .unavailable }
            if !app.stores.tags.addToFavorites(tag.name) { context.report(CommandTexts.favoriteTagsFull, error: true) }
        case .tagRemoveFromFavorites:
            guard let tag = Self.targetTag(in: context) else { return .unavailable }
            app.stores.tags.removeFromFavorites(tag.name)
        case .navRenameTag:
            return await renameTag(in: context)
        case .navDeleteTag:
            return await deleteTag(in: context)
        case .navTagColor:
            return await recolorTag(in: context)
        case .searchShowAllWithColor:
            return await showAllWithColor(in: context)
        default:
            return .unhandled
        }
        return .performed
    }

    /// A colour of the Tags row (MAC-G024): with every item tagged the tag is removed from all,
    /// otherwise it is added to the items that lack it; one undo step each.
    private func toggle(_ tag: TagRef, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let items = context.fileItems
        let carrying = items.filter { item in item.tags.contains { $0.reference == tag } }
        let finderTag = FinderTag(name: tag.name, color: tag.color)
        let intent: FileOperationIntent
        if carrying.count == items.count {
            intent = .writeProperties(targets: items.map(\.url), changes: [.removeTags([tag.name])])
        } else {
            let lacking = items.filter { item in !item.tags.contains { $0.reference == tag } }
            intent = .writeProperties(targets: lacking.map(\.url), changes: [.addTags([finderTag])])
            app.stores.tags.recordUsage(of: [tag.name])
        }
        return .submitted(await app.operations.submit(intent, origin: context.origin(selects: false)))
    }

    // MARK: Registry edits (MAC-G023, SEARCH-G014)

    /// The files of a search and the roots it crawled because Spotlight does not index them.
    struct TagQueryResult {
        var urls: [URL] = []
        var crawledRoots: [URL] = []
    }

    /// Runs `request` and collects the files of its hits (`accepts` filters them).
    static func collect(_ request: SearchRequest, settings: SearchSettings, app: AppModel,
                        accepts: (SearchHit) -> Bool = { _ in true }) async -> TagQueryResult {
        var result = TagQueryResult()
        var seen: Set<String> = []
        do {
            for try await event in app.services.search.search(request, settings: settings, locations: app.searchLocations(), query: nil) {
                switch event {
                case .added(let hits), .updated(let hits):
                    for hit in hits where hit.item.kind != .virtual && accepts(hit) && seen.insert(hit.item.url.commandPath).inserted {
                        result.urls.append(hit.item.url)
                    }
                case .finished(let summary):
                    result.crawledRoots = summary.nonIndexedRoots
                    return result
                default:
                    continue
                }
            }
        } catch {
            Log.search.error("The tag query failed: \(error.asExplorerError.message, privacy: .public)")
        }
        return result
    }

    /// The tag query over This Mac.
    static func taggedItemQuery(_ tag: TagRef, app: AppModel) async -> TagQueryResult {
        await collect(SearchRequest(query: "", scope: .tag(tag)), settings: SearchSettings(app.settings), app: app)
    }

    /// The files in `folder` and its subfolders that carry the tag, found by scanning (the index
    /// is bypassed: the folder lies on a volume Spotlight does not index).
    static func scanFolder(_ folder: URL, for tag: TagRef, app: AppModel) async -> [URL] {
        var settings = SearchSettings(app.settings)
        settings.bypassesIndex = true
        let request = SearchRequest(query: colorQuery(names: [tag.name]), scope: .folder(folder))
        return await collect(request, settings: settings, app: app) { hit in
            hit.item.tags.contains { $0.name.compare(tag.name, options: [.caseInsensitive]) == .orderedSame }
        }.urls
    }

    /// The mounted local volumes whose items a tag query did not see: Spotlight does not index
    /// them and the query did not crawl them.
    func uncoveredVolumes(crawled: [URL], app: AppModel) async -> [VolumeRecord] {
        guard let index = environment.indexStatus else { return [] }
        let crawledPaths = Set(crawled.map(\.commandPath))
        var result: [VolumeRecord] = []
        for volume in app.volumes.volumes where volume.isLocal && !volume.isNetworkVolume && volume.kind != .optical {
            guard !crawledPaths.contains(volume.mountPoint.commandPath) else { continue }
            if !(await index.status(ofVolumeAt: volume.mountPoint)).answersQueries { result.append(volume) }
        }
        return result
    }

    /// The files that carry a tag for Rename, Change Colour and Delete (MAC-G023): items on
    /// volumes Spotlight does not index are reported with "Also Scan a Folder…", which scans a
    /// chosen folder and adds what it finds. `nil` when the user cancelled.
    func taggedItemsWithCoverage(_ tag: TagRef, in context: CommandContext) async -> [URL]? {
        let app = context.app
        let query = await Self.taggedItemQuery(tag, app: app)
        var urls = query.urls
        let uncovered = await uncoveredVolumes(crawled: query.crawledRoots, app: app)
        guard !uncovered.isEmpty, let dialogs = app.dialogs else { return urls }
        let names = uncovered.map { "“" + VolumeNaming.displayName(for: $0) + "”" }.joined(separator: ", ")
        let request = AlertRequest(message: CommandTexts.tagCoverageMessage(names), informativeText: CommandTexts.tagCoverageDetail, buttons: [
            AlertButton(id: "continue", title: CommandTexts.continueButton, role: .default),
            AlertButton(id: "scan", title: CommandTexts.alsoScanFolderButton), .cancel,
        ])
        switch await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID {
        case "continue":
            return urls
        case "scan":
            let picker = FolderPickerRequest(purpose: .chooseFolder, initialFolder: uncovered.first?.mountPoint)
            guard let folder = await dialogs.chooseFolder(picker, anchor: context.dialogAnchor) else { return nil }
            let known = Set(urls.map(\.commandPath))
            urls += await Self.scanFolder(folder, for: tag, app: app).filter { !known.contains($0.commandPath) }
            return urls
        default:
            return nil
        }
    }

    /// Rename Tag…: with the new name as `.string` payload (the pane's inline editor, the tag
    /// token) the registry entry, every tagged item and the open tag views are renamed; without
    /// it the tag management of Settings ▸ Navigation opens.
    private func renameTag(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let old = Self.targetTag(in: context) else { return .unavailable }
        guard case .string(let typed)? = context.payload else {
            app.dialogs?.showSettings(tab: .navigation)
            return .performed
        }
        let newName = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != old.name else { return .cancelled }
        let color = app.stores.tags.entry(named: old.name)?.color ?? old.color
        guard let items = await taggedItemsWithCoverage(old, in: context) else { return .cancelled }
        guard app.stores.tags.rename(old.name, to: newName) else {
            context.report(CommandTexts.tagNameTaken(newName), error: true)
            return .performed
        }
        let renamed = TagRef(name: newName, color: color)
        if !items.isEmpty {
            let change = PropertyChange.renameTag(from: old.name, to: FinderTag(name: newName, color: color))
            _ = await app.operations.submit(.writeProperties(targets: items, changes: [change]), origin: context.origin(selects: false))
        }
        app.tagRenamed(from: old, to: renamed)
        return .performed
    }

    /// Delete Tag…: "Delete the tag “Red”?" with the item count; Delete Tag is destructive.
    private func deleteTag(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tag = Self.targetTag(in: context), let dialogs = app.dialogs else { return .unavailable }
        guard let items = await taggedItemsWithCoverage(tag, in: context) else { return .cancelled }
        let request = AlertRequest(message: CommandTexts.deleteTagQuestion(tag.name), informativeText: CommandTexts.deleteTagDetail(items.count),
                                   buttons: [AlertButton(id: "delete", title: CommandTexts.deleteTagButton, role: .destructive), .cancel],
                                   style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "delete" else { return .cancelled }
        if !items.isEmpty {
            _ = await app.operations.submit(.writeProperties(targets: items, changes: [.removeTags([tag.name])]), origin: context.origin(selects: false))
        }
        _ = app.stores.tags.remove(tag.name)
        return .performed
    }

    /// The colour index of a Tag Color ▸ payload: `.integer(<index>)` from the command-list
    /// entries, `.string("<index>")` from the navigation pane's menu (menu payloads are strings).
    static func colorIndex(in payload: CommandPayload?) -> Int? {
        switch payload {
        case .integer(let raw)?: raw
        case .string(let text)?: Int(text)
        default: nil
        }
    }

    /// Tag Color ▸ (payload: the colour index): the registry and every tagged item.
    private func recolorTag(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tag = Self.targetTag(in: context) else { return .unavailable }
        guard let raw = Self.colorIndex(in: context.payload), let color = TagColor(rawValue: raw) else { return .performed }
        let current = app.stores.tags.entry(named: tag.name)?.color ?? tag.color
        guard color != current else { return .performed }
        guard let items = await taggedItemsWithCoverage(tag, in: context) else { return .cancelled }
        app.stores.tags.setColor(color, for: tag.name)
        if !items.isEmpty {
            _ = await app.operations.submit(.writeProperties(targets: items, changes: [.recolorTag(name: tag.name, color: color)]),
                                            origin: context.origin(selects: false))
        }
        return .performed
    }

    /// Show All Items with This Color (SEARCH-G013): a This Mac search for every registry tag of
    /// the tag's colour.
    private func showAllWithColor(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let tag = Self.targetTag(in: context), let tab = context.tab else { return .unavailable }
        let color = app.stores.tags.entry(named: tag.name)?.color ?? tag.color
        guard color != .none else { return .unavailable }
        var names = app.stores.tags.entries.filter { $0.color == color }.map(\.name)
        if let colorName = TagMatcher.colorName(for: color), !names.contains(where: { TagMatcher.namesMatch($0, colorName) }) {
            names.append(colorName)
        }
        let query = Self.colorQuery(names: names)
        await tab.search.search(query, scope: .thisMac, commit: true)
        return .performed
    }

    /// `tags:"Red" OR tags:"Urgent"` in the UI language's keyword.
    static func colorQuery(names: [String]) -> String {
        let keyword = AQSKeywordTable.keyword(for: .tags, language: .current) ?? "tags"
        return names.map { name in
            let escaped = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return keyword + ":\"" + escaped + "\""
        }.joined(separator: " OR ")
    }
}

extension ExplorerCommandHandlers {
    /// The favourite tag of a slot (1 … 7) of the Tags colour row (MAC-G024): the menu builders
    /// draw its colour; the title comes from the command state.
    public static func favoriteTag(slot: Int, in app: AppModel) -> TagRef? {
        TagCommands.favoriteTag(slot: slot, in: app)
    }
}
