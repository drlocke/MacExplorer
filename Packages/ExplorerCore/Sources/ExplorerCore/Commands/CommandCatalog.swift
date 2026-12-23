import Foundation

/// The binding catalog of every user command (Appendix A §2 plus the decision-log additions
/// D-56): titles, SF Symbols, kinds, feature IDs and the Windows chords for documentation.
///
/// Menus (``MenuLayout``), context menus (``ContextMenuLayout``), the command bar
/// (``CommandBarLayout``), key bindings (``KeyBindingPreset``, ``EffectiveShortcutResolver``) and
/// the command registry of ExplorerModel all refer to commands by ``CommandID`` and take their
/// static description from here.
public enum CommandCatalog {
    /// The command categories in the fixed catalog order (the ID prefix). `tag` was added by D-56.
    public enum Category: String, CaseIterable, Hashable, Sendable, Codable {
        /// Application, file, editing, view, navigation, tab, window, address, search and tag commands.
        case app, file, edit, select, view, sort, group, column, go, tab, window, workspace, address, search, nav, tag
        /// Sharing, archive, media, device, network, Trash, cloud, tool, help and debug commands.
        case share, archive, image, media, drive, network, server, trash, cloud, tools, compare, help, debug

        /// The localized category name (Settings ▸ Keyboard, Customize Command Bar).
        public var title: String { locDynamic(titleKey) }

        var titleKey: String {
            switch self {
            case .app: locKey("command.category.app")
            case .file: locKey("command.category.file")
            case .edit: locKey("command.category.edit")
            case .select: locKey("command.category.select")
            case .view: locKey("command.category.view")
            case .sort: locKey("command.category.sort")
            case .group: locKey("command.category.group")
            case .column: locKey("command.category.column")
            case .go: locKey("command.category.go")
            case .tab: locKey("command.category.tab")
            case .window: locKey("command.category.window")
            case .workspace: locKey("command.category.workspace")
            case .address: locKey("command.category.address")
            case .search: locKey("command.category.search")
            case .nav: locKey("command.category.nav")
            case .tag: locKey("command.category.tag")
            case .share: locKey("command.category.share")
            case .archive: locKey("command.category.archive")
            case .image: locKey("command.category.image")
            case .media: locKey("command.category.media")
            case .drive: locKey("command.category.drive")
            case .network: locKey("command.category.network")
            case .server: locKey("command.category.server")
            case .trash: locKey("command.category.trash")
            case .cloud: locKey("command.category.cloud")
            case .tools: locKey("command.category.tools")
            case .compare: locKey("command.category.compare")
            case .help: locKey("command.category.help")
            case .debug: locKey("command.category.debug")
            }
        }
    }

    /// Every command descriptor in catalog order (categories in ``Category`` order).
    public static let descriptors: [CommandDescriptor] = makeDescriptors()

    private static let index: [CommandID: Int] = {
        var index: [CommandID: Int] = [:]
        index.reserveCapacity(descriptors.count)
        for (position, descriptor) in descriptors.enumerated() where index[descriptor.id] == nil {
            index[descriptor.id] = position
        }
        return index
    }()

    /// IDs that name another command. D-56 introduced `search.copySearchLink` for the command that
    /// Appendix A already calls `search.copyLink` ("Copy Search Link"); both IDs resolve to one
    /// descriptor, one handler and one menu item.
    public static let aliases: [CommandID: CommandID] = [.searchCopySearchLink: .searchCopyLink]

    /// The IDs of all commands in catalog order (aliases excluded).
    public static var ids: [CommandID] { descriptors.map(\.id) }

    /// The canonical ID of `id` (resolves ``aliases``).
    public static func canonicalID(for id: CommandID) -> CommandID {
        aliases[id] ?? id
    }

    /// The descriptor of `id` (aliases resolved), or `nil` for an unknown ID.
    public static func descriptor(for id: CommandID) -> CommandDescriptor? {
        index[canonicalID(for: id)].map { descriptors[$0] }
    }

    /// True when `id` (or the command it aliases) is in the catalog.
    public static func contains(_ id: CommandID) -> Bool {
        index[canonicalID(for: id)] != nil
    }

    /// The commands of one category in catalog order.
    public static func descriptors(in category: Category) -> [CommandDescriptor] {
        descriptors.filter { $0.id.category == category.rawValue }
    }

    /// The localized standard title of `id`, or its raw value for an unknown ID.
    public static func title(of id: CommandID) -> String {
        descriptor(for: id)?.title ?? id.rawValue
    }

    /// The members of a radio group in catalog order.
    public static func members(of group: CommandDescriptor.RadioGroup) -> [CommandID] {
        descriptors.filter { $0.radioGroup == group }.map(\.id)
    }

    /// The pattern every Command ID matches (Appendix A §1.8, extended by the `tag` category of D-56).
    public static let idPattern = "^(app|file|edit|select|view|sort|group|column|go|tab|window|workspace|address|search|nav|tag|share|archive|image|media|drive|network|server|trash|cloud|tools|compare|help|debug)\\.[a-z][A-Za-z0-9]*$"

    /// True when `id` matches ``idPattern``.
    public static func isWellFormed(_ id: CommandID) -> Bool {
        id.rawValue.range(of: idPattern, options: .regularExpression) != nil
    }

    /// Research feature IDs that deliberately have no command: Windows-only verbs and ribbon
    /// features documented as not applicable in docs/FEATURES.md (Appendix A §2 catalog notes,
    /// CMD-175). Some IDs are only partly not applicable and also appear in a command's feature
    /// IDs (for example CMD-040 "open new window" vs "in a new process").
    public static let notApplicableFeatureIDs: Set<String> = [
        "CMD-040", "CMD-047", "CMD-049", "CMD-072", "CMD-105", "CMD-147", "CMD-153", "CMD-158", "CMD-172",
        "CMD-174", "CMD-175", "CMD-217", "CMD-223", "CMD-235", "CMD-237", "CMD-350", "CMD-352", "CMD-357",
        "CMD-358", "CMD-418", "CMD-433", "CMD-437", "CMD-440", "DEV-020", "DEV-058", "DEV-059", "TAB-026",
        "TAB-057", "VIEW-111",
    ]
}
