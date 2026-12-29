import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The folder the View tab's Folder views section acts on (B.4.5): the frontmost browser window's
/// active tab.
public struct FolderViewTarget: Hashable, Sendable {
    /// The folder's name ("Documents").
    public var folderName: String
    /// The folder type's name ("Documents").
    public var folderTypeTitle: String
    /// The folder type template.
    public var template: FolderTemplates.TemplateID
    /// The folder's effective preset.
    public var preset: ViewSettings.Preset

    /// "Current folder: Documents (Documents)".
    public var line: String { loc("settings.folderViews.target \(folderName) \(folderTypeTitle)") }
}

// MARK: - View tab: Folder views (VIEW-074, VIEW-075, B.4.5)

extension SettingsModel {
    /// The folder Apply to Folders and Reset Folders act on; `nil` without a browser window and
    /// for Home, Gallery and libraries.
    public var folderViewTarget: FolderViewTarget? {
        guard let tab = (app.keyWindow ?? app.windows.first)?.activeTab else { return nil }
        if case .library = tab.location { return nil }
        let resolved = tab.resolvedView
        guard !resolved.isFixedPage, resolved.resolution != nil else { return nil }
        let settings = resolved.settings
        return FolderViewTarget(folderName: tab.titleInfo.baseTitle, folderTypeTitle: settings.folderType.title,
                                template: settings.template, preset: settings.preset)
    }

    /// Apply to Folders: the current folder's view becomes the default of its type (undoable once).
    public func applyToFolders() async {
        guard let target = folderViewTarget else { return }
        let hasPinned = app.stores.viewSettings.hasPinnedEntries(of: target.template)
        let content = AlertContent(message: loc("settings.folderViews.applyQuestion"),
                                   informativeText: hasPinned ? loc("settings.folderViews.pinnedKeep") : nil,
                                   buttons: [DialogButtonSpec(id: "apply", title: loc("settings.folderViews.applyButton"), role: .default),
                                             DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
        guard await environment.presentAlert(content).buttonID == "apply" else { return }
        let snapshot = app.stores.viewSettings.applyToFolders(of: target.template, preset: target.preset)
        registerViewSettingsUndo(snapshot, actionName: loc("settings.folderViews.apply"))
    }

    /// Reset Folders: every folder of the type returns to the built-in template (undoable once).
    public func resetFolders() async {
        guard let target = folderViewTarget else { return }
        let content = AlertContent(message: loc("settings.folderViews.resetQuestion"), style: .warning,
                                   buttons: [DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .default),
                                             DialogButtonSpec(id: "reset", title: loc("settings.folderViews.reset"), role: .destructive)],
                                   escapeResultID: "cancel")
        guard await environment.presentAlert(content).buttonID == "reset" else { return }
        let snapshot = app.stores.viewSettings.resetFolders(of: target.template)
        registerViewSettingsUndo(snapshot, actionName: loc("settings.folderViews.reset"))
    }

    private func registerViewSettingsUndo(_ snapshot: ViewSettingsResolver.Records.Snapshot, actionName: String) {
        registerUndoStep(actionName) { model in model.app.stores.viewSettings.restore(snapshot) }
    }
}

// MARK: - Search tab (SRCH-071, SEARCH-G006, SRCH-100 … SRCH-106)

extension SettingsModel {
    /// Whether [Use Finder's Setting] is enabled: Finder's scope is known, differs and the key is
    /// not managed.
    public var canAdoptFinderSearchScope: Bool {
        let key = AppSettings.Keys.searchDefaultScope.name
        guard !managedKeys.contains(key), let finder = environment.system.finderSearchScope else { return false }
        return finder != settings[AppSettings.Keys.searchDefaultScope]
    }

    /// The help of the chosen scope under the pop-up: "Use the Previous Search Scope" explains
    /// what it remembers (SEARCH-G002); the other choices need none.
    public var defaultSearchScopeValueHelp: String? {
        settings[AppSettings.Keys.searchDefaultScope] == .previous ? loc("setting.search.defaultScope.value.previous.help") : nil
    }

    /// The footnote of the scope pop-up (SEARCH-G001).
    public var defaultSearchScopeFootnote: String? { SettingsStrings.help(for: AppSettings.Keys.searchDefaultScope.name) }

    /// [Use Finder's Setting].
    public func adoptFinderSearchScope() {
        guard canAdoptFinderSearchScope, let finder = environment.system.finderSearchScope else { return }
        set(finder, for: AppSettings.Keys.searchDefaultScope)
    }

    /// The placeholder of the search terms in `search.webSearchURL`.
    static let searchTermsPlaceholder = "%@"

    /// Validates and stores the Internet search URL template; returns the problem, if any.
    @discardableResult
    public func setWebSearchURL(_ text: String) -> String? {
        let key = AppSettings.Keys.searchWebSearchURL.name
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let descriptor = AppSettings.descriptor(forKey: key), descriptor.validate(.string(trimmed)).usableValue != nil else {
            let placeholder = Self.searchTermsPlaceholder
            let problem = loc("settings.webSearchURL.invalid \(placeholder)")
            setError(problem, for: key)
            return problem
        }
        setError(nil, for: key)
        write(.string(trimmed), forKey: key)
        return nil
    }

