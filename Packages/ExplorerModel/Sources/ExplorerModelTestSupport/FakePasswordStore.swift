import ExplorerCore
import ExplorerSystem
import Foundation

/// An in-memory keychain: tests never touch the user's.
public nonisolated final class FakePasswordStore: DevicePasswordStoring, @unchecked Sendable {
    // @unchecked: every access goes through `lock`.
    private let lock = NSLock()
    private var items: [String: [String: DiskPassword]] = [:]
    private var failure: ExplorerError?

    /// An empty keychain.
    public init() {}

    /// Makes every call fail, like a locked keychain.
    public func setFailure(_ error: ExplorerError?) { lock.withLock { failure = error } }

    /// The passwords of the servers, by account.
    public var serverPasswords: [String: String] { lock.withLock { (items[DevicePasswordKeys.serverService] ?? [:]).mapValues(\.value) } }

    private func access<T>(_ body: () -> T) throws -> T {
        try lock.withLock {
            if let failure { throw failure }
            return body()
        }
    }

    public func password(service: String, account: String) throws -> DiskPassword? { try access { items[service]?[account] } }

    public func setPassword(_ password: DiskPassword, service: String, account: String, label: String) throws {
        try access { items[service, default: [:]][account] = password }
    }

    public func deletePassword(service: String, account: String) throws { try access { _ = items[service]?.removeValue(forKey: account) } }

    public func accounts(service: String) throws -> Set<String> { try access { Set((items[service] ?? [:]).keys) } }
}
