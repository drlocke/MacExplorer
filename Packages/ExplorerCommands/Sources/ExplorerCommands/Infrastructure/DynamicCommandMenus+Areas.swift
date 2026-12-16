import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerSearch
import ExplorerStores
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

// The dynamic lists of the round-2 command areas: libraries, filename encodings, Send To
// volumes and entries, Search Again In, the refinements, column filter buckets, tag colours,
// command bar label modes, Gallery collections, library arrangements, members and types,
// custom actions, Quick Actions and the window list. The system lists (Services, Continuity
// Camera, the Share services) are built by the menus themselves.

extension DynamicCommandMenus {
    /// The sources of the round-2 areas.
    static let areaSources: Set<MenuLayout.DynamicSource> = [
        .libraries, .filenameEncodings, .sendToVolumes, .sendToEntries, .searchAgainInScopes, .datePeriods, .kinds, .sizeBuckets,
        .otherProperties, .columnFilterBuckets, .tagColors, .commandBarLabelModes, .galleryCollections, .libraryArrangements, .libraryMembers,
        .libraryTypes, .customActions, .quickActions, .windowList,
    ]

    /// The entries of a round-2 source.
    func areaEntries(for source: MenuLayout.DynamicSource, parent: CommandID, in context: CommandContext) async -> [CommandMenuEntry] {
        switch source {
        case .libraries: await libraryEntries(in: context)
        case .filenameEncodings: filenameEncodingEntries(in: context)
        case .sendToVolumes: sendToVolumeEntries(in: context)
        case .sendToEntries: await sendToFolderEntries(in: context)
        case .searchAgainInScopes: searchAgainEntries(in: context)
        case .datePeriods: datePeriodEntries(in: context)
        case .kinds: kindEntries(in: context)
        case .sizeBuckets: sizeBucketEntries(in: context)
        case .otherProperties: await otherPropertyEntries(in: context)
        case .columnFilterBuckets: columnFilterEntries(parent: parent, in: context)
        case .tagColors: tagColorEntries(in: context)
        case .commandBarLabelModes: labelModeEntries(in: context)
        case .galleryCollections: galleryCollectionEntries(in: context)
        case .libraryArrangements: arrangementEntries(in: context)
        case .libraryMembers: await libraryMemberEntries(in: context)
        case .libraryTypes: libraryTypeEntries(in: context)
        case .customActions: customActionEntries(in: context)
        case .quickActions: await quickActionEntries(in: context)
        case .windowList: windowEntries(in: context)
        default: []
        }
    }

    /// An item whose check mark and enabled state come from the command's validation.
    private func validated(_ command: CommandID, title: String, payload: CommandPayload, in context: CommandContext, symbolName: String? = nil,
                           iconURL: URL? = nil, tagColorIndex: Int? = nil, toolTip: String? = nil) -> CommandMenuEntry {
        var withPayload = context
        withPayload.payload = payload
        let state = context.app.dispatcher.state(of: command, in: withPayload)
        return CommandMenuEntry(command: command, title: title, payload: payload, check: state.checkState, isEnabled: state.isEnabled,
                                toolTip: toolTip, symbolName: symbolName, iconURL: iconURL, tagColorIndex: tagColorIndex)
    }

    // MARK: Libraries (DEV-109 … DEV-112)