    /// Whether a content extractor is searched (`search.contentTypes`).
    public func isContentTypeEnabled(_ extractor: AppSettings.ContentExtractor) -> Bool {
        settings[AppSettings.Keys.searchContentTypes].contains(extractor)
    }

    /// Adds or removes a content extractor (the list keeps the catalog order).
    public func setContentType(_ extractor: AppSettings.ContentExtractor, enabled: Bool) {
        var selected = Set(settings[AppSettings.Keys.searchContentTypes])
        if enabled { selected.insert(extractor) } else { selected.remove(extractor) }
        set(AppSettings.ContentExtractor.allCases.filter(selected.contains), for: AppSettings.Keys.searchContentTypes)
    }

    /// Rebuild Spotlight Index for Volume… with the SRCH-103 confirmation.
    public func rebuildIndex(of volume: SettingsIndexVolume) async {
        let confirmation = IndexStatusService.rebuildConfirmation(volumeName: volume.name)
        let content = AlertContent(message: confirmation.title, informativeText: confirmation.message, style: .warning,
                                   buttons: [DialogButtonSpec(id: "rebuild", title: confirmation.confirmTitle, role: .default),
                                             DialogButtonSpec(id: "cancel", title: confirmation.cancelTitle, role: .cancel)])
        guard await environment.presentAlert(content).buttonID == "rebuild" else { return }
        let row = "index.\(volume.id)"
        markBusy(row, true)
        defer { markBusy(row, false) }
        do throws(ExplorerError) {
            try await environment.system.rebuildIndex(of: volume.mountPoint)
            setError(nil, for: row)
        } catch {
            if error.kind != .cancelled { setError(error.message, for: row) }
        }
        refreshIndexVolumes()
    }

    // MARK: Turn On Indexing (SRCH-102)

    /// The context of Turn On Indexing for This Volume… of a row of the Index table.
    private func turnOnIndexingContext(_ volume: SettingsIndexVolume) -> CommandContext {
        commandContext(payload: .url(volume.mountPoint))
    }

    /// The state of "Turn On Indexing for This Volume…" for a row of the Index table: the
    /// handler's (`search.changeIndexedLocations` with the volume as `.url` payload), hidden for
    /// volumes Spotlight already indexes and for network shares.
    public func turnOnIndexingState(for volume: SettingsIndexVolume) -> CommandState {
        guard volume.isLocal, volume.status == nil || volume.status == .disabled else { return .hidden }
        return app.dispatcher.state(of: .searchChangeIndexedLocations, in: turnOnIndexingContext(volume))
    }

    /// The title the handler gives the command ("Turn On Indexing for This Volume…").
    public func turnOnIndexingTitle(for volume: SettingsIndexVolume) -> String {
        let context = turnOnIndexingContext(volume)
        return app.dispatcher.title(of: .searchChangeIndexedLocations, state: turnOnIndexingState(for: volume), context: context)
    }

    /// Turn On Indexing for This Volume…: the handler asks, then runs `mdutil -i on` with
    /// administrator rights; the table reads the states again afterwards.
    public func turnOnIndexing(for volume: SettingsIndexVolume) async {
        guard turnOnIndexingState(for: volume).isEnabled else { return }
        let row = "index.\(volume.id)"
        markBusy(row, true)
        defer { markBusy(row, false) }
        let result = await perform(.searchChangeIndexedLocations, payload: .url(volume.mountPoint))
        if let message = DialogFeedback.message(for: result) { setError(message, for: row) } else { setError(nil, for: row) }
        refreshIndexVolumes()
    }

    // MARK: Bookmark lists

    /// The paths of a bookmark list (`search.nameIndex.locations`, `integrations.git.repositories`,
    /// `navigation.gallery.collection`).
    public func bookmarks(forKey key: String) -> [StoredBookmark] {
        guard let values = value(forKey: key)?.arrayValue else { return [] }
        return values.compactMap(StoredBookmark.init(settingValue:))
    }

    /// One row of a folder list: a stored bookmark, or (Search ▸ Locations) a location the name
    /// index added by itself (SRCH-104).
    public struct ListEntry: Hashable, Identifiable {
        /// What the row stands for.
        public enum Kind: Hashable {
            /// The bookmark at this position of the setting.
            case bookmark(Int)
            /// An automatic name-index location.
            case automatic(URL)
        }

        /// The row's identity (selection).
        public var id: String
        /// The path shown ("~/Projects").
        public var title: String
        /// "Added automatically" / „Automatisch hinzugefügt“ for automatic locations.
        public var detail: String?
        /// What the row stands for.
        public var kind: Kind
    }

    /// The rows of a folder list: the stored bookmarks, then for `search.nameIndex.locations` the
    /// automatic locations with their label (SRCH-104).
    public func listEntries(forKey key: String) -> [ListEntry] {
        var entries = bookmarks(forKey: key).enumerated().map { index, bookmark in
            ListEntry(id: "bookmark.\(index)", title: displayPath(of: bookmark), detail: nil, kind: .bookmark(index))
        }
        if key == AppSettings.Keys.searchNameIndexLocations.name {
            let home = app.homeDirectory.dialogPath
            for location in automaticNameIndexLocations {
                let path = location.url.dialogPath
                let title = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
                entries.append(ListEntry(id: "automatic.\(path)", title: title, detail: location.automaticLabel, kind: .automatic(location.url)))
            }
        }
        return entries
    }

