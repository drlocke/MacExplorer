import CryptoKit
import ExplorerCore
import Foundation
import Security

/// Stores passwords of encrypted disk images and APFS volumes in the Keychain when the user
/// checks "Remember password in my keychain" (DEV-024, DEV-035). Production:
/// ``KeychainPasswordStore``; tests inject an in-memory store and never touch the user's
/// Keychain.
public protocol DevicePasswordStoring: Sendable {
    /// The saved password, `nil` when none is saved.
    func password(service: String, account: String) throws -> DiskPassword?
    /// Saves or replaces a password.
    func setPassword(_ password: DiskPassword, service: String, account: String, label: String) throws
    /// Deletes a saved password (no error when none exists).
    func deletePassword(service: String, account: String) throws
    /// The accounts with a saved password. Reads names only, so the Keychain never asks.
    func accounts(service: String) throws -> Set<String>
}

/// Keychain service names and accounts of the device passwords.
public enum DevicePasswordKeys {
    /// Disk image passwords (account = hash of the image path, DEV-035).
    public static let diskImageService = "de.macexplorer.MacExplorer.diskimage"
    /// Encrypted APFS volume passwords (account = volume UUID, DEV-024).
    public static let volumeService = "de.macexplorer.MacExplorer.volume"
    /// Passwords of the servers in the list (account = `ServerPasswordKey`, SRV-011).
    public static let serverService = "de.macexplorer.MacExplorer.server"

    /// The account of a disk image: the SHA-256 (hex) of its standardized path, so the path
    /// itself is not stored in the Keychain item.
    public static func diskImageAccount(for url: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Generic-password Keychain items (`kSecClassGenericPassword`).
public struct KeychainPasswordStore: DevicePasswordStoring {
    public init() {}

    public func password(service: String, account: String) throws -> DiskPassword? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Self.error(status) }
        return DiskPassword(String(decoding: data, as: UTF8.self))
    }

    public func setPassword(_ password: DiskPassword, service: String, account: String, label: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [kSecValueData as String: Data(password.value.utf8), kSecAttrLabel as String: label]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            for (key, value) in attributes { item[key] = value }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Self.error(status) }
    }

    public func deletePassword(service: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error(status) }
    }

    public func accounts(service: String) throws -> Set<String> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw Self.error(status) }
        return Set(((result as? [[String: Any]]) ?? []).compactMap { $0[kSecAttrAccount as String] as? String })
    }

    static func error(_ status: OSStatus) -> ExplorerError {
        let message = SecCopyErrorMessageString(status, nil) as String?
        return ExplorerError(status == errSecUserCanceled ? .cancelled : .accessDenied, domain: NSOSStatusErrorDomain, code: Int(status),
                             underlyingDescription: message)
    }
}

/// The Keychain items MacExplorer created itself: the remembered passwords of disk images,
/// encrypted volumes and the servers of the list (``DevicePasswordKeys``). The uninstall flow
/// (DialogsUI) and the headless `--reset-integration` (``IntegrationReset``'s `keychainCleaner`)
/// share this cleanup. Network passwords saved in the macOS dialog are shared with Finder and are never removed here.
public struct MacExplorerKeychain: Sendable {
    /// Deletes the items matching a query and returns the status (`SecItemDelete`; tests inject a
    /// fake and never touch the user's Keychain).
    public typealias Deleting = @Sendable ([String: String]) -> OSStatus

    /// The Keychain services of MacExplorer's generic-password items.
    public static let services = [DevicePasswordKeys.diskImageService, DevicePasswordKeys.volumeService, DevicePasswordKeys.serverService]

    private let delete: Deleting

    /// The items in the user's Keychain (`delete` defaults to `SecItemDelete`).
    public init(delete: @escaping Deleting = MacExplorerKeychain.systemDelete) {
        self.delete = delete
    }

    /// Removes every item of ``services`` and returns how many were removed. Stops at the first
    /// error other than "not found" (for example a locked Keychain the user did not unlock).
    @discardableResult
    public func removeAllItems() throws(ExplorerError) -> Int {
        var removed = 0
        for service in Self.services {
            // One `SecItemDelete` may remove only one match in a file-based keychain, so it
            // repeats until nothing matches (bounded, in case an item cannot be removed).
            for _ in 0..<1_000 {
                let status = delete([kSecClass as String: kSecClassGenericPassword as String, kSecAttrService as String: service])
                if status == errSecItemNotFound { break }
                guard status == errSecSuccess else { throw KeychainPasswordStore.error(status) }
                removed += 1
            }
        }
        return removed
    }

    /// The cleanup as ``IntegrationReset``'s `keychainCleaner`.
    public var cleaner: @Sendable () async throws -> Void {
        { [self] in _ = try removeAllItems() }
    }

    /// `SecItemDelete` on the user's Keychain.
    public static let systemDelete: Deleting = { query in
        SecItemDelete(query as CFDictionary)
    }
}