    /// Include in Library ▸: every library; the libraries that already include the folder are
    /// checked and disabled.
    private func libraryEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        context.app.stores.libraries.libraries.map { library in
            validated(.fileIncludeInLibrary, title: library.displayName, payload: .string(library.id.rawValue), in: context, symbolName: "books.vertical")
        }
    }

    /// Set Save Location ▸: the library's folders, the save location checked.
    private func libraryMemberEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        guard let library = LibraryCommands.library(in: context),
              let resolved = await context.app.stores.libraries.resolvedLibrary(library.id) else { return [] }
        return resolved.locations.enumerated().map { index, location in
            var entry = validated(.toolsSetSaveLocation, title: context.app.displayName(ofFolder: location.url), payload: .integer(index), in: context,
                                  iconURL: location.url, toolTip: location.url.commandPath)
            if location.status != .available { entry.isEnabled = false }
            return entry
        }
    }

    /// Optimize Library For ▸: the library types.
    private func libraryTypeEntries(in context: CommandContext) -> [CommandMenuEntry] {
        Library.OptimizeFor.allCases.map { type in
            validated(.toolsOptimizeLibraryFor, title: type.folderType.title, payload: .string(type.rawValue), in: context)
        }
    }

    /// Arrange By ▸ of a library view (DEV-110).
    private func arrangementEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard let library = LibraryCommands.library(in: context) else { return [] }
        return LibraryCommands.arrangements(for: library.optimizeFor).map { arrangement in
            validated(.viewArrangeBy, title: arrangement.title, payload: .string(arrangement.id), in: context)
        }
    }

    // MARK: Archives (DEV-089)

    /// Filename Encoding ▸: the code pages, the current one checked.
    private func filenameEncodingEntries(in context: CommandContext) -> [CommandMenuEntry] {
        ZipFormat.NameEncoding.allCases.map { encoding in
            validated(.archiveFilenameEncoding, title: encoding.localizedName, payload: .string(encoding.rawValue), in: context)
        }
    }

    // MARK: Send To (CMD-209, CMD-220, DEV-120)

    /// The mounted removable, ejectable and network volumes (not the startup volume or optical
    /// discs); read-only ones are disabled.
    private func sendToVolumeEntries(in context: CommandContext) -> [CommandMenuEntry] {
        context.app.volumes.volumes.filter { volume in
            !volume.isStartupVolume && volume.kind != .optical && (volume.isRemovable || volume.isEjectable || volume.isNetworkVolume)
        }.map { volume in
            var entry = CommandMenuEntry(command: .shareSendToVolume, title: VolumeNaming.displayName(for: volume), payload: .url(volume.mountPoint),
                                         isEnabled: volume.isWritable, iconURL: volume.mountPoint)
            if context.fileItems.isEmpty { entry.isEnabled = false }
            return entry
        }
    }

    /// The entries of the Send To folder sorted by name, aliases whose original is missing left
    /// out; with ⌥ held the seven home subfolders follow.
    private func sendToFolderEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        let folder = ShareCommands.sendToFolder(in: app)
        var items: [FileItem] = []
        do {
            for try await batch in app.services.lister.list(folder, options: ListingOptions()) { items += batch.items }
        } catch {
            items = []
        }
        let compare = NaturalCompare()
        var entries = items.filter { item in
            !item.isHidden && (item.kind == .folder || item.kind == .package || ((item.kind == .alias || item.kind == .symlink) && item.linkTarget != nil))
        }.sorted { compare.compare($0.displayName, $1.displayName) == .orderedAscending }.map { item in
            CommandMenuEntry(command: .shareSendToCustom, title: NameGenerator.split(item.displayName, isFolder: item.isFolderLike).base,
                             payload: .url(item.url), isEnabled: !context.fileItems.isEmpty, iconURL: item.url)
        }
        if context.modifiers.contains(.option) {
            for name in ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public"] {
                let url = app.homeDirectory.appending(component: name, directoryHint: .isDirectory) // posix-name: standard home folder
                entries.append(CommandMenuEntry(command: .shareSendToCustom, title: app.displayName(ofFolder: url), payload: .url(url),
                                                isEnabled: !context.fileItems.isEmpty, iconURL: url))
            }
        }
        return entries
    }

    // MARK: Search (SRCH-013, SRCH-075 … SRCH-078, D-58)

    /// Search Again In ▸: This Mac, Home, iCloud Drive, each volume, Libraries (when shown), then
    /// File Contents and Internet, then Custom….
    private func searchAgainEntries(in context: CommandContext) -> [CommandMenuEntry] {
        var entries = SearchRefineCommands.againScopes(in: context.app).map { scope in
            validated(.searchSearchAgainIn, title: scope.title, payload: .location(scope.location), in: context, symbolName: scope.symbolName)
        }
        entries.append(.separator)
        entries.append(validated(.searchSearchAgainIn, title: CommandTexts.searchAgainFileContents,
                                 payload: .string(SearchRefineCommands.AgainPayload.fileContents), in: context, symbolName: "doc.text.magnifyingglass"))
        entries.append(validated(.searchSearchAgainIn, title: CommandTexts.searchAgainInternet, payload: .string(SearchRefineCommands.AgainPayload.internet),
                                 in: context, symbolName: "globe"))
        // The user's search connectors (SRCH-094); ⌥ reveals Remove “<name>”.
        for connector in context.app.stores.searchConnectors.connectors {
            var entry = validated(.searchSearchAgainIn, title: connector.shortName, payload: .string(SearchRefineCommands.AgainPayload.connector(connector.id)),
                                  in: context, symbolName: "magnifyingglass.circle", toolTip: connector.description.isEmpty ? nil : connector.description)
            entry.alternate = CommandMenuEntry.Alternate(title: connector.removeTitle, command: .searchSearchAgainIn,
                                                         payload: .string(SearchRefineCommands.AgainPayload.removeConnector(connector.id)))
            entries.append(entry)
        }
        entries.append(.separator)
        entries.append(validated(.searchSearchAgainIn, title: CommandCatalog.title(of: .searchScopeCustom), payload: .string(SearchRefineCommands.AgainPayload.custom),
                                 in: context))
        return entries
    }

    /// Date Modified ▸ (SRCH-075): Today … Last Year, then Custom Range….
    private func datePeriodEntries(in context: CommandContext) -> [CommandMenuEntry] {
        var entries = AQSQueryEditor.dateModifiedChoices.enumerated().map { index, period in
            validated(.searchDateModified, title: AQSQueryEditor.title(for: period), payload: .integer(index), in: context)
        }
        entries.append(.separator)
        entries.append(validated(.searchDateModified, title: CommandTexts.customDateRange, payload: .integer(SearchRefineCommands.customRangePayload),
                                 in: context))
        return entries
    }

    /// Kind ▸ (SRCH-076): the Windows kinds with their symbols.
    private func kindEntries(in context: CommandContext) -> [CommandMenuEntry] {
        AQSQueryEditor.kindChoices.map { kind in
            validated(.searchKind, title: kind.localizedTitle, payload: .string(kind.rawValue), in: context, symbolName: kind.symbolName)
        }
    }

    /// Size ▸ (SRCH-077): the seven buckets of Appendix C §C.3.2 in the size units of the view.
    private func sizeBucketEntries(in context: CommandContext) -> [CommandMenuEntry] {
        let decimal = context.app.settings[AppSettings.Keys.viewSizeUnits] == .decimal
        return AQSQueryEditor.sizeChoices.map { bucket in
            validated(.searchSize, title: bucket.localizedTitle(decimalUnits: decimal), payload: .string(bucket.rawValue), in: context)
        }
    }

    /// Other Properties ▸ (SRCH-078): the properties of the searched folder's type.
    private func otherPropertyEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        let type = await SearchRefineCommands.searchedFolderType(of: tab, app: context.app)
        return SearchRefineCommands.otherProperties(for: type).map { key in
            validated(.searchOtherProperties, title: PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue, payload: .property(key), in: context)
        }
    }

    // MARK: Views (VIEW-060, CMD-001, PANE-058)

    /// Filter “Column” ▸: the buckets of the column with their item counts, the chosen ones
    /// checked. `parent` carries the column in the context payload `.property(<key>)`.
    private func columnFilterEntries(parent: CommandID, in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab, let key = ViewExtrasCommands.column(in: context) else { return [] }
        var groupContext = ItemGrouper.Context()
        groupContext.now = context.app.scheduler.date
        groupContext.sizeUnits = context.app.settings[AppSettings.Keys.viewSizeUnits]
        let options = ColumnFilter(context: groupContext).options(for: key, in: tab.contents.snapshot.table.items)
        return options.map { option in
            let payload = CommandPayload.value(.object(["column": .string(key.rawValue), "bucket": .string(option.id)]))
            return validated(.columnFilter, title: CommandTexts.filterBucket(option.title, count: option.count), payload: payload, in: context)
        }
    }

    /// Tag Color ▸: None and the seven colours, the tag's colour checked.
    private func tagColorEntries(in context: CommandContext) -> [CommandMenuEntry] {
        TagColor.allCases.map { color in
            let title = TagMatcher.colorName(for: color) ?? CommandTexts.noTagColor
            return validated(.navTagColor, title: title, payload: .integer(color.rawValue), in: context, tagColorIndex: color == .none ? nil : color.rawValue)
        }
    }

    /// Command Bar Labels ▸ (CMD-001): Automatic, Always Show Labels, Icons Only.
    private func labelModeEntries(in context: CommandContext) -> [CommandMenuEntry] {
        CommandBarLayout.LabelMode.allCases.map { mode in
            validated(.viewCommandBarLabels, title: mode.title, payload: .string(mode.rawValue), in: context)
        }
    }

    /// Collection ▸ of the Gallery (PANE-058): All Collections and the collection folders.
    private func galleryCollectionEntries(in context: CommandContext) -> [CommandMenuEntry] {
        let app = context.app
        var entries = [validated(.viewGalleryCollection, title: GalleryModel.allCollectionsTitle,
                                 payload: .string(ViewExtrasCommands.allCollectionsPayload), in: context)]
        entries += app.gallery.collection.map { folder in
            validated(.viewGalleryCollection, title: folder.name, payload: .string(folder.id), in: context, iconURL: folder.url, toolTip: folder.url.commandPath)
        }
        return entries
    }

    // MARK: Actions (CMD-195, MAC-G009)

    /// Custom Actions ▸: the approved, enabled actions that apply to the selection.
    private func customActionEntries(in context: CommandContext) -> [CommandMenuEntry] {
        context.app.stores.customActions.offeredActions(for: ToolsCommands.customActionTarget(in: context))
            .filter { $0.isEnabled && $0.isApproved }
            .map { action in
                CommandMenuEntry(command: .toolsCustomActions, title: action.name, payload: .string(action.id.uuidString), symbolName: action.symbolName)
            }
    }

    /// Quick Actions ▸: the enabled Shortcuts, the matching Automator workflows, the custom
    /// actions, then Markup (or Open With ▸ Preview when Markup is unavailable).
    private func quickActionEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        let urls = context.fileItems.map(\.url)
        var entries: [CommandMenuEntry] = []
        if let service = environment.quickActions, !urls.isEmpty {
            let menu = await service.menu(for: urls, enabledShortcuts: app.stores.customActions.enabledShortcuts)
            entries += menu.shortcuts.map { shortcut in
                CommandMenuEntry(command: .toolsQuickActions, title: shortcut.name, payload: .string(ToolsCommands.QuickActionPayload.shortcut + shortcut.name),
                                 symbolName: "square.2.layers.3d")
            }
            entries += menu.workflows.map { workflow in
                CommandMenuEntry(command: .toolsQuickActions, title: workflow.name, payload: .url(workflow.url), symbolName: "gearshape.2")
            }
        }
        let custom = app.stores.customActions.offeredActions(for: ToolsCommands.customActionTarget(in: context)).filter { $0.isEnabled && $0.isApproved }
        if !custom.isEmpty, !entries.isEmpty { entries.append(.separator) }
        entries += custom.map { action in
            CommandMenuEntry(command: .toolsQuickActions, title: action.name, payload: .string(ToolsCommands.QuickActionPayload.custom + action.id.uuidString),
                             symbolName: action.symbolName)
        }
        if !urls.isEmpty {
            if QuickActionService.canMarkup(urls) {
                if !entries.isEmpty { entries.append(.separator) }
                entries.append(CommandMenuEntry(command: .toolsQuickActions, title: CommandTexts.markupTitle, payload: .string(ToolsCommands.QuickActionPayload.markup),
                                                symbolName: "pencil.tip.crop.circle"))
            } else if urls.allSatisfy({ url in UTType(filenameExtension: url.pathExtension).map { $0.conforms(to: .image) || $0.conforms(to: .pdf) } ?? false }),
                      let preview = await InstalledApplications.url(forBundleIdentifier: "com.apple.Preview") {
                if !entries.isEmpty { entries.append(.separator) }
                entries.append(CommandMenuEntry(command: .fileOpenWith, title: CommandTexts.openWithPreview, payload: .url(preview), iconURL: preview))
            }
        }
        return entries
    }

    // MARK: Windows

    /// The window list of the Window menu: every browser window, the key window checked.
    private func windowEntries(in context: CommandContext) -> [CommandMenuEntry] {
        let app = context.app
        return app.windows.map { window in
            let title = window.activeTab.map { app.titles.info(for: $0.location, cachedTitle: nil).baseTitle } ?? ""
            return CommandMenuEntry(command: .windowWindowList, title: title, payload: .string(window.id.uuidString),
                                    check: window.id == app.keyWindowID ? .on : .off)
        }
    }
}