    /// − of a folder list: removes the selected bookmarks from the setting and the selected
    /// automatic locations from the name index (never added automatically again, SRCH-104).
    public func removeListEntries(_ ids: Set<String>, fromKey key: String) async {
        let selected = listEntries(forKey: key).filter { ids.contains($0.id) }
        let offsets = IndexSet(selected.compactMap { if case .bookmark(let index) = $0.kind { index } else { nil } })
        if !offsets.isEmpty { removeBookmarks(at: offsets, fromKey: key) }
        let automatic = selected.compactMap { if case .automatic(let url) = $0.kind { url } else { nil } }
        for url in automatic { await app.nameIndex?.removeAutomaticLocation(url) }
        if !automatic.isEmpty { refreshNameIndexLocations() }
    }

    /// Reads the automatic name-index locations again (SRCH-104).
    public func refreshNameIndexLocations() {
        automaticNameIndexLocations = (app.nameIndex?.locations() ?? []).filter(\.isAutomatic)
            .sorted { $0.url.dialogPath.localizedStandardCompare($1.url.dialogPath) == .orderedAscending }
    }

    /// Adds folders chosen in the open panel to a bookmark list (duplicates are skipped).
    public func addFolders(toKey key: String) async {
        let folders = await environment.panels.chooseFolders(allowsMultiple: true, prompt: loc("settings.list.add"))
        guard !folders.isEmpty else { return }
        let resolver = app.bookmarks
        let added = await Task.detached { folders.map { resolver.bookmark(for: $0) } }.value
        var list = bookmarks(forKey: key)
        let home = app.homeDirectory
        for bookmark in added where !list.contains(where: { $0.expandedPath(homeDirectory: home) == bookmark.expandedPath(homeDirectory: home) }) {
            list.append(bookmark)
        }
        write(.array(list.map(\.settingValue)), forKey: key)
    }

    /// Removes entries from a bookmark list.
    public func removeBookmarks(at offsets: IndexSet, fromKey key: String) {
        var list = bookmarks(forKey: key)
        for index in offsets.sorted(by: >) where list.indices.contains(index) { list.remove(at: index) }
        write(.array(list.map(\.settingValue)), forKey: key)
    }

