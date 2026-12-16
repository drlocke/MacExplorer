import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation

/// The library commands (DEV-107 … DEV-112, CMD-166 … CMD-169, CMD-214): New Library…, Manage
/// Library…, Set Save Location ▸, Optimize Library For ▸, Show in Navigation Pane, Change Icon…,
/// Restore Library Settings, Delete Library…, Restore Default Libraries, Include in Library ▸ and
/// Arrange By ▸ of a library view. Definitions live in `LibraryStore`; deleting a library never
/// touches its folders.
final class LibraryCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .toolsLibrariesMenu, .toolsNewLibrary, .toolsManageLibrary, .toolsSetSaveLocation, .toolsOptimizeLibraryFor,
        .toolsLibraryShowInNavigationPane, .toolsChangeLibraryIcon, .toolsRestoreLibrarySettings, .toolsDeleteLibrary,
        .toolsRestoreDefaultLibraries, .fileIncludeInLibrary, .viewArrangeBy,
    ]

    /// An Arrange By choice of a library view (DEV-110) and the property it groups by.
    struct Arrangement: Hashable, Sendable {
        /// The payload identifier: the property (`rating`), with the bucket kind for the
        /// calendar arrangements of a date (`date.month`, `date.day`).
        var id: String
        /// The property the view groups by.
        var key: PropertyKey
        /// The buckets when they differ from the property's own (Month and Day of `date`).
        var bucketKind: BucketKind?

        /// The menu title: "Folder" for the library location, "Month" and "Day" for the
        /// calendar arrangements, else the property's title.
        var title: String {
            if key == .libraryLocation { return CommandTexts.arrangeByFolder }
            switch bucketKind {
            case .month?: return CommandTexts.arrangeByMonth
            case .day?: return CommandTexts.arrangeByDay
            default: return PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
            }
        }

        /// Whether a view's grouping is this arrangement: the same key and the same buckets
        /// (Month and Day of `date` are told apart by `ViewSettings.groupBucketKind`).
        func matches(_ settings: ViewSettings) -> Bool {
            settings.groupBy == key && settings.groupBucketKind == bucketKind
        }
    }

    /// The arrangements per Optimize-for type (DEV-110, Appendix C §C.2.2): Core's library
    /// arrangements of the type's template, e.g. Folder, Month, Day, Rating, Tags for Pictures.
    static func arrangements(for type: Library.OptimizeFor) -> [Arrangement] {
        PropertyCatalog.libraryArrangements(for: PropertyCatalog.ViewTemplate(folderType: type.folderType)).map { arrangement in
            let id = arrangement.bucketKind.map { arrangement.key.rawValue + "." + $0.rawValue } ?? arrangement.key.rawValue
            return Arrangement(id: id, key: arrangement.key, bucketKind: arrangement.bucketKind)
        }
    }

    /// The arrangement a library tab shows: its group key, `nil` when it is not one of the
    /// type's arrangements.
    static func currentArrangement(of tab: TabModel?, library: Library) -> Arrangement? {
        guard let settings = tab?.viewSettings, settings.groupBy != nil else { return nil }
        return arrangements(for: library.optimizeFor).first { $0.matches(settings) }
    }

    // MARK: Targets

    /// The library a command acts on: the clicked or selected library, else the library the
    /// tab shows.
    static func library(in context: CommandContext) -> Library? {
        let store = context.app.stores.libraries
        if case .library(let id)? = context.clickedLocation { return store.library(id) }
        if let item = context.clickedItem ?? context.singleItem, case .location(.library(let id))? = VirtualItems.target(of: item) {
            return store.library(id)
        }
        if case .library(let id)? = context.tab?.location { return store.library(id) }
        return nil
    }

    /// The one folder Include in Library adds (a selected folder, else the current folder).
    static func includableFolder(in context: CommandContext) -> URL? {
        if let item = context.singleItem {
            guard item.isFolderLike, item.kind != .package, !VirtualItems.isVirtual(item), item.archivePath == nil else { return nil }
            return item.url
        }
        guard context.items.isEmpty, case .folder(let url)? = context.location else { return nil }
        return url
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        let library = Self.library(in: context)
        switch command {
        case .toolsLibrariesMenu, .toolsNewLibrary, .toolsRestoreDefaultLibraries:
            return .enabled
        case .toolsManageLibrary, .toolsChangeLibraryIcon:
            return .enabledIf(library != nil && app.dialogs != nil)
        case .toolsSetSaveLocation:
            guard let library else { return .disabled }
            if case .integer(let index)? = context.payload {
                return .toggle(library.defaultSaveLocationIndex == index, isEnabled: library.locations.indices.contains(index))
            }
            return .enabledIf(!library.locations.isEmpty)
        case .toolsOptimizeLibraryFor:
            guard let library else { return .disabled }
            if case .string(let raw)? = context.payload {
                guard let type = Library.OptimizeFor(rawValue: raw) else { return .disabled }
                return .toggle(library.optimizeFor == type)
            }
            return .enabled
        case .toolsLibraryShowInNavigationPane:
            guard let library else { return .disabled }
            return .toggle(library.showInNavigationPane)
        case .toolsRestoreLibrarySettings, .toolsDeleteLibrary:
            return .enabledIf(library != nil && (command == .toolsRestoreLibrarySettings || app.dialogs != nil))
        case .fileIncludeInLibrary:
            guard app.settings[AppSettings.Keys.navigationPaneShowLibraries] else { return .hidden }
            guard let folder = Self.includableFolder(in: context) else { return .disabled }
            if case .string(let raw)? = context.payload {
                guard let target = app.stores.libraries.library(LibraryID(rawValue: raw)) else { return .disabled }
                let included = target.locations.contains { $0.path == folder.commandPath }
                return .toggle(included, isEnabled: !included)
            }
            return .enabled
        case .viewArrangeBy:
            guard let library, case .library? = context.tab?.location else { return .disabled }
            if case .string(let raw)? = context.payload {
                guard let arrangement = Self.arrangements(for: library.optimizeFor).first(where: { $0.id == raw }) else { return .disabled }
                return .toggle(Self.currentArrangement(of: context.tab, library: library) == arrangement)
            }
            return .enabled
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        let store = app.stores.libraries
        switch command {
        case .toolsLibrariesMenu:
            return .performed
        case .toolsNewLibrary:
            let library = store.createLibrary(named: store.uniqueNewLibraryName())
            if let tab = context.tab, tab.location == .libraries {
                tab.selection.expectSelection(of: [LibraryLocationProvider.item(for: library).id])
            }
        case .toolsManageLibrary, .toolsChangeLibraryIcon:
            guard let library = Self.library(in: context), let dialogs = app.dialogs else { return .unavailable }
            dialogs.showProperties(PropertiesRequest(items: [], location: .library(library.id)))
        case .toolsSetSaveLocation:
            guard let library = Self.library(in: context) else { return .unavailable }
            guard case .integer(let index)? = context.payload else { return .performed }
            store.setDefaultSaveLocation(index, for: library.id)
        case .toolsOptimizeLibraryFor:
            guard let library = Self.library(in: context) else { return .unavailable }
            guard case .string(let raw)? = context.payload, let type = Library.OptimizeFor(rawValue: raw) else { return .performed }
            store.setOptimizeFor(type, for: library.id)
            reloadViews(of: library.id, in: app)
        case .toolsLibraryShowInNavigationPane:
            guard let library = Self.library(in: context) else { return .unavailable }
            store.setShowInNavigationPane(!library.showInNavigationPane, for: library.id)
        case .toolsRestoreLibrarySettings:
            guard let library = Self.library(in: context) else { return .unavailable }
            await store.restoreLibrarySettings(library.id)
            reloadViews(of: library.id, in: app)
        case .toolsDeleteLibrary:
            return await deleteLibrary(in: context)
        case .toolsRestoreDefaultLibraries:
            _ = await store.restoreDefaultLibraries()
        case .fileIncludeInLibrary:
            guard let folder = Self.includableFolder(in: context) else { return .unavailable }
            guard case .string(let raw)? = context.payload else { return .performed }
            if !(await store.addLocation(folder, to: LibraryID(rawValue: raw))) {
                context.report(CommandTexts.libraryIncludeFailed(app.displayName(ofFolder: folder)), error: true)
            }
        case .viewArrangeBy:
            guard let library = Self.library(in: context), let tab = context.tab else { return .unavailable }
            guard case .string(let raw)? = context.payload,
                  let arrangement = Self.arrangements(for: library.optimizeFor).first(where: { $0.id == raw }) else { return .performed }
            // Month and Day group `date` by calendar buckets (DEV-110), the others by the
            // property's own buckets.
            tab.updateView { settings in
                settings.setGrouping(by: arrangement.key, bucketKind: arrangement.bucketKind)
                settings.groupAscending = true
            }
        default:
            return .unhandled
        }
        return .performed
    }

    /// Delete Library… (DEV-111): the definition goes; the folders stay.
    private func deleteLibrary(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let library = Self.library(in: context), let dialogs = app.dialogs else { return .unavailable }
        let request = AlertRequest(message: CommandTexts.deleteLibraryQuestion(library.displayName), informativeText: CommandTexts.deleteLibraryDetail,
                                   buttons: [AlertButton(id: "delete", title: CommandTexts.deleteButton, role: .destructive), .cancel], style: .warning)
        guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "delete" else { return .cancelled }
        _ = app.stores.libraries.deleteLibrary(library.id)
        for tab in app.allTabs where tab.location == .library(library.id) {
            await tab.navigate(to: .libraries)
        }
        return .performed
    }

    private func reloadViews(of id: LibraryID, in app: AppModel) {
        for tab in app.allTabs where tab.location == .library(id) { tab.reloadView() }
    }
}
