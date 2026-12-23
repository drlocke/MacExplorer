import ExplorerCore
import ExplorerModel
import Foundation

/// The `sort.*`, `group.*` and `column.*` commands (VIEW-020 … VIEW-057, A11Y-G043): the Sort By
/// and Group By radio items with their directions, collapsing groups, and the Details columns.
/// Every change is recorded in the folder's view settings (VIEW-076).
final class ArrangementCommands: CommandHandler {
    /// The property of each fixed Sort By item.
    static let sortKeys: [CommandID: PropertyKey] = [
        .sortByName: .name, .sortByDateModified: .dateModified, .sortByType: .type, .sortBySize: .size, .sortByDateCreated: .dateCreated,
        .sortByTags: .tags, .sortByDateAdded: .dateAdded, .sortByDateAccessed: .dateAccessed, .sortByDateLastOpened: .dateLastOpened,
    ]

    /// The property of each fixed Group By item.
    static let groupKeys: [CommandID: PropertyKey] = [
        .groupByName: .name, .groupByDateModified: .dateModified, .groupByType: .type, .groupBySize: .size, .groupByDateCreated: .dateCreated,
        .groupByTags: .tags, .groupByDateAdded: .dateAdded, .groupByDateAccessed: .dateAccessed, .groupByDateLastOpened: .dateLastOpened,
    ]

    let commandIDs: [CommandID] = Array(ArrangementCommands.sortKeys.keys).sorted() + Array(ArrangementCommands.groupKeys.keys).sorted() + [
        .sortMenu, .sortByColumn, .sortMore, .sortAscending, .sortDescending,
        .groupMenu, .groupNone, .groupByColumn, .groupMore, .groupAscending, .groupDescending, .groupCollapse, .groupCollapseAll,
        .groupExpandAll, .groupSelectAll,
        .columnMenu, .columnToggle, .columnSizeAllToFit, .columnChooseDetails, .columnResetToDefault, .columnMoveLeft, .columnMoveRight,
    ]

    // MARK: Gallery (PANE-062)

    /// The Gallery's four orders as Sort By items (`sort.byColumn` with the order as payload),
    /// in menu order, with their titles.
    static let galleryOrders: [AppSettings.GallerySort] = [.dateTakenNewest, .dateTakenOldest, .dateModified, .name]

    /// The title of a Gallery order ("Date Taken (Newest First)" …).
    static func title(of order: AppSettings.GallerySort) -> String {
        switch order {
        case .dateTakenNewest: CommandTexts.gallerySortDateTakenNewest
        case .dateTakenOldest: CommandTexts.gallerySortDateTakenOldest
        case .dateModified: CommandTexts.gallerySortDateModified
        case .name: CommandTexts.gallerySortName
        }
    }

    /// The Gallery order a payload names.
    static func galleryOrder(in payload: CommandPayload?) -> AppSettings.GallerySort? {
        guard case .string(let raw)? = payload else { return nil }
        return AppSettings.GallerySort(rawValue: raw)
    }