    /// The display path of a bookmark ("~" expanded, home abbreviated).
    public func displayPath(of bookmark: StoredBookmark) -> String {
        let path = bookmark.expandedPath(homeDirectory: app.homeDirectory)
        let home = app.homeDirectory.dialogPath
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

// MARK: - Privacy and Navigation tabs

extension SettingsModel {
    /// [Clear MacExplorer History…] (`tools.clearHistory`, confirmation per D-10; ⌥-click skips
    /// it where the handler supports it).
    public func clearHistory(optionHeld: Bool) async {
        await perform(.toolsClearHistory, modifiers: optionHeld ? [.option] : [])
    }

    /// The sections of the navigation pane in their order (`navigation.pane.sectionOrder`).
    public var navigationSections: [NavigationSection] { NavigationSectionOrder(stored: settings.navigation.paneSectionOrder).sections }

    /// Moves a section of the navigation pane up (`-1`) or down (`+1`).
    public func moveNavigationSection(_ section: NavigationSection, by offset: Int) {
        let sections = navigationSections
        guard let index = sections.firstIndex(of: section), sections.indices.contains(index + offset),
              let order = NavigationSectionOrder(stored: settings.navigation.paneSectionOrder)
                  .moving(section, toGap: offset > 0 ? index + offset + 1 : index + offset, among: sections) else { return }
        set(order.names, for: AppSettings.Keys.navigationPaneSectionOrder)
    }

    /// The Home sections in their order (`navigation.home.sections`).
    public var homeSections: [AppSettings.HomeSection] { settings[AppSettings.Keys.navigationHomeSections] }

    /// Shows or hides a Home section.
    public func setHomeSection(_ id: AppSettings.HomeSectionID, visible: Bool) {
        var sections = homeSections
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
        sections[index].visible = visible
        set(sections, for: AppSettings.Keys.navigationHomeSections)
    }

    /// Moves a Home section up (`-1`) or down (`+1`).
    public func moveHomeSection(_ id: AppSettings.HomeSectionID, by offset: Int) {
        var sections = homeSections
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard sections.indices.contains(target) else { return }
        sections.swapAt(index, target)
        set(sections, for: AppSettings.Keys.navigationHomeSections)
    }

    /// The title of a Home section.
    public static func homeSectionTitle(_ id: AppSettings.HomeSectionID) -> String {
        SettingsStrings.valueTitle(key: AppSettings.Keys.navigationHomeSections.name, value: id.rawValue)
    }
}

// MARK: - Files tab (DEV-101, DEV-102, CMD-194)

/// One volume of Settings ▸ Files ▸ Delete and Trash (DEV-101).
public struct TrashVolumeRow: Hashable, Sendable, Identifiable {
    /// The volume UUID (`files.trash.removeImmediately` key), `nil` for volumes without one.
    public var uuid: String?
    /// The volume name.
    public var name: String
    /// "123 GB available".
    public var spaceAvailable: String?
    /// Whether items are removed immediately.
    public var removesImmediately: Bool
    /// "(default for removable drives)" when the removable-drive setting decides.
    public var note: String?
    /// Whether the per-volume switch can be changed (the volume has a UUID and a Trash).
    public var isEditable: Bool

    public var id: String { uuid ?? name }
}

/// One cloud of Settings ▸ Files ▸ Cloud (DEV-210).
public struct CloudSpaceSetting: Hashable, Sendable, Identifiable {
    /// The cloud ("OneDrive-Personal", the key of `files.cloud.freeAfterUpload`).
    public var id: String
    /// "OneDrive – Personal".
    public var name: String
    /// When uploaded files are freed.
    public var policy: AppSettings.CloudFreePolicy
    /// Why MacExplorer does not free anything there at the moment.
    public var problem: String?
}

extension SettingsModel {
    /// The clouds of this Mac with their setting (DEV-210).
    public var cloudSpaceClouds: [CloudSpaceSetting] {
        app.cloudRoots.compactMap { root in
            guard let id = app.cloudIdentifier(of: root.path) else { return nil }
            let problem = app.cloudSpace.problems[id].map { CloudSpaceCenter.explanation(of: $0, cloudName: root.name) }
            return CloudSpaceSetting(id: id, name: root.name, policy: settings.files.cloudFreePolicy(for: id), problem: problem)
        }
    }

    /// Sets when uploaded files of a cloud are freed.
    public func setCloudFreePolicy(_ policy: AppSettings.CloudFreePolicy, cloudID: String) {
        let key = AppSettings.Keys.filesCloudFreeAfterUpload.name
        var map = value(forKey: key)?.objectValue ?? [:]
        map[cloudID] = policy.settingValue
        write(.object(map), forKey: key)
    }

    /// Asks a cloud again that did not free space.
    public func tryAgainToFreeSpace(cloudID: String) { app.cloudSpace.tryAgain(cloudID) }

    /// The title of a choice.
    static func title(of policy: AppSettings.CloudFreePolicy) -> String {
        switch policy {
        case .never: loc("settings.cloudSpace.never")
        case .afterUpload: loc("settings.cloudSpace.afterUpload")
        case .afterOneDay: loc("settings.cloudSpace.afterOneDay")
        case .afterSevenDays: loc("settings.cloudSpace.afterSevenDays")
        }
    }

    /// The connected volumes with their space available and effective Trash policy.
    public var trashVolumes: [TrashVolumeRow] {
        let formatter = DialogFormatter(settings: settings)
        return app.volumes.volumes.filter { !$0.isNetworkVolume || $0.supportsTrash }.map { volume in
            let mode = TrashPolicy.effectiveMode(volumeUUID: volume.uuid, isRemovable: volume.isRemovable || volume.isEjectable,
                                                 hasTrash: volume.supportsTrash, settings: settings)
            let immediately: Bool
            var note: String?
            switch mode {
            case .moveToTrash: immediately = false
            case .deleteImmediately(let reason):
                immediately = true
                if reason == .removableDrive { note = loc("settings.trash.removableDefault") }
            case .askToDeleteImmediately:
                immediately = true
                note = loc("settings.trash.noTrash")
            }
            let available = volume.capacity.map { loc("settings.trash.available \(formatter.size($0.free))") }
            return TrashVolumeRow(uuid: volume.uuid, name: volume.name, spaceAvailable: available, removesImmediately: immediately, note: note,
                                  isEditable: volume.uuid != nil && volume.supportsTrash)
        }
    }

    /// Switches "Don't move items to the Trash" for a volume.
    public func setRemovesImmediately(_ value: Bool, volumeUUID: String) {
        let key = AppSettings.Keys.filesTrashRemoveImmediately.name
        var map = self.value(forKey: key)?.objectValue ?? [:]
        map[volumeUUID] = .bool(value)
        write(.object(map), forKey: key)
    }

    /// The Trash size limit (`nil` = no limit).
    public var trashSizeLimit: Int? { settings[AppSettings.Keys.filesTrashMaxSizeGB] }

    /// Sets or clears the Trash size limit.
    public func setTrashSizeLimit(_ gigabytes: Int?) {
        write(gigabytes.map { .int($0) } ?? .null, forKey: AppSettings.Keys.filesTrashMaxSizeGB.name)
    }

    /// "Remove items from the Trash after 30 days: On (set in Finder)" (DEV-102).
    public var trashAutomaticRemovalLine: String {
        removesOldTrashItems ? loc("settings.trash.autoRemoval.on") : loc("settings.trash.autoRemoval.off")
    }

    /// The commands that can be hidden from context menus, in menu order (CMD-194): every
    /// command of the file and folder menus except the core verbs.
    public static let hideableContextMenuCommands: [CommandID] = {
        let core: Set<CommandID> = [.fileOpen, .editCut, .editCopy, .editPaste, .fileRename, .fileMoveToTrash, .fileProperties, .shareShare]
        var seen = Set<CommandID>()
        var result: [CommandID] = []
        for kind in [ContextMenuLayout.TargetKind.file, .folder, .folderBackground] {
            for command in MenuLayout.commandIDs(in: ContextMenuLayout.elements(for: kind)) where !core.contains(command) {
                guard seen.insert(command).inserted, CommandCatalog.descriptor(for: command)?.isProvided == true else { continue }
                result.append(command)
            }
        }
        return result
    }()

    /// Whether a command is hidden from context menus.
    public func isContextMenuCommandHidden(_ command: CommandID) -> Bool {
        settings[AppSettings.Keys.filesContextMenuHiddenCommands].contains(command)
    }

    /// Hides or shows a command in context menus.
    public func setContextMenuCommand(_ command: CommandID, hidden: Bool) {
        var list = settings[AppSettings.Keys.filesContextMenuHiddenCommands].filter { $0 != command }
        if hidden { list.append(command) }
        set(list, for: AppSettings.Keys.filesContextMenuHiddenCommands)
    }

    /// The preview of a file's context menu with the current options (CMD-194): one line per
    /// item, submenus indented, separators as `nil`.
    public var contextMenuPreview: [ContextMenuPreviewLine] {
        let resolved = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: .file), options: ContextMenuLayout.Options(settings: settings))
        var lines: [ContextMenuPreviewLine] = []
        if !resolved.iconRow.isEmpty {
            lines.append(ContextMenuPreviewLine(title: resolved.iconRow.map(CommandCatalog.title(of:)).joined(separator: " · "), level: 0, isIconRow: true))
        }
        Self.appendPreview(resolved.elements, level: 0, to: &lines)
        return lines
    }

