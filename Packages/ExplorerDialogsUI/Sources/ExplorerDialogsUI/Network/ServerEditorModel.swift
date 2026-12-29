import ExplorerCore
import ExplorerModel
import Foundation

/// The state of the editor of a server (SRV-006): the fields as typed, what they mean, and what
/// is wrong with them.
@MainActor
public final class ServerEditorModel {
    /// A field that can have a problem.
    public enum Field: Hashable, Sendable {
        case address
        case ways
        /// A detail of one way in.
        case way(UUID)
    }

    /// The request.
    public let request: ServerEditorRequest
    /// The address as typed.
    public private(set) var address: String
    /// The name; empty means the address.
    public private(set) var name: String
    /// What the server runs.
    public private(set) var system: ServerSystem
    /// The ways in, the default first.
    public private(set) var ways: [ServerWay]
    /// The group as typed or chosen.
    public var groupName: String
    /// Ports that are no numbers, as typed.
    private var invalidPorts: [UUID: String] = [:]
    /// The proposals of the system replace ways nobody touched.
    private var waysAreProposed: Bool
    private var nameIsProposed: Bool
    /// The passwords typed, by way.
    private var typedPasswords: [UUID: String] = [:]
    /// The saved passwords to delete.
    private var removedPasswords: Set<ServerPasswordKey> = []

    /// What the password field of a way shows (SRV-011).
    public enum PasswordState: Hashable, Sendable {
        /// A password belongs to a user, and there is none yet.
        case needsUser
        /// Nothing is saved.
        case empty
        /// The keychain has one for this user on this server.
        case saved
        /// A new one was typed.
        case typed
    }

    /// A model for `request`.
    public init(request: ServerEditorRequest) {
        self.request = request
        address = request.server.address
        name = request.server.name
        system = request.server.system
        ways = request.server.ways
        groupName = request.groupName
        waysAreProposed = request.isNew && request.server.address.isEmpty
        nameIsProposed = request.isNew && request.server.name.isEmpty
    }

    // MARK: Editing

    /// The address changed by typing: nothing else changes until it is complete.
    public func setAddress(_ text: String) { address = text }

    /// The address is complete (pasted, or the field was left): a link such as `smb://nas/photos`
    /// or `ssh://me@host:2222` fills in the other fields and leaves only its host here. A
    /// password in it is dropped. Returns whether fields changed.
    @discardableResult
    public func takeOverAddress() -> Bool {
        guard case .reading(let reading) = ServerAddressParser.parse(address) else { return false }
        let before = (address, name, system, ways)
        address = reading.host
        if nameIsProposed { name = reading.host }
        if let way = reading.way {
            if waysAreProposed {
                system = way.kind.likelySystem
                ways = [way]
                waysAreProposed = false
            } else if !ways.contains(where: { ServerEntry.isSame($0, way) }) {
                // A way of this kind without details of its own gets those of the address.
                if let index = ways.firstIndex(where: { $0.kind == way.kind && $0.sshAlias == nil && $0.userName == nil && $0.port == nil && $0.path.isEmpty }) {
                    var filled = way
                    filled.id = ways[index].id
                    ways[index] = filled
                } else {
                    ways.append(way)
                }
            }
        }
        return before != (address, name, system, ways)
    }

