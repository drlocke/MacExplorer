import Foundation

/// The servers and groups in the user's order (SRV-001).
public struct ServerList: Hashable, Sendable {
    /// The groups in order.
    public var groups: [ServerGroup]
    /// Every server; the order counts within a group and among the servers without one.
    public var servers: [ServerEntry]

    /// A list.
    public init(groups: [ServerGroup] = [], servers: [ServerEntry] = []) {
        self.groups = groups
        self.servers = servers
    }

    /// Whether there is nothing to show.
    public var isEmpty: Bool { groups.isEmpty && servers.isEmpty }

    /// A server by identity.
    public func server(_ id: UUID) -> ServerEntry? { servers.first { $0.id == id } }
    /// A group by identity.
    public func group(_ id: UUID) -> ServerGroup? { groups.first { $0.id == id } }
    /// The group of a server; a group that no longer exists counts as none.
    public func groupID(of server: ServerEntry) -> UUID? { server.groupID.flatMap { group($0)?.id } }

    /// The servers of a group in order, or those without a group.
    public func servers(in groupID: UUID?) -> [ServerEntry] { servers.filter { self.groupID(of: $0) == groupID } }

    /// Every server as listed: the groups in order, then the servers without a group.
    public var serversInOrder: [ServerEntry] { groups.flatMap { servers(in: $0.id) } + servers(in: nil) }

    // MARK: Changing

    /// Replaces the server with the same identity, or adds it at the end of its group.
    public mutating func save(_ server: ServerEntry) {
        if let index = servers.firstIndex(where: { $0.id == server.id }) { servers[index] = server } else { servers.append(server) }
    }

    /// The group with a name (upper and lower case count as equal), created at the end when
    /// there is none; `nil` for an empty name.
    @discardableResult
    public mutating func groupID(named name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let group = groups.first(where: { $0.name.compare(name, options: [.caseInsensitive]) == .orderedSame }) { return group.id }
        let group = ServerGroup(name: name)
        groups.append(group)
        return group.id
    }

    /// Moves a server to `index` among the servers of a group (`nil`: without a group); without
    /// an index to the end.
    public mutating func moveServer(_ id: UUID, toGroup groupID: UUID?, at index: Int? = nil) {
        guard let position = servers.firstIndex(where: { $0.id == id }) else { return }
        var siblings = servers(in: groupID).map(\.id)
        var target = min(index ?? siblings.count, siblings.count)
        if let old = siblings.firstIndex(of: id) {
            siblings.remove(at: old)
            if index != nil, old < target { target -= 1 }
            target = min(target, siblings.count)
        }
        var server = servers.remove(at: position)
        server.groupID = groupID
        if target < siblings.count, let before = servers.firstIndex(where: { $0.id == siblings[target] }) {
            servers.insert(server, at: before)
        } else if let last = siblings.last, let after = servers.firstIndex(where: { $0.id == last }) {
            servers.insert(server, at: after + 1)
        } else {
            servers.append(server)
        }
    }

    /// Moves a group to `index` in the order of the groups before the move.
    public mutating func moveGroup(_ id: UUID, to index: Int) {
        guard let old = groups.firstIndex(where: { $0.id == id }) else { return }
        let group = groups.remove(at: old)
        groups.insert(group, at: min(max(0, old < index ? index - 1 : index), groups.count))
    }

    /// Removes a server.
    public mutating func removeServer(_ id: UUID) { servers.removeAll { $0.id == id } }

    /// Removes a group. Its servers go with it, or stay in the list without a group.
    public mutating func removeGroup(_ id: UUID, keepingServers: Bool) {
        if keepingServers {
            for index in servers.indices where servers[index].groupID == id { servers[index].groupID = nil }
        } else {
            servers.removeAll { $0.groupID == id }
        }
        groups.removeAll { $0.id == id }
    }

    /// A name no other server has: "web1", "web1 (2)" …
    public func uniqueName(_ name: String) -> String {
        let taken = Set(servers.map { $0.name.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        return (2...).lazy.map { "\(name) (\($0))" }.first { !taken.contains($0.lowercased()) } ?? name
    }

    // MARK: Undo

    /// What turns this list into `other`, limited to the entries that differ. Applying it later
    /// leaves every other entry as it is then.
    public func changes(to other: ServerList) -> ServerListChange {
        var change = ServerListChange()
        for id in Set(servers.map(\.id)).union(other.servers.map(\.id)) where server(id) != other.server(id) { change.servers[id] = .some(other.server(id)) }
        for id in Set(groups.map(\.id)).union(other.groups.map(\.id)) where group(id) != other.group(id) { change.groups[id] = .some(other.group(id)) }
        if servers.map(\.id) != other.servers.map(\.id) { change.serverOrder = other.servers.map(\.id) }
        if groups.map(\.id) != other.groups.map(\.id) { change.groupOrder = other.groups.map(\.id) }
        return change
    }

    /// Applies a change.
    public mutating func apply(_ change: ServerListChange) {
        for (id, server) in change.servers {
            servers.removeAll { $0.id == id && server == nil }
            if let server { save(server) }
        }
        for (id, group) in change.groups {
            guard let group else {
                groups.removeAll { $0.id == id }
                continue
            }
            if let index = groups.firstIndex(where: { $0.id == id }) { groups[index] = group } else { groups.append(group) }
        }
        if let order = change.serverOrder { servers = Self.arranged(servers, by: order) }
        if let order = change.groupOrder { groups = Self.arranged(groups, by: order) }
    }

    /// The elements in the order of `ids`; elements added since stay behind their predecessor.
    private static func arranged<Element: Identifiable>(_ elements: [Element], by ids: [Element.ID]) -> [Element] {
        var result = ids.compactMap { id in elements.first { $0.id == id } }
        let known = Set(ids)
        for (index, element) in elements.enumerated() where !known.contains(element.id) {
            let predecessor = index > 0 ? result.firstIndex { $0.id == elements[index - 1].id } : nil
            result.insert(element, at: predecessor.map { $0 + 1 } ?? 0)
        }
        return result
    }
}

/// The identities of the list's entries where items are listed: the overview page, the
/// navigation pane and the menus.
public enum ServerListIDs {
    /// The identity of a server.
    public static func server(_ id: UUID) -> ItemID { ItemID(rawValue: "virtual:server:" + id.uuidString) }
    /// The identity of a group.
    public static func group(_ id: UUID) -> ItemID { ItemID(rawValue: "virtual:serverGroup:" + id.uuidString) }
}

/// The entries and orders one step changed, for Undo and Redo (SRV-010).
public struct ServerListChange: Hashable, Sendable {
    /// The servers after the change, `nil` for removed ones.
    public var servers: [UUID: ServerEntry?] = [:]
    /// The groups after the change, `nil` for removed ones.
    public var groups: [UUID: ServerGroup?] = [:]
    /// The order of the servers, when it changed.
    public var serverOrder: [UUID]?
    /// The order of the groups, when it changed.
    public var groupOrder: [UUID]?

    /// No change.
    public init() {}

    /// Nothing changed.
    public var isEmpty: Bool { servers.isEmpty && groups.isEmpty && serverOrder == nil && groupOrder == nil }
}