    private static func appendPreview(_ elements: [MenuLayout.Element], level: Int, to lines: inout [ContextMenuPreviewLine]) {
        for element in elements {
            switch element {
            case .item(let item):
                let descriptor = CommandCatalog.descriptor(for: item.command)
                let title = item.title.flatMap { descriptor?.title(for: $0) } ?? CommandCatalog.title(of: item.command)
                let hasChildren = item.presentation == .submenu && !item.children.isEmpty
                lines.append(ContextMenuPreviewLine(title: title, level: level, hasSubmenu: hasChildren || item.presentation == .submenu,
                                                    isDefault: item.isDefault))
                if hasChildren, level == 0 { appendPreview(item.children, level: level + 1, to: &lines) }
            case .separator:
                if lines.last?.isSeparator == false { lines.append(ContextMenuPreviewLine(title: "", level: level, isSeparator: true)) }
            default:
                continue
            }
        }
    }
}

/// One line of the context menu preview.
public struct ContextMenuPreviewLine: Hashable, Sendable {
    /// The title.
    public var title: String
    /// The submenu depth.
    public var level: Int
    /// Whether the item opens a submenu.
    public var hasSubmenu = false
    /// Whether it is the bold default verb.
    public var isDefault = false
    /// Whether the line is a separator.
    public var isSeparator = false
    /// Whether the line is the icon row.
    public var isIconRow = false
}

// MARK: - Accessibility tab (A11Y-G080, A11Y-G140)

extension SettingsModel {
    /// The text size steps of D-66 (85–225 %).
    public static let textSizeSteps: [Double] = [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25]

    /// The custom text size factor (`nil` = follow the system).
    public var customTextSize: Double? { settings[AppSettings.Keys.accessibilityTextSize] }

    /// The custom text size as shown and spoken beside its slider ("225 %"; `nil` = follow the
    /// system). Not clamped to 100 % like progress percentages (A11Y-G081).
    public var customTextSizeText: String? {
        customTextSize.map { DialogFormatter(settings: settings).scalePercent($0) }
    }

    /// Follow system (`nil`) or a custom factor, snapped to the D-66 steps.
    public func setCustomTextSize(_ factor: Double?) {
        guard let factor else {
            write(.null, forKey: AppSettings.Keys.accessibilityTextSize.name)
            return
        }
        let snapped = Self.textSizeSteps.min { abs($0 - factor) < abs($1 - factor) } ?? 1
        write(.double(snapped), forKey: AppSettings.Keys.accessibilityTextSize.name)
    }

    /// The factor the live preview shows: the custom size, else the app's effective scale
    /// (the system per-app text size).
    public var previewTextScale: Double {
        TextScale.clamped(customTextSize ?? textScaling?.factor ?? 1)
    }

    /// The example item of the live preview: "Quarterly Report.pdf", "PDF document", "2.10 MB".
    public var textSizePreviewParts: (name: String, kind: String, size: String) {
        (loc("settings.textSize.preview.name"), loc("settings.textSize.preview.kind"),
         DialogFormatter(settings: settings).size(Self.textSizePreviewBytes))
    }

    /// The size of the preview's example item.
    public static let textSizePreviewBytes: Int64 = 2_202_010

    /// The spoken form of the preview ("Preview: Quarterly Report.pdf, PDF document, 2.10 MB").
    public var textSizePreviewLabel: String {
        let parts = textSizePreviewParts
        return loc("settings.textSize.preview.label \(parts.name) \(parts.kind) \(parts.size)")
    }
}

// MARK: - Integrations tab (DEV-128, DEV-150, DEV-205, DEV-170, DEV-123, DEV-137)

/// An application choice of the Integrations tab.
public struct ApplicationChoice: Hashable, Sendable, Identifiable {
    /// The bundle identifier.
    public var bundleIdentifier: String
    /// The app's name.
    public var name: String
    /// The app's bundle, when installed.
    public var url: URL?

