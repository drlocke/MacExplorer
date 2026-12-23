import ExplorerCore
import ExplorerSystem
import Foundation

/// A section of the navigation pane (PANE-002 headings style).
public nonisolated enum NavigationSection: String, Hashable, Sendable, CaseIterable {
    case cloud, workspaces, quickAccess, servers, locations, tags

    /// "Cloud", "Quick access", "Locations", "Tags" / „Cloud“, „Schnellzugriff“, „Orte“, „Tags“.
    public var title: String {
        switch self {
        case .cloud: loc("navigationPane.section.cloud")
        case .workspaces: loc("navigationPane.section.workspaces")
        case .quickAccess: loc("navigationPane.section.quickAccess")
        case .servers: loc("navigationPane.section.servers")
        case .locations: loc("navigationPane.section.locations")
        case .tags: loc("navigationPane.section.tags")
        }
    }
}

/// What a navigation-pane row is.
public nonisolated enum NavigationNodeKind: Hashable, Sendable {
    /// A non-selectable separator row.
    case separator
    /// A collapsible section heading (headings style).
    case heading(NavigationSection)
    /// Home.
    case home
    /// Gallery.
    case gallery
    /// The Quick access node of the Windows 10 layout (pins, then frequent folders).
    case quickAccessGroup
    /// iCloud Drive or a File Provider domain.
    case cloudRoot
    /// A Quick access pin.
    case pin
    /// A frequent folder under the Windows 10 Quick access node.
    case frequentFolder
    /// This Mac.
    case thisMac
    /// A volume (under This Mac, or a removable drive at the top level).
    case volume
    /// A camera or phone.
    case device
    /// The system root `/` (PANE-010).
    case systemRoot
    /// Network.
    case network
    /// A computer under Network.
    case networkHost
    /// A share of a computer.
    case networkShare
    /// Libraries.
    case libraries
    /// One library.
    case library
    /// The Tags group.
    case tags
    /// A tag.
    case tag
    /// "All Tags…".
    case allTags
    /// A saved workspace (TAB-085).
    case workspace
    /// "Save Current Tabs" at the end of the workspaces.
    case saveWorkspace
    /// A group of servers; a click shows its overview (SRV-001).
    case serverGroup
    /// A server; a click connects over its default way in.
    case server
    /// One way into a server.
    case serverWay
    /// "New Server…" while the list is empty.
    case newServer
    /// Trash.
    case trash
    /// A folder below a root.
    case folder
    /// An archive browsed as a folder, or a folder inside it.
    case archive
    /// The Desktop root of Show All Folders (PANE-013).
    case desktopRoot
    /// The System Settings leaf of Show All Folders.
    case systemSettings
}

/// Where items dropped on a node go (the UI builds the `DropTarget` with its volume facts).
public nonisolated enum NavigationDropDestination: Hashable, Sendable {
    /// Into a folder (folders, pins, volumes, cloud roots, mounted shares).
    case folder(URL)
    /// Move to Trash (⌥: Delete Permanently…).
    case trash
    /// Apply a tag (MAC-G021).
    case tag(TagRef)
    /// Refused (Home, Gallery, This Mac, Network, Libraries, archives, devices …).
    case refuse
}

/// What the commands may do with a node (PANE-025, PANE-029 … PANE-039).
public nonisolated struct NavigationNodeCapabilities: Hashable, Sendable {
    /// Rename in place (volumes rename their label).
    public var canRename = false
    /// Move to Trash and Delete Permanently.
    public var canMoveToTrash = false
    /// Cut (not on pins, PANE-030).
    public var canCut = false
    /// Copy the folder itself.
    public var canCopy = false
    /// Paste Into Folder and New Folder inside it.
    public var canPaste = false
    /// Drag the node out (real folders and volumes, PANE-039).
    public var canDrag = false
    /// Pin to Quick Access.
    public var canPin = false
    /// Unpin from Quick Access (pins).
    public var canUnpin = false
    /// Eject (removable, disk image and network volumes).
    public var canEject = false

    /// Capabilities.
    public init(canRename: Bool = false, canMoveToTrash: Bool = false, canCut: Bool = false, canCopy: Bool = false, canPaste: Bool = false,
                canDrag: Bool = false, canPin: Bool = false, canUnpin: Bool = false, canEject: Bool = false) {
        self.canRename = canRename
        self.canMoveToTrash = canMoveToTrash
        self.canCut = canCut
        self.canCopy = canCopy
        self.canPaste = canPaste
        self.canDrag = canDrag
        self.canPin = canPin
        self.canUnpin = canUnpin
        self.canEject = canEject
    }
}

