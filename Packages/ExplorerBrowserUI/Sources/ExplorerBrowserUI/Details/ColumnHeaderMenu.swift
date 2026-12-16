import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The column header menu (VIEW-021, Appendix A §5.22): Size Column to Fit · Size All Columns to
/// Fit | the checkable columns | More… · Reset Columns to Default | Move Column Left · Move Column
/// Right · Filter "…" ▸. Built by Design's ``ContextMenuBuilder`` from Core's layout; the
/// commands act on the clicked column, so they are implemented here (``LocalCommand``s).
@MainActor
struct ColumnHeaderMenu {
    /// The Details layout.
    unowned let controller: DetailsViewController
    /// The context.
    unowned let context: BrowserContext
    /// The clicked or focused column.
    let key: PropertyKey

    private var tab: TabModel { context.tab }

    /// The view template of the tab's view (header extras, Reset Columns to Default).
    static func viewTemplate(of settings: ViewSettings) -> PropertyCatalog.ViewTemplate {
        switch settings.template {
        case .downloads: .downloads
        case .folderType(let type): PropertyCatalog.ViewTemplate(folderType: type)
        }
    }

    /// The checkable columns of the menu: the current columns, then the common and template
    /// columns, with the cloud columns in a cloud folder and the Git columns inside a shown
    /// repository (C.0.5, DEV-125).
    var menuColumns: [PropertyKey] {
        let settings = tab.viewSettings
        return PropertyCatalog.headerMenuColumns(for: Self.viewTemplate(of: settings), currentColumns: settings.columns.map(\.key),
                                                 context: Self.locationContext(of: tab))
    }

    /// What decides the location's extra columns (DEV-125): the tab's context, and the cloud
    /// columns in any folder the app knows to be in iCloud Drive or a File Provider domain.
    static func locationContext(of tab: TabModel) -> PropertyCatalog.LocationContext {
        var locationContext = tab.propertyLocationContext
        if !locationContext.isCloudFolder, let folder = tab.folderURL, tab.app.isCloudFolder(folder) { locationContext.isCloudFolder = true }
        return locationContext
    }

    /// The command source of the menu.
    func makeCommandSource() -> DispatcherCommandSource {
        let commandContext = context.app.dispatcher.contextMenuContext(tab: tab, targetKind: .columnHeader)
        return DispatcherCommandSource(app: context.app, context: commandContext, localCommands: localCommands())
    }

    /// The dynamic sections: the column list and the clicked column's filter values.
    func sections() -> ContextMenuDynamicSections {
        var sections = ContextMenuDynamicSections()
        let tab = self.tab
        let key = self.key
        let current = Set(tab.viewSettings.columns.map(\.key))
        let columns = menuColumns
        let titleContext: PropertyTitleContext = context.isInTrash ? .trash : .column
        sections.providers[.columns] = { _ in
            columns.map { column in
                .item(DynamicMenuItem(title: PropertyCatalog.descriptor(for: column)?.title(in: titleContext) ?? column.rawValue,
                                      payload: MenuPayload(identifier: column.rawValue), check: current.contains(column) ? .on : .off,
                                      isEnabled: column != .name))
            }
        }
        sections.providers[.columnFilterBuckets] = { _ in
            guard let options = ColumnFilterOptions.immediateOptions(for: key, tab: tab) else {
                return [.item(DynamicMenuItem(title: loc("filter.computing"), payload: MenuPayload(identifier: ""), isEnabled: false))]
            }
            let selected = ColumnFilterOptions.selectedBuckets(of: key, in: tab)
            return options.map { option in
                .item(DynamicMenuItem(title: option.title, payload: MenuPayload(identifier: option.id), check: selected.contains(option.id) ? .on : .off))
            }
        }
        return sections
    }