    public var id: String { bundleIdentifier }
}

extension SettingsModel {
    /// Well-known apps offered before Other… (only the installed ones are listed).
    public static let knownApplications: [String: [String]] = [
        AppSettings.Keys.integrationsTerminalApp.name: [
            "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
            "org.alacritty",
        ],
        AppSettings.Keys.integrationsDiffTool.name: [
            "com.apple.FileMerge", "app.kaleidoscope.v5", "com.kaleidoscopeapp.v3", "com.scootersoftware.BeyondCompare", "com.barebones.bbedit",
            "com.microsoft.VSCode",
        ],
        AppSettings.Keys.integrationsSecurityScannerApp.name: [],
    ]

    /// Whether an application key may be empty ("None").
    public static func applicationKeyAllowsNone(_ key: String) -> Bool { key != AppSettings.Keys.integrationsTerminalApp.name }

    /// The installed choices of an application key plus the current one.
    public func applicationChoices(forKey key: String) async -> [ApplicationChoice] {
        var identifiers = Self.knownApplications[key] ?? []
        if let current = string(key), !identifiers.contains(current) { identifiers.append(current) }
        var result: [ApplicationChoice] = []
        for identifier in identifiers {
            if let info = await environment.system.application(bundleIdentifier: identifier) {
                result.append(ApplicationChoice(bundleIdentifier: identifier, name: info.name, url: info.url))
            } else if identifier == string(key) {
                result.append(ApplicationChoice(bundleIdentifier: identifier, name: identifier, url: nil))
            }
        }
        return result
    }

    /// Stores an application choice (`nil` = None).
    public func setApplication(_ bundleIdentifier: String?, forKey key: String) {
        write(bundleIdentifier.map(SettingValue.string) ?? .null, forKey: key)
    }

    /// Other… / Choose App…: an app chosen in the open panel.
    public func chooseOtherApplication(forKey key: String) async {
        guard let url = await environment.panels.chooseApplication() else { return }
        let identifier = await Task.detached { Bundle(url: url)?.bundleIdentifier }.value // lint:allow reads the chosen app's Info.plist off the main actor
        guard let identifier else {
            setError(loc("settings.application.noIdentifier"), for: key)
            return
        }
        setError(nil, for: key)
        if key == AppSettings.Keys.integrationsEditors.name { return }
        setApplication(identifier, forKey: key)
    }

    /// The types of "Edit with:" (the defaults of Appendix B plus stored ones).
    public var editorTypes: [String] {
        let stored = settings[AppSettings.Keys.integrationsEditors]
        let defaults = ["public.plain-text", "public.image", "public.movie"]
        return defaults + stored.keys.filter { !defaults.contains($0) }.sorted()
    }

    /// The editor of a type.
    public func editor(forType type: String) -> String? { settings[AppSettings.Keys.integrationsEditors][type] }

    /// Sets the editor of a type.
    public func setEditor(_ bundleIdentifier: String, forType type: String) {
        var map = settings[AppSettings.Keys.integrationsEditors]
        map[type] = bundleIdentifier
        set(map, for: AppSettings.Keys.integrationsEditors)
    }

    /// The localized name of a type ("Plain Text").
    public static func typeTitle(_ identifier: String) -> String {
        UTType(identifier)?.localizedDescription?.localizedCapitalized ?? identifier
    }

    /// The editor choices of a type: the apps that open it.
    public func editorChoices(forType type: String) async -> [ApplicationChoice] {
        guard let contentType = UTType(type) else { return [] }
        var result = await environment.system.applications(for: contentType).compactMap { info -> ApplicationChoice? in
            guard let identifier = info.bundleIdentifier else { return nil }
            return ApplicationChoice(bundleIdentifier: identifier, name: info.name, url: info.url)
        }
        if let current = editor(forType: type), !result.contains(where: { $0.bundleIdentifier == current }) {
            let info = await environment.system.application(bundleIdentifier: current)
            result.insert(ApplicationChoice(bundleIdentifier: current, name: info?.name ?? current, url: info?.url), at: 0)
        }
        return result
    }

    /// Other… for a type's editor.
    public func chooseOtherEditor(forType type: String) async {
        guard let url = await environment.panels.chooseApplication() else { return }
        guard let identifier = await Task.detached(operation: { Bundle(url: url)?.bundleIdentifier }).value else { // lint:allow reads the chosen app's Info.plist off the main actor
            setError(loc("settings.application.noIdentifier"), for: AppSettings.Keys.integrationsEditors.name)
            return
        }
        setEditor(identifier, forType: type)
    }

    /// The lines shown while Apple Intelligence is unavailable (DEV-137).
    public var appleIntelligenceExplanation: [String] {
        AIActionsCatalog.unavailableExplanation(appleIntelligence) ?? []
    }

