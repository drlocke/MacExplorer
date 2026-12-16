import AppKit
import ExplorerCore
import Foundation

/// The state of one command in a menu, the icon row or the accessibility actions, as the
/// command's handler reports it for the current target (plan §4.5 `CommandState`).
///
/// ExplorerDesign cannot import ExplorerModel; the UI packages adapt the Model's
/// `CommandRegistry` states to this value through ``MenuCommandSource``.
public struct MenuItemState: Hashable, Sendable {
    /// The check mark of a toggle.
    public enum Check: Hashable, Sendable {
        /// Not checked.
        case off
        /// Checked.
        case on
        /// Some targets have the state (tags on part of the selection).
        case mixed

        /// The AppKit state value.
        public var controlState: NSControl.StateValue {
            switch self {
            case .off: .off
            case .on: .on
            case .mixed: .mixed
            }
        }
    }

    /// The command has no meaning for the target: the item is dropped.
    public var isHidden: Bool
    /// The command applies but is unavailable right now: the item is disabled.
    public var isEnabled: Bool
    /// The check state.
    public var check: Check
    /// A title variant chosen by the handler ("Unpin from Quick Access", "Restore Selected Items").
    public var titleOverride: CommandDescriptor.TitleSelection?
    /// A complete title from the handler (tag names of the favourite tag toggles, "Quick Look
    /// “Report.pdf”", "Edit with Preview"); wins over ``titleOverride``.
    public var titleText: String?
    /// The swatch colour of a Tags palette item.
    public var tagColor: TagColor?
    /// The item's tooltip: why a disabled item cannot be chosen ("Windows virtual hard disks
    /// can't be mounted on a Mac.", CMD-282).
    public var toolTip: String?

    /// A state; the default is a visible, enabled, unchecked item with the layout's title.
    public init(
        isHidden: Bool = false, isEnabled: Bool = true, check: Check = .off,
        titleOverride: CommandDescriptor.TitleSelection? = nil, titleText: String? = nil, tagColor: TagColor? = nil, toolTip: String? = nil
    ) {
        self.isHidden = isHidden
        self.isEnabled = isEnabled
        self.check = check
        self.titleOverride = titleOverride
        self.titleText = titleText
        self.tagColor = tagColor
        self.toolTip = toolTip
    }

    /// A visible, enabled item.
    public static let enabled = MenuItemState()
    /// A visible, disabled item.
    public static let disabled = MenuItemState(isEnabled: false)
    /// A dropped item.
    public static let hidden = MenuItemState(isHidden: true, isEnabled: false)

    /// The title of `command` in this state: the handler's text, the handler's variant, the
    /// surface's selection (count-aware titles of multi-item menus), else the catalog title.
    public func title(for command: CommandID, layoutTitle: CommandDescriptor.TitleSelection?) -> String {
        if let titleText { return titleText }
        guard let descriptor = CommandCatalog.descriptor(for: command) else { return command.rawValue }
        if let titleOverride {
            // A variant chosen by the handler keeps the count of a multi-item menu when the
            // variant is the standard title.
            if titleOverride == .standard, let layoutTitle { return descriptor.title(for: layoutTitle) }
            return descriptor.title(for: titleOverride)
        }
        return descriptor.title(for: layoutTitle ?? .standard)
    }
}

/// A payload of a dynamic menu entry (an application, a destination, a tag, a service …).
public struct MenuPayload: Hashable, Sendable {
    /// The identifier the handler understands (bundle identifier, path, tag name, service name).
    public var identifier: String
    /// A URL, when the entry stands for one (application or destination).
    public var url: URL?

    /// A payload.
    public init(identifier: String, url: URL? = nil) {
        self.identifier = identifier
        self.url = url
    }
}

/// Where ExplorerDesign's menus and accessibility actions get command states from and send
/// commands to. The UI packages implement it on top of the Model's `CommandRegistry` with a
/// `CommandContext` for the menu's target (the clicked item or the selection).
@MainActor
public protocol MenuCommandSource: AnyObject {
    /// The state of `command` for the target.
    func state(for command: CommandID) -> MenuItemState
    /// Performs `command` for the target; `payload` identifies the chosen entry of a dynamic
    /// list. Returns `false` when the command could not run (accessibility actions report it).
    @discardableResult
    func perform(_ command: CommandID, payload: MenuPayload?) -> Bool
}

/// One entry a dynamic section contributes (Open With apps, Send To destinations, share
/// services, quick actions, recent folders …).
public enum DynamicMenuEntry {
    /// A regular item: performs the section's command with the payload.
    case item(DynamicMenuItem)
    /// A separator.
    case separator
    /// A section header (macOS 14 `NSMenuItem.sectionHeader`).
    case header(String)
    /// A ready-made AppKit item (the system share and Services items); used as is.
    case menuItem(NSMenuItem)
}