    /// The Gallery's Sort By: the four orders are radio items of `sort.byColumn`; the folder
    /// sort items, the directions and More… do not apply (hidden), the rest is disabled.
    private func galleryState(for command: CommandID, in context: CommandContext) -> CommandState {
        switch command {
        case .sortMenu:
            return .enabled
        case .sortByColumn:
            guard let order = Self.galleryOrder(in: context.payload) else { return .hidden }
            return CommandState(checkState: context.app.gallery.sort == order ? .on : .off, title: .text(Self.title(of: order)))
        case .sortAscending, .sortDescending, .sortMore:
            return .hidden
        default:
            return Self.sortKeys[command] != nil ? .hidden : .disabled
        }
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        if context.location == .gallery, context.tab != nil { return galleryState(for: command, in: context) }
        guard let tab = context.tab, context.location != .gallery else { return .disabled }
        // The pairs of a comparison keep the order of the folder trees (CMP-002).
        if tab.comparison != nil { return .disabled }
        // Servers keep the order the user gave them (SRV-002).
        if case .servers = tab.location { return .disabled }
        let settings = tab.viewSettings
        if let key = Self.sortKeys[command] { return .toggle(settings.sort.first?.key == key) }
        if let key = Self.groupKeys[command] { return .toggle(settings.groupBy == key) }
        switch command {
        case .sortMenu, .groupMenu:
            return .enabled
        case .sortByColumn:
            guard case .property(let key)? = context.payload else { return .enabled }
            return .toggle(settings.sort.first?.key == key)
        case .sortAscending, .sortDescending:
            let ascending = settings.sort.first?.ascending ?? true
            return .toggle(command == .sortAscending ? ascending : !ascending, isEnabled: !settings.sort.isEmpty)
        case .sortMore, .groupMore, .columnChooseDetails:
            return .enabledIf(context.app.dialogs != nil)
        case .groupNone:
            return .toggle(settings.groupBy == nil)
        case .groupByColumn:
            guard case .property(let key)? = context.payload else { return .enabled }
            return .toggle(settings.groupBy == key)
        case .groupAscending, .groupDescending:
            guard settings.groupBy != nil else { return .toggle(false, isEnabled: false) }
            return .toggle(command == .groupAscending ? settings.groupAscending : !settings.groupAscending)
        case .groupCollapse:
            guard settings.groupBy != nil, let group = targetGroup(in: context) else { return .disabled }
            let collapsed = tab.contents.collapsedGroups.contains(group)
            return CommandState(checkState: collapsed ? .on : .off, title: collapsed ? .selection(.variant(.alternate)) : nil)
        case .groupCollapseAll:
            return .enabledIf(settings.groupBy != nil && tab.contents.snapshot.groups.contains { !tab.contents.collapsedGroups.contains($0.id) })
        case .groupExpandAll:
            return .enabledIf(settings.groupBy != nil && !tab.contents.collapsedGroups.isEmpty)
        case .groupSelectAll:
            return .enabledIf(settings.groupBy != nil && targetGroup(in: context) != nil)
        case .columnMenu:
            return .enabledIf(settings.layout == .details)
        case .columnToggle:
            guard case .property(let key)? = context.payload else { return .enabledIf(settings.layout == .details) }
            return .toggle(settings.columns.contains { $0.key == key }, isEnabled: key != .name)
        case .columnSizeAllToFit:
            return .enabledIf(settings.layout == .details && tab.browserView != nil)
        case .columnResetToDefault:
            return .enabledIf(FolderTemplates.builtInPreset(for: settings.template).map { $0.columns != settings.columns } ?? false)
        case .columnMoveLeft, .columnMoveRight:
            guard settings.layout == .details, let key = targetColumn(in: context), key != .name,
                  let index = settings.columns.firstIndex(where: { $0.key == key }) else { return .disabled }
            return .enabledIf(command == .columnMoveLeft ? index > 1 : index < settings.columns.count - 1)
        default:
            return .disabled
        }
    }

    /// The group a group command acts on: the payload's group identifier (the clicked header),
    /// else the group of the focused item.
    private func targetGroup(in context: CommandContext) -> String? {
        if case .string(let id)? = context.payload { return id }
        guard let tab = context.tab, let focused = tab.selection.focusedID, let row = tab.contents.snapshot.row(of: focused) else { return nil }
        return tab.contents.snapshot.group(containingRow: row)?.id
    }