    /// Whether an AI action can be offered on this Mac (DEV-130, DEV-137): the Vision actions
    /// always, Summarize and Ask About This File only while Apple Intelligence is available.
    public func isAIActionAvailable(_ action: AppSettings.AIActionID) -> Bool {
        !AIActionsCatalog.appleIntelligenceActions.contains(action) || appleIntelligence.isAvailable
    }

    /// Why an AI action is disabled in the list ("Turn on Apple Intelligence in System Settings
    /// to use AI actions."), `nil` while it can be offered.
    public func aiActionUnavailableNote(_ action: AppSettings.AIActionID) -> String? {
        isAIActionAvailable(action) ? nil : appleIntelligenceExplanation.first
    }

    /// Whether an AI action is offered (the check list shows the inverse of
    /// `integrations.ai.disabledActions`).
    public func isAIActionEnabled(_ action: AppSettings.AIActionID) -> Bool {
        !settings[AppSettings.Keys.integrationsAiDisabledActions].contains(action)
    }

    /// Offers or hides an AI action.
    public func setAIAction(_ action: AppSettings.AIActionID, enabled: Bool) {
        var disabled = Set(settings[AppSettings.Keys.integrationsAiDisabledActions])
        if enabled { disabled.remove(action) } else { disabled.insert(action) }
        set(AppSettings.AIActionID.allCases.filter(disabled.contains), for: AppSettings.Keys.integrationsAiDisabledActions)
    }

    /// The custom actions (CMD-195).
    public var customActions: [CustomAction] { app.stores.customActions.actions }

    /// Enables or disables a custom action.
    public func setCustomAction(_ id: UUID, enabled: Bool) {
        app.stores.customActions.setEnabled(enabled, for: id)
        revision += 1
    }
}

// MARK: - Advanced tab (§7, DEV-192, NAV-053, MAC-G074, MAC-G075)

extension SettingsModel {
    /// The one-line state of the default file manager.
    public var defaultFileManagerStateLine: String {
        guard let status = defaultFileManager else { return loc("settings.defaultFileManager.reading") }
        if status.isDefault { return loc("settings.defaultFileManager.isDefault") }
        if status.handlesRevealRequestsOnly { return loc("settings.defaultFileManager.revealOnly") }
        if status.isPartiallyDefault { return loc("settings.defaultFileManager.partial") }
        switch status.folderHandler {
        case .otherApp(let application): return loc("settings.defaultFileManager.otherApp \(application.name)")
        case .otherCopy: return loc("settings.defaultFileManager.otherCopy")
        case .finder, .thisCopy, .unknown: return loc("settings.defaultFileManager.finder")
        }
    }

    /// Whether [Make Default] is enabled: not yet the default, and this copy runs from a
    /// permanent location (MAC-G077: never from a disk image or a translocated path).
    public var canMakeDefaultFileManager: Bool {
        launchLocationIssue == nil && (defaultFileManager.map { !$0.isDefault } ?? false)
    }

    /// "MacExplorer is running from a disk image or a temporary location. Move it to the
    /// Applications folder to make it the default file manager." while [Make Default] is
    /// disabled for that reason (MAC-G077).
    public var makeDefaultUnavailableNote: String? { launchLocationIssue?.message }

    /// Whether [Restore Finder] is enabled.
    public var canRestoreFinder: Bool {
        guard let status = defaultFileManager else { return false }
        return status.isDefault || status.isPartiallyDefault
    }