/// A regular entry of a dynamic section.
public struct DynamicMenuItem {
    /// The title.
    public var title: String
    /// The payload handed back to ``MenuCommandSource/perform(_:payload:)``.
    public var payload: MenuPayload
    /// The image (an app icon, a folder icon, an SF Symbol).
    public var image: NSImage?
    /// The check state.
    public var check: MenuItemState.Check
    /// Whether the entry can be chosen.
    public var isEnabled: Bool
    /// Bold title (the default app of Open With, "%@ (default)").
    public var isDefault: Bool
    /// The tooltip.
    public var toolTip: String?
    /// The ⌥ alternate ("Remove from List" on frequent folders); performs its own command.
    public var alternate: DynamicMenuAlternate?
    /// Children: the entry opens a submenu.
    public var children: [DynamicMenuEntry]

    /// An entry.
    public init(
        title: String, payload: MenuPayload, image: NSImage? = nil, check: MenuItemState.Check = .off, isEnabled: Bool = true,
        isDefault: Bool = false, toolTip: String? = nil, alternate: DynamicMenuAlternate? = nil, children: [DynamicMenuEntry] = []
    ) {
        self.title = title
        self.payload = payload
        self.image = image
        self.check = check
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.toolTip = toolTip
        self.alternate = alternate
        self.children = children
    }
}

/// The ⌥ alternate of a dynamic entry.
public struct DynamicMenuAlternate {
    /// The title shown while ⌥ is held.
    public var title: String
    /// The command it performs (with the entry's payload).
    public var command: CommandID

    /// An alternate.
    public init(title: String, command: CommandID) {
        self.title = title
        self.command = command
    }
}

/// The request a dynamic section answers when its menu opens.
public struct DynamicMenuRequest: Hashable, Sendable {
    /// The source of the section.
    public var source: MenuLayout.DynamicSource
    /// The command whose submenu or inline list holds the section.
    public var parentCommand: CommandID?
    /// The menu's target.
    public var target: ContextMenuTarget
    /// ⌥ was held when the menu opened (Send To lists the home subfolders, CMD-192).
    public var isOptionHeld: Bool

    /// A request.
    public init(source: MenuLayout.DynamicSource, parentCommand: CommandID?, target: ContextMenuTarget, isOptionHeld: Bool) {
        self.source = source
        self.parentCommand = parentCommand
        self.target = target
        self.isOptionHeld = isOptionHeld
    }
}

/// The closures that fill the dynamic sections of a context menu when their submenu opens
/// (CMD-190: no synchronous disk I/O while a menu opens; D-68: Services at the end).
///
/// A section without a closure is left out of the menu; a submenu that holds nothing else
/// (Services ▸ without a provider) is dropped with it. The named properties cover the sections
/// of Appendix A §5; ``providers`` accepts any other ``MenuLayout/DynamicSource``.
public struct ContextMenuDynamicSections {
    /// A section provider.
    public typealias Provider = @MainActor (DynamicMenuRequest) -> [DynamicMenuEntry]

    /// The providers by source.
    public var providers: [MenuLayout.DynamicSource: Provider]

    /// Sections from providers keyed by source.
    public init(providers: [MenuLayout.DynamicSource: Provider] = [:]) {
        self.providers = providers
    }

    /// Open With ▸: the apps for the selection, the default first.
    public var openWith: Provider? {
        get { providers[.openWithApps] }
        set { providers[.openWithApps] = newValue }
    }

    /// Share ▸: the sharing services (`NSSharingServicePicker.standardShareMenuItem` entries).
    public var share: Provider? {
        get { providers[.shareServices] }
        set { providers[.shareServices] = newValue }
    }

    /// Services ▸: the system services for the selection (placed at the end, D-68).
    public var services: Provider? {
        get { providers[.systemServices] }
        set { providers[.systemServices] = newValue }
    }

    /// Quick Actions ▸: Shortcuts quick actions, Automator workflows and custom actions.
    public var quickActions: Provider? {
        get { providers[.quickActions] }
        set { providers[.quickActions] = newValue }
    }

    /// Send To ▸ volumes (removable, ejectable and network volumes).
    public var sendToVolumes: Provider? {
        get { providers[.sendToVolumes] }
        set { providers[.sendToVolumes] = newValue }
    }

    /// Send To ▸ entries of the Send To folder; with ⌥ also the home subfolders (CMD-192).
    public var sendToEntries: Provider? {
        get { providers[.sendToEntries] }
        set { providers[.sendToEntries] = newValue }
    }

    /// The tag list (Tags ▸ submenus).
    public var tags: Provider? {
        get { providers[.tags] }
        set { providers[.tags] = newValue }
    }

    /// The provider of a source.
    public func provider(for source: MenuLayout.DynamicSource) -> Provider? { providers[source] }
}