/// One row of the navigation pane.
///
/// Opening a node: when ``location`` is set the tab navigates there (``OpenIntentResolver``
/// with `.navigationPane`); otherwise ``item`` opens through
/// ``OpenIntentResolver/open(_:gesture:surface:modifiers:in:)`` (saved-search pins, unmounted
/// shares and mappings mount first, the System Settings leaf launches).
public nonisolated struct NavigationNode: Hashable, Sendable, Identifiable {
    /// The stable identity (children: the parent's identity plus `/<name>`).
    public var id: String
    /// What the row is.
    public var kind: NavigationNodeKind
    /// The label.
    public var title: String
    /// The item commands act on (the folder, the volume, or a virtual item).
    public var item: FileItem
    /// The SF Symbol (known locations; `nil`: the icon service draws the folder icon).
    public var symbolName: String?
    /// The colour of a tag row.
    public var tagColor: TagColor?
    /// Where a click navigates (`nil`: open ``item``).
    public var location: Location?
    /// Whether the row shows a disclosure triangle.
    public var isExpandable: Bool
    /// The dimmed trailing pin glyph (pins).
    public var isPinned = false
    /// `false` for a pin whose target is missing (dimmed with a warning badge, PANE-006).
    public var isAvailable = true
    /// The inline ⏏ button (PANE-008).
    public var isEjectable = false
    /// Connection state (disconnected mappings, mounted shares).
    public var status: VirtualItemStatus?
    /// The tooltip (full path, capacity, missing-pin path).
    public var toolTip: String?
    /// The VoiceOver label (name plus pin, eject and availability state; PANE-038).
    public var accessibilityLabel: String
    /// The pin of a pin row.
    public var pinID: UUID?
    /// The workspace of a workspace row.
    public var workspaceID: UUID?
    /// The entry of a server, group or way row.
    public var serverTarget: ServerTarget?
    /// What the last check found out about a server, `nil` before the first one (SRV-008).
    public var reachability: ServerReachability?
    /// Where drops go.
    public var dropDestination: NavigationDropDestination = .refuse
    /// What the commands may do.
    public var capabilities = NavigationNodeCapabilities()

    /// A node (``NavigationTreeModel`` builds the tree's nodes; the navigation pane's tests and
    /// previews build their own). The accessibility label defaults to the title.
    public init(id: String, kind: NavigationNodeKind, title: String, item: FileItem, symbolName: String? = nil, tagColor: TagColor? = nil,
                location: Location? = nil, isExpandable: Bool, isPinned: Bool = false, isAvailable: Bool = true, isEjectable: Bool = false,
                status: VirtualItemStatus? = nil, toolTip: String? = nil, accessibilityLabel: String? = nil, pinID: UUID? = nil,
                dropDestination: NavigationDropDestination = .refuse, capabilities: NavigationNodeCapabilities = NavigationNodeCapabilities()) {
        self.id = id
        self.kind = kind
        self.title = title
        self.item = item
        self.symbolName = symbolName
        self.tagColor = tagColor
        self.location = location
        self.isExpandable = isExpandable
        self.isPinned = isPinned
        self.isAvailable = isAvailable
        self.isEjectable = isEjectable
        self.status = status
        self.toolTip = toolTip
        self.accessibilityLabel = accessibilityLabel ?? title
        self.pinID = pinID
        self.dropDestination = dropDestination
        self.capabilities = capabilities
    }

    /// Whether the row can be selected (separators and headings cannot).
    public var isSelectable: Bool {
        switch kind {
        case .separator, .heading: false
        default: true
        }
    }

    /// The real folder of the row (drag source, Quick Look, Copy as Path), `nil` for virtual rows.
    public var folderURL: URL? { VirtualItems.isVirtual(item) || kind == .archive ? nil : item.url }
}

/// The items of workspace rows: commands find the clicked workspace through them.
public nonisolated enum WorkspaceItems {
    private static let prefix = "virtual:workspace:"

    /// The virtual item of a workspace.
    public static func item(for workspace: Workspace) -> FileItem {
        VirtualItems.item(id: VirtualItems.id("workspace", workspace.id.uuidString), target: nil, name: workspace.name, symbolName: workspace.symbolName)
    }

    /// The workspace an item stands for.
    public static func workspaceID(of item: FileItem) -> UUID? {
        guard item.id.rawValue.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(item.id.rawValue.dropFirst(prefix.count)))
    }
}

/// What changed in a ``NavigationTreeModel``.
public nonisolated enum NavigationTreeChange: Hashable, Sendable {
    /// The root rows changed.
    case roots
    /// The children of a node changed; renamed children keep selection and expansion.
    case children(parentID: String, renamed: [NavigationRename])
    /// Attributes of nodes changed (disclosure triangles after probes, capacity, icons).
    case nodes([String])
    /// The expansion changed programmatically (reveal, tab switch, drag collapse).
    case expansion
}

/// A renamed child row.
public nonisolated struct NavigationRename: Hashable, Sendable {
    /// The old identity.
    public var from: String
    /// The new identity.
    public var to: String
}