    /// [Make Default] / [Restore Finder]: the sheet lists what changes and what stays with Finder
    /// (DEV-192); nothing changes without the click.
    public func changeDefaultFileManager(makeDefault: Bool) async {
        // A copy on a disk image or a translocated path changes nothing (MAC-G077); the row
        // already says why.
        if makeDefault, let note = makeDefaultUnavailableNote {
            environment.announce(note)
            return
        }
        let changes = DefaultFileViewerService.changedBehaviours.map { "• " + $0 }.joined(separator: "\n")
        let stays = DefaultFileViewerService.behavioursStayingWithFinder.map { "• " + $0 }.joined(separator: "\n")
        let content = makeDefault
            ? AlertContent(message: loc("settings.defaultFileManager.makeQuestion"),
                           informativeText: loc("settings.defaultFileManager.makeDetail \(changes) \(stays)"),
                           buttons: [DialogButtonSpec(id: "confirm", title: loc("setting.advanced.defaultFileManager.makeDefault"), role: .default),
                                     DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            : AlertContent(message: loc("settings.defaultFileManager.restoreQuestion"), informativeText: loc("settings.defaultFileManager.restoreDetail"),
                           buttons: [DialogButtonSpec(id: "confirm", title: loc("setting.advanced.defaultFileManager.restoreFinder"), role: .default),
                                     DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
        guard await environment.presentAlert(content).buttonID == "confirm" else { return }
        let row = "advanced.defaultFileManager"
        markBusy(row, true)
        defer { markBusy(row, false) }
        do throws(ExplorerError) {
            if makeDefault { try await environment.system.makeDefaultFileViewer() } else { try await environment.system.restoreFinderAsDefault() }
            setError(nil, for: row)
        } catch where makeDefault && error.kind == .protectedBySystem {
            // macOS refuses other folder handlers (macOS 26.6.2 and later), but reveal requests
            // now come to MacExplorer; the state line says so, the alert explains why.
            setError(nil, for: row)
            _ = await environment.presentAlert(AlertContent(
                message: loc("settings.defaultFileManager.revealOnly"), informativeText: loc("settings.defaultFileManager.revealOnlyDetail"),
                buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)]))
        } catch {
            // LaunchServices refuses with a generic Cocoa error ("can't be read"); say what was refused.
            // A launch location issue (disk image, temporary folder) keeps its own message.
            let refused = makeDefault && error.kind != .unsupported
            setError(refused ? loc("settings.defaultFileManager.refused") : error.message, for: row)
        }
        defaultFileManager = await environment.system.defaultFileManagerStatus()
    }

    // MARK: Columns that fill the empty space (VIEW-025)

    /// A column that fills the empty space of Details view.
    public struct ColumnFillEntry: Hashable, Identifiable {
        /// The column.
        public let key: PropertyKey
        /// The localized column title.
        public let title: String
        /// The weight (1–10).
        public let weight: Int
        /// The part of the empty space the column gets when every filling column is shown (0…1).
        public let share: Double
        public var id: PropertyKey { key }
    }

    /// The filling columns: Name first, then by title. Without any stored column Name fills.
    public var columnFillEntries: [ColumnFillEntry] {
        let weights = columnFillWeights
        let total = Double(weights.values.reduce(0, +))
        return weights.map { key, weight in
            ColumnFillEntry(key: PropertyKey(rawValue: key), title: Self.columnTitle(PropertyKey(rawValue: key)), weight: weight, share: Double(weight) / total)
        }.sorted { ($0.key == .name ? 0 : 1, $0.title, $0.key.rawValue) < ($1.key == .name ? 0 : 1, $1.title, $1.key.rawValue) }
    }

    /// The columns that can be added: the common ones of the header menu, then all others by title.
    public var addableFillColumns: (common: [(key: PropertyKey, title: String)], others: [(key: PropertyKey, title: String)]) {
        let used = Set(columnFillWeights.keys)
        let common = ([.name] + PropertyCatalog.commonHeaderColumns).filter { !used.contains($0.rawValue) }
        let others = PropertyCatalog.keys.filter { !used.contains($0.rawValue) && !common.contains($0) }
        return (common.map { ($0, Self.columnTitle($0)) },
                others.map { ($0, Self.columnTitle($0)) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending })
    }

    /// Sets the weight of a column, or with `nil` removes the column. The last column stays:
    /// turning the feature off is the switch above the list.
    public func setColumnFillWeight(_ weight: Int?, for key: PropertyKey) {
        var weights = columnFillWeights
        weights[key.rawValue] = weight.map { min(max($0, AppSettings.detailsFillWeightRange.lowerBound), AppSettings.detailsFillWeightRange.upperBound) }
        guard !weights.isEmpty else { return }
        set(weights, for: AppSettings.Keys.viewDetailsFillWeights)
    }

    private var columnFillWeights: [String: Int] {
        let stored = settings[AppSettings.Keys.viewDetailsFillWeights]
        return stored.isEmpty ? AppSettings.defaultDetailsFillWeights : stored
    }

    private static func columnTitle(_ key: PropertyKey) -> String {
        PropertyCatalog.descriptor(for: key)?.title(in: .column) ?? key.rawValue
    }

    // MARK: Drive letters (NAV-053)

    /// The drive letter assignments in letter order.
    public var driveLetters: [(letter: String, volume: String)] {
        settings[AppSettings.Keys.advancedDriveLetters].sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// The volume choices of a drive letter: the startup volume and every volume with a UUID.
    public var driveLetterVolumes: [SettingsChoice] {
        var choices = [SettingsChoice(value: .string(AppSettings.startupVolumeToken), title: loc("settings.driveLetters.startupVolume"))]
        for volume in app.volumes.volumes where !volume.isStartupVolume {
            guard let uuid = volume.uuid else { continue }
            choices.append(SettingsChoice(value: .string(uuid), title: volume.name))
        }
        return choices
    }

    /// Assigns (or with `nil` removes) a drive letter.
    public func setDriveLetter(_ letter: String, volume: String?) {
        var map = settings[AppSettings.Keys.advancedDriveLetters]
        map[letter] = volume
        set(map, for: AppSettings.Keys.advancedDriveLetters)
    }

    /// The letters not assigned yet.
    public var freeDriveLetters: [String] {
        let used = Set(settings[AppSettings.Keys.advancedDriveLetters].keys)
        return (UnicodeScalar("A").value...UnicodeScalar("Z").value).compactMap(UnicodeScalar.init).map(String.init).filter { !used.contains($0) }
    }

    // MARK: Maintenance

    /// "Uses 12.3 MB" for the thumbnail cache, `nil` when the app gave no cache.
    public var thumbnailCacheLine: String? {
        environment.system.thumbnailCacheUsage.map { loc("settings.maintenance.thumbnailUsage \(DialogFormatter(settings: settings).size($0))") }
    }

    /// [Clear Thumbnail Cache].
    public func clearThumbnailCache() async {
        await environment.system.clearThumbnailCache()
        revision += 1
        environment.announce(loc("settings.maintenance.thumbnailsCleared"))
    }
}
