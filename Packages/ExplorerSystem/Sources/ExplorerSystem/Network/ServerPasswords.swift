import ExplorerCore
import Foundation

/// The saved passwords of the servers in the list (SRV-011): generic-password items of MacExplorer
/// in the user's login keychain, one per login (``ServerPasswordKey``). The list itself only knows
/// the user names. Every call runs on an own queue, because the Keychain can ask the user.
public struct ServerPasswords: Sendable {
    private let store: any DevicePasswordStoring
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.serverpasswords")

    /// Tests inject an in-memory store and never touch the user's Keychain.
    public init(store: any DevicePasswordStoring = KeychainPasswordStore()) {
        self.store = store
    }

    /// The saved password; `nil` when there is none or the user did not allow reading it, so the
    /// login asks as it does without one.
    public func password(for key: ServerPasswordKey) async -> ServerPassword? {
        let store = store
        return await queue.perform {
            do {
                return try store.password(service: DevicePasswordKeys.serverService, account: key.account).flatMap { ServerPassword($0.value) }
            } catch {
                Log.system.info("Reading a saved server password failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
                return nil
            }
        }
    }

    /// The saved password of an address with a user (`smb://alex@nas/media`).
    public func password(forAddress url: URL) async -> ServerPassword? {
        guard let key = ServerPasswordKey(address: url) else { return nil }
        return await password(for: key)
    }

    /// Those of `keys` that have a saved password. Never asks the user.
    public func saved(among keys: Set<ServerPasswordKey>) async -> Set<ServerPasswordKey> {
        guard !keys.isEmpty else { return [] }
        let store = store
        let accounts = await queue.perform { (try? store.accounts(service: DevicePasswordKeys.serverService)) ?? [] }
        return keys.filter { accounts.contains($0.account) }
    }

    /// Saves and deletes passwords; stops at the first error.
    public func apply(_ changes: [ServerPasswordKey: ServerPasswordChange]) async throws {
        guard !changes.isEmpty else { return }
        let store = store
        try await queue.run {
            for (key, change) in changes {
                switch change {
                case .save(let password):
                    try store.setPassword(DiskPassword(password.value), service: DevicePasswordKeys.serverService, account: key.account,
                                          label: "MacExplorer: \(key.user)@\(key.host)") // lint:allow the item's name in Keychain Access
                case .remove:
                    try store.deletePassword(service: DevicePasswordKeys.serverService, account: key.account)
                }
            }
        }
    }
}