    /// The view-implemented header commands.
    func localCommands() -> [CommandID: LocalCommand] {
        let controller = self.controller
        let tab = self.tab
        let key = self.key
        let context = self.context
        let columns = tab.viewSettings.columns
        let index = columns.firstIndex { $0.key == key }
        let descriptor = PropertyCatalog.descriptor(for: key)
        let isFilterable = tab.capabilities.supportsFilters && (descriptor?.isFilterable ?? false)
        let columnTitle = descriptor?.title(in: context.isInTrash ? .trash : .column) ?? key.rawValue
        return [
            .columnSizeToFit: LocalCommand(state: { .enabled }, perform: { _ in
                controller.sizer.sizeColumnToFit(key)
                return true
            }),
            .columnSizeAllToFit: LocalCommand(state: { .enabled }, perform: { _ in
                controller.sizer.sizeAllColumnsToFit()
                return true
            }),
            .columnToggle: LocalCommand(state: { .enabled }, perform: { payload in
                guard let raw = payload?.identifier else { return false }
                Self.toggleColumn(PropertyKey(rawValue: raw), in: tab)
                return true
            }),
            .columnChooseDetails: LocalCommand(state: { MenuItemState(isEnabled: context.app.dialogs != nil) }, perform: { _ in
                Self.chooseDetails(tab: tab, anchor: context.dialogAnchor)
                return true
            }),
            .columnResetToDefault: LocalCommand(state: { .enabled }, perform: { _ in
                Self.resetColumns(in: tab)
                return true
            }),
            .columnMoveLeft: LocalCommand(state: { MenuItemState(isEnabled: (index ?? 0) > 1) }, perform: { _ in
                Self.moveColumn(key, by: -1, in: tab, context: context)
            }),
            .columnMoveRight: LocalCommand(state: { MenuItemState(isEnabled: index.map { $0 > 0 && $0 < columns.count - 1 } ?? false) }, perform: { _ in
                Self.moveColumn(key, by: 1, in: tab, context: context)
            }),
            .columnFilter: LocalCommand(
                state: {
                    MenuItemState(isHidden: !isFilterable, isEnabled: isFilterable,
                                  titleText: CommandCatalog.descriptor(for: .columnFilter)?.title(name: columnTitle))
                },
                perform: { payload in
                    guard let bucket = payload?.identifier, !bucket.isEmpty else { return false }
                    ColumnFilterOptions.toggle(bucket, of: key, in: tab)
                    return true
                }
            ),
        ]
    }

    /// Shows the menu.
    func present(invocation: ContextMenuPresenter.Invocation, in view: NSView) {
        let source = makeCommandSource()
        guard let target = source.context.contextMenuTarget else { return }
        let presenter = ContextMenuPresenter(builder: context.menus.makeBuilder(), popper: context.environment.menuPopper)
        controller.lastHeaderMenu = presenter.present(ContextMenuPresenter.Request(target: target, commands: source, sections: sections(), invocation: invocation), in: view)
        controller.lastHeaderMenuSource = source
    }

    // MARK: Actions

    /// Checks or unchecks a column: a new column goes after the last one with its default width;
    /// Name cannot be removed (VIEW-021).
    static func toggleColumn(_ column: PropertyKey, in tab: TabModel) {
        guard column != .name else { return }
        tab.updateView { settings in
            if settings.columns.contains(where: { $0.key == column }) {
                settings.removeColumn(column)
            } else {
                settings.addColumn(column, width: PropertyCatalog.descriptor(for: column)?.defaultWidth ?? 100)
            }
        }
    }

    /// Restores the template's columns (Reset Columns to Default).
    static func resetColumns(in tab: TabModel) {
        let template = viewTemplate(of: tab.viewSettings)
        let defaults = PropertyCatalog.defaultView(for: template).columns.map { ColumnSetting($0.key, width: $0.width) }
        guard !defaults.isEmpty else { return }
        tab.updateView { $0.columns = defaults }
    }

    /// Moves a column (Move Column Left/Right, VIEW-024) and announces its new position.
    @discardableResult
    static func moveColumn(_ column: PropertyKey, by offset: Int, in tab: TabModel, context: BrowserContext) -> Bool {
        var moved = false
        tab.updateView { settings in moved = settings.moveColumn(column, by: offset) }
        guard moved, let position = tab.viewSettings.columns.firstIndex(where: { $0.key == column }) else { return false }
        let title = PropertyCatalog.descriptor(for: column)?.title ?? column.rawValue
        context.announce(loc("column.moved \(title) \(position + 1) \(tab.viewSettings.columns.count)"))
        return true
    }

    /// Opens Choose Details (VIEW-022, DialogsUI) and applies the result; it offers the cloud
    /// and Git columns where the header menu does (DEV-125).
    static func chooseDetails(tab: TabModel, anchor: DialogAnchor) {
        guard let dialogs = tab.app.dialogs else { return }
        let request = ChooseDetailsRequest(location: tab.location, columns: tab.viewSettings.columns, locationContext: locationContext(of: tab))
        Task {
            guard let columns = await dialogs.chooseDetails(request, anchor: anchor) else { return }
            tab.updateView { $0.columns = columns }
        }
    }
}
