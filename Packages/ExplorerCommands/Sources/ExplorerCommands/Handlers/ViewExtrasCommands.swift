import ExplorerCore
import ExplorerModel
import Foundation

/// The view commands beyond round 1 (VIEWS-G231, VIEWS-G232, VIEW-025, VIEW-060 … VIEW-064,
/// PANE-040, PANE-058, PANE-059, CMD-001): Expand All Subfolders, Size Column to Fit, Filter
/// “Column” ▸, Customize Home…, Collection ▸, Manage Collection… and Command Bar Labels ▸.
///
/// Payloads: `.property(<column>)` names a column (the header menu's column); a filter bucket is
/// `.value(.object(["column": .string(<key>), "bucket": .string(<bucket id>)]))`; a collection
/// is `.string(<folder path>)` or ``allCollectionsPayload``; a label mode is `.string(<mode>)`.
final class ViewExtrasCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    let commandIDs: [CommandID] = [
        .viewExpandAllSubfolders, .columnSizeToFit, .columnFilter, .viewCustomizeHome, .viewGalleryCollection, .viewManageCollection,
        .viewCommandBarLabels,
    ]

    /// The payload of Collection ▸ All Collections.
    static let allCollectionsPayload = "all"

    /// The command bar label mode (CMD-001, `view.commandBarLabels`): the command bar reads it.
    static func commandBarLabelMode(in app: AppModel) -> CommandBarLayout.LabelMode {
        app.settings[AppSettings.Keys.viewCommandBarLabels]
    }

    /// The column a column command acts on: the payload's property.
    static func column(in context: CommandContext) -> PropertyKey? {
        switch context.payload {
        case .property(let key)?: return key
        case .value(.object(let values))?:
            if case .string(let raw)? = values["column"] { return PropertyKey(raw) }
            return nil
        default: return nil
        }
    }

    /// The bucket of a filter payload.
    static func bucket(in context: CommandContext) -> String? {
        guard case .value(.object(let values))? = context.payload, case .string(let bucket)? = values["bucket"] else { return nil }
        return bucket
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        switch command {
        case .viewExpandAllSubfolders:
            guard let tab = context.tab, tab.viewSettings.layout == .details, tab.inlineExpansion.isAvailable else { return .disabled }
            return .enabledIf(context.folderItems.contains(where: tab.inlineExpansion.isExpandable))
        case .columnSizeToFit:
            guard let tab = context.tab, tab.viewSettings.layout == .details else { return .disabled }
            return .enabledIf(tab.browserView != nil)
        case .columnFilter:
            guard let tab = context.tab, context.capabilities.supportsFilters, let key = Self.column(in: context) else { return .disabled }
            let title = PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
            if let bucket = Self.bucket(in: context) {
                let selected = tab.columnFilters.first { $0.key == key }?.selectedBuckets.contains(bucket) ?? false
                return .toggle(selected)
            }
            return CommandState(title: .selection(.name(title)))
        case .viewCustomizeHome:
            return .enabledIf(context.location == .home && environment.panels != nil)
        case .viewGalleryCollection:
            guard let tab = context.tab, tab.location == .gallery else { return .disabled }
            if case .string(let path)? = context.payload {
                let current = tab.galleryCollectionFilter
                return .toggle(path == Self.allCollectionsPayload ? current == nil : current == path)
            }
            return .enabled
        case .viewManageCollection:
            return .enabledIf(context.location == .gallery && environment.panels != nil)
        case .viewCommandBarLabels:
            if case .string(let raw)? = context.payload {
                guard let mode = CommandBarLayout.LabelMode(rawValue: raw) else { return .disabled }
                return .toggle(Self.commandBarLabelMode(in: app) == mode)
            }
            return .enabled
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        switch command {
        case .viewExpandAllSubfolders:
            return await expandAllSubfolders(in: context)
        case .columnSizeToFit:
            guard let view = context.tab?.browserView else { return .unavailable }
            view.sizeColumnToFit(Self.column(in: context))
        case .columnFilter:
            return toggleFilter(in: context)
        case .viewCustomizeHome:
            environment.panels?.customizeHome(anchor: context.dialogAnchor)
        case .viewGalleryCollection:
            guard let tab = context.tab, case .string(let path)? = context.payload else { return .performed }
            let folder = path == Self.allCollectionsPayload ? nil : app.gallery.collection.first { $0.id == path }
            app.gallery.setCollectionFilter(folder, in: tab)
        case .viewManageCollection:
            environment.panels?.manageGalleryCollection(anchor: context.dialogAnchor)
        case .viewCommandBarLabels:
            guard case .string(let raw)? = context.payload, let mode = CommandBarLayout.LabelMode(rawValue: raw) else { return .performed }
            app.set(mode, for: AppSettings.Keys.viewCommandBarLabels)
        default:
            return .unhandled
        }
        return .performed
    }

    /// Expand All Subfolders (VIEWS-G231, VIEWS-G232): the selected folders and everything below
    /// them expand through the tab's inline expansion, within the limits of the recursive
    /// expansion (10 000 rows, 16 levels, 2 on network volumes); the limit is reported.
    private func expandAllSubfolders(in context: CommandContext) async -> CommandResult {
        guard let tab = context.tab else { return .unavailable }
        let expansion = tab.inlineExpansion
        let folders = context.folderItems.filter(expansion.isExpandable)
        guard !folders.isEmpty else { return .unavailable }
        guard let result = await expansion.expandRecursively(folders.map(\.id)) else { return .unavailable }
        if let message = result.limitMessage { context.report(message) }
        return result.wasCancelled ? .cancelled : .performed
    }

    /// Filter “Column” ▸ (VIEW-060 … VIEW-064): a bucket payload toggles the bucket in the
    /// column's filter; the column alone opens the header's filter drop-down.
    private func toggleFilter(in context: CommandContext) -> CommandResult {
        guard let tab = context.tab, let key = Self.column(in: context) else { return .unavailable }
        guard let bucket = Self.bucket(in: context) else {
            tab.browserView?.showFilter(for: key)
            return .performed
        }
        var filters = tab.columnFilters
        if let index = filters.firstIndex(where: { $0.key == key }) {
            if filters[index].selectedBuckets.contains(bucket) {
                filters[index].selectedBuckets.remove(bucket)
            } else {
                filters[index].selectedBuckets.insert(bucket)
            }
        } else {
            filters.append(ColumnFilterSelection(key: key, selectedBuckets: [bucket]))
        }
        tab.columnFilters = filters
        return .performed
    }
}

extension ExplorerCommandHandlers {
    /// The command bar label mode of View ▸ Command Bar Labels (CMD-001); the command bar reads it.
    public static func commandBarLabelMode(in app: AppModel) -> CommandBarLayout.LabelMode {
        ViewExtrasCommands.commandBarLabelMode(in: app)
    }
}