    /// Changes the name; an empty one is proposed from the address again.
    public func setName(_ text: String) {
        name = text
        nameIsProposed = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Chooses what the server runs; it proposes the ways in unless they were changed.
    public func setSystem(_ system: ServerSystem) {
        guard self.system != system else { return }
        self.system = system
        if waysAreProposed { ways = system.suggestedWays.map { ServerWay(kind: $0) } }
    }

    /// Adds a way in as the last one.
    public func addWay(_ kind: ServerWayKind) {
        waysAreProposed = false
        ways.append(ServerWay(kind: kind))
    }

    /// Removes a way in.
    public func removeWay(_ id: UUID) {
        waysAreProposed = false
        ways.removeAll { $0.id == id }
        invalidPorts[id] = nil
        typedPasswords[id] = nil
    }

    /// Moves a way in by one place; the first one is the default.
    public func moveWay(_ id: UUID, by offset: Int) {
        guard let index = ways.firstIndex(where: { $0.id == id }), ways.indices.contains(index + offset) else { return }
        waysAreProposed = false
        ways.swapAt(index, index + offset)
    }

    /// Changes the details of a way in.
    public func updateWay(_ id: UUID, _ body: (inout ServerWay) -> Void) {
        guard let index = ways.firstIndex(where: { $0.id == id }) else { return }
        waysAreProposed = false
        body(&ways[index])
    }

    /// The user name as typed; an empty one lets the other app ask.
    public func setUserName(_ text: String, way id: UUID) {
        let user = text.trimmingCharacters(in: .whitespaces)
        updateWay(id) { $0.userName = user.isEmpty ? nil : user }
    }

    /// The port as typed; an empty one means the usual port.
    public func setPort(_ text: String, way id: UUID) {
        let text = text.trimmingCharacters(in: .whitespaces)
        invalidPorts[id] = text.isEmpty || Int(text) != nil ? nil : text
        updateWay(id) { $0.port = Int(text) == $0.kind.defaultPort(isSecure: $0.isSecure) ? nil : Int(text) }
    }

    /// The port field of a way.
    public func portText(of way: ServerWay) -> String { invalidPorts[way.id] ?? way.port.map(String.init) ?? "" }

    /// The shared folder as typed, also with Windows separators.
    public func setPath(_ text: String, way id: UUID) {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\", with: "/").split(separator: "/")
        updateWay(id) { $0.path = parts.joined(separator: "/") }
    }

    // MARK: Passwords (SRV-011)

    /// The login of a way. While the address is typed there is none.
    private func passwordKey(of way: ServerWay) -> ServerPasswordKey? {
        guard case .reading(let reading) = ServerAddressParser.parse(address) else { return nil }
        return ServerPasswordKey(host: reading.host, way: way)
    }

    /// The state of the password field of a way.
    public func passwordState(of way: ServerWay) -> PasswordState {
        guard way.userName?.isEmpty == false else { return .needsUser }
        if typedPasswords[way.id] != nil { return .typed }
        guard let key = passwordKey(of: way), request.savedPasswords.contains(key), !removedPasswords.contains(key) else { return .empty }
        return .saved
    }

    /// The password typed for a way. A saved one is never read for the editor.
    public func passwordText(of way: ServerWay) -> String { typedPasswords[way.id] ?? "" }

    /// The password as typed; an empty field leaves a saved one as it is.
    public func setPassword(_ text: String, way id: UUID) {
        waysAreProposed = false
        typedPasswords[id] = text.isEmpty ? nil : text
    }

    /// Deletes the saved password of a way when the server is saved.
    public func removePassword(way id: UUID) {
        typedPasswords[id] = nil
        guard let way = ways.first(where: { $0.id == id }), let key = passwordKey(of: way) else { return }
        removedPasswords.insert(key)
    }

    /// The changes to the keychain, for the logins the server has now.
    private var passwordChanges: [ServerPasswordKey: ServerPasswordChange] {
        var changes: [ServerPasswordKey: ServerPasswordChange] = [:]
        for way in ways {
            guard let key = passwordKey(of: way) else { continue }
            if let password = typedPasswords[way.id].flatMap({ ServerPassword($0) }) {
                changes[key] = .save(password)
            } else if removedPasswords.contains(key), changes[key] == nil {
                changes[key] = .remove
            }
        }
        return changes
    }

    // MARK: Result

    /// What is wrong, per field.
    public var problems: [Field: ServerFieldProblem] {
        var problems: [Field: ServerFieldProblem] = [:]
        if case .problem(let problem) = ServerAddressParser.parse(address) { problems[.address] = problem }
        if !ways.contains(where: \.kind.isKnown) { problems[.ways] = .noWays }
        for way in ways {
            if invalidPorts[way.id] != nil { problems[.way(way.id)] = .invalidPort } else if let problem = ServerValidation.problem(of: way) { problems[.way(way.id)] = problem }
        }
        return problems
    }

    /// The first problem from top to bottom.
    public var firstProblem: (field: Field, problem: ServerFieldProblem)? {
        let problems = problems
        return ([.address, .ways] + ways.map { .way($0.id) }).lazy.compactMap { (field: Field) in problems[field].map { (field, $0) } }.first
    }

    /// The server to save, `nil` while something is wrong.
    public var result: ServerEditorResult? {
        takeOverAddress()
        guard problems.isEmpty else { return nil }
        var server = request.server
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        server.name = name.isEmpty ? address : name
        server.address = address
        server.system = system
        server.ways = ways
        return ServerEditorResult(server: server, groupName: groupName.trimmingCharacters(in: .whitespacesAndNewlines),
                                  passwordChanges: passwordChanges)
    }
}
