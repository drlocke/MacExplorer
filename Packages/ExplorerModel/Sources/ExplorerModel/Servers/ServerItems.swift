import ExplorerCore
import Foundation

/// What a server command acts on.
public nonisolated enum ServerTarget: Hashable, Sendable {
    /// A server.
    case server(UUID)
    /// One way into a server.
    case way(UUID, server: UUID)
    /// A group.
    case group(UUID)

    /// The context menu of the target.
    public var menuKind: ContextMenuLayout.TargetKind {
        switch self {
        case .server: .server
        case .way: .serverWay
        case .group: .serverGroup
        }
    }
}

/// The items of servers, groups and ways in: the overview lists them, and the commands find the
/// clicked entry through them.
public nonisolated enum ServerItems {
    /// The item of a server; opening it connects over its default way.
    public static func item(for server: ServerEntry) -> FileItem {
        VirtualItems.item(id: ServerListIDs.server(server.id), target: .server(server.id, way: nil), name: server.name, symbolName: server.system.symbolName,
                          typeDescription: server.system.title)
    }

    /// The item of one way in; opening it connects over this way.
    public static func item(for way: ServerWay, of server: ServerEntry) -> FileItem {
        VirtualItems.item(id: VirtualItems.id("serverWay", way.id.uuidString), target: .server(server.id, way: way.id), name: server.title(of: way),
                          symbolName: way.kind.symbolName, typeDescription: way.kind.detailedTitle)
    }

    /// The item of a group; opening it shows its overview.
    public static func item(for group: ServerGroup) -> FileItem {
        VirtualItems.item(id: ServerListIDs.group(group.id), target: .location(.servers(group: group.id)), name: group.name, symbolName: "folder")
    }

    /// The entry an item stands for.
    public static func target(of item: FileItem) -> ServerTarget? {
        guard VirtualItems.isVirtual(item) else { return nil }
        return switch VirtualItems.target(of: item) {
        case .server(let server, way: nil)?: .server(server)
        case .server(let server, way: let way?)?: .way(way, server: server)
        case .location(.servers(group: let group?))?: .group(group)
        default: nil
        }
    }
}