    /// The column a column command acts on: the payload's property (the header the menu was
    /// opened on), else the sort column.
    private func targetColumn(in context: CommandContext) -> PropertyKey? {
        if case .property(let key)? = context.payload { return key }
        return context.tab?.viewSettings.sort.first?.key
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        guard let tab = context.tab else { return .unavailable }
        if context.location == .gallery {
            // PANE-062: the chosen order persists in `ui.gallery.sort`; every Gallery follows.
            guard command == .sortByColumn, let order = Self.galleryOrder(in: context.payload) else {
                return command == .sortMenu ? .performed : .unavailable
            }
            context.app.gallery.setSort(order)
            return .performed
        }
        if let key = Self.sortKeys[command] {
            sort(by: key, in: tab)
            return .performed
        }
        if let key = Self.groupKeys[command] {
            group(by: key, in: tab)
            return .performed
        }
        switch command {
        case .sortMenu, .groupMenu, .columnMenu:
            break
        case .sortByColumn:
            guard case .property(let key)? = context.payload else { break }
            sort(by: key, in: tab)
        case .sortAscending, .sortDescending:
            tab.updateView { settings in
                guard var first = settings.sort.first else { return }
                first.ascending = command == .sortAscending
                settings.sort = [first] + settings.sort.dropFirst()
            }
        case .groupNone:
            tab.updateView { $0.groupBy = nil }
        case .groupByColumn:
            guard case .property(let key)? = context.payload else { break }
            group(by: key, in: tab)
        case .groupAscending, .groupDescending:
            tab.updateView { $0.groupAscending = command == .groupAscending }
        case .groupCollapse:
            guard let group = targetGroup(in: context) else { return .unavailable }
            tab.setGroup(group, collapsed: !tab.contents.collapsedGroups.contains(group))
        case .groupCollapseAll:
            let all = Set(tab.contents.snapshot.groups.map(\.id))
            tab.updateView { $0.collapsedGroups = all }
            announceGroups(collapsed: true, in: context)
        case .groupExpandAll:
            tab.updateView { $0.collapsedGroups = [] }
            announceGroups(collapsed: false, in: context)
        case .groupSelectAll:
            guard let group = targetGroup(in: context) else { return .unavailable }
            tab.selection.selectAll(inGroup: group)
        case .sortMore, .groupMore, .columnChooseDetails:
            return await chooseDetails(in: context)
        case .columnToggle:
            guard case .property(let key)? = context.payload, key != .name else { break }
            let width = PropertyCatalog.descriptor(for: key)?.defaultWidth ?? 120
            tab.updateView { settings in
                if settings.columns.contains(where: { $0.key == key }) { settings.removeColumn(key) } else { settings.addColumn(key, width: width) }
            }
        case .columnSizeAllToFit:
            tab.browserView?.sizeColumnsToFit()
        case .columnResetToDefault:
            guard let preset = FolderTemplates.builtInPreset(for: tab.viewSettings.template) else { return .unavailable }
            tab.updateView { $0.columns = preset.columns }
        case .columnMoveLeft, .columnMoveRight:
            guard let key = targetColumn(in: context) else { return .unavailable }
            var moved = false
            tab.updateView { moved = $0.moveColumn(key, by: command == .columnMoveLeft ? -1 : 1) }
            if moved, let window = context.window, let position = tab.viewSettings.columns.firstIndex(where: { $0.key == key }) {
                let title = PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
                context.app.announcements.announce(Announcement(category: .navigation, key: "column", text: CommandTexts.columnMoved(title, position: position + 1),
                                                                priority: .medium, scope: .window(window.id)))
            }
        default:
            return .unhandled
        }
        return .performed
    }

    /// Sort By a key: the key's first-click direction (dates and sizes descending, VIEW-041),
    /// the current direction when it is the sort key already.
    private func sort(by key: PropertyKey, in tab: TabModel) {
        tab.updateView { settings in
            let ascending = settings.sort.first?.key == key
                ? settings.sort.first?.ascending ?? true
                : PropertyCatalog.descriptor(for: key)?.defaultSortAscending ?? true
            settings.sort = [ExplorerCore.SortDescriptor(key: key, ascending: ascending)]
        }
    }

    /// Group By a key with its default group order (independent of the sort, VIEW-050).
    private func group(by key: PropertyKey, in tab: TabModel) {
        tab.updateView { settings in
            settings.groupBy = key
            settings.groupAscending = PropertyCatalog.defaultGroupAscending(for: key)
        }
    }

    private func announceGroups(collapsed: Bool, in context: CommandContext) {
        guard let window = context.window else { return }
        context.app.announcements.announce(Announcement(category: .navigation, key: "groups", text: NavigationAnnouncements.allGroupsText(collapsed: collapsed),
                                                        priority: .medium, scope: .window(window.id)))
    }

    /// Choose Details… (VIEW-022): the checked, ordered columns with widths. The location's
    /// context offers the cloud columns in a cloud folder and the Git columns inside a Git
    /// repository, like the column header menu (DEV-125).
    private func chooseDetails(in context: CommandContext) async -> CommandResult {
        guard let tab = context.tab, let dialogs = context.app.dialogs else { return .unavailable }
        let request = ChooseDetailsRequest(location: tab.location, columns: tab.viewSettings.columns, locationContext: tab.propertyLocationContext)
        guard let columns = await dialogs.chooseDetails(request, anchor: context.dialogAnchor) else { return .cancelled }
        tab.updateView { $0.columns = columns }
        return .performed
    }
}
