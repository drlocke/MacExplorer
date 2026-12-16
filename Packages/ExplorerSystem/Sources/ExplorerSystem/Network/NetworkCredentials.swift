import ExplorerCore
import Foundation
import Security

/// A saved server password in the Keychain (`kSecClassInternetPassword`, DEV-046). Only the
/// attributes are read, never the password data.
public struct SavedServerCredential: Sendable, Hashable {
    /// `kSecAttrServer`.
    public var server: String
    /// `kSecAttrAccount`.
    public var account: String
    /// `kSecAttrProtocol` ("smb ", "http", "htps", "ftp ").
    public var protocolCode: String?
}

/// Keychain access for server passwords. Production: ``KeychainInternetPasswords``; tests
/// inject a fake and never touch the user's Keychain.
public protocol InternetPasswordKeychain: Sendable {
    /// The saved items for a server (attributes only).
    func items(server: String, protocolCode: String?) throws -> [SavedServerCredential]
    /// Deletes the items for a server (and account, when given); returns how many were deleted.
    func delete(server: String, account: String?, protocolCode: String?) throws -> Int
}

/// The Keychain internet-password items.
public struct KeychainInternetPasswords: InternetPasswordKeychain {
    public init() {}

    public func items(server: String, protocolCode: String?) throws -> [SavedServerCredential] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword, kSecAttrServer as String: server,
            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        if let protocolCode { query[kSecAttrProtocol as String] = protocolCode }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw KeychainPasswordStore.error(status) }
        let items = (result as? [[String: Any]]) ?? []
        return items.map { item in
            SavedServerCredential(server: item[kSecAttrServer as String] as? String ?? server,
                                  account: item[kSecAttrAccount as String] as? String ?? "",
                                  protocolCode: item[kSecAttrProtocol as String] as? String)
        }
    }

    public func delete(server: String, account: String?, protocolCode: String?) throws -> Int {
        let existing = try items(server: server, protocolCode: protocolCode).filter { account == nil || $0.account == account }
        var deleted = 0
        for item in existing {
            var query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword, kSecAttrServer as String: item.server, kSecAttrAccount as String: item.account,
            ]
            if let code = item.protocolCode { query[kSecAttrProtocol as String] = code }
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecSuccess { deleted += 1 } else if status != errSecItemNotFound { throw KeychainPasswordStore.error(status) }
        }
        return deleted
    }
}

/// "Forget Password…" of a mapping (DEV-046, `network.forgetPassword`).
public struct NetworkCredentials: Sendable {
    private let keychain: any InternetPasswordKeychain

    public init(keychain: any InternetPasswordKeychain = KeychainInternetPasswords()) {
        self.keychain = keychain
    }

    /// The `kSecAttrProtocol` code of a URL scheme.
    public static func protocolCode(forScheme scheme: String) -> String? {
        switch scheme.lowercased() {
        case "smb", "cifs": kSecAttrProtocolSMB as String
        case "http": kSecAttrProtocolHTTP as String
        case "https": kSecAttrProtocolHTTPS as String
        case "ftp": kSecAttrProtocolFTP as String
        case "afp": kSecAttrProtocolAFP as String
        default: nil
        }
    }

    /// Whether a password is saved for the server of a URL (the menu item is enabled only then).
    public func hasSavedPassword(for url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false) else { return false }
        let items = (try? keychain.items(server: host, protocolCode: url.scheme.flatMap(Self.protocolCode(forScheme:)))) ?? []
        let user = url.user(percentEncoded: false)
        return items.contains { user == nil || $0.account == user }
    }

    /// Deletes the saved password(s) for the server of a URL; returns the number removed.
    @discardableResult
    public func forgetPassword(for url: URL) throws -> Int {
        guard let host = url.host(percentEncoded: false) else { return 0 }
        return try keychain.delete(server: host, account: url.user(percentEncoded: false),
                                   protocolCode: url.scheme.flatMap(Self.protocolCode(forScheme:)))
    }

    /// "Forget Password…".
    public static var forgetPasswordTitle: String { loc("network.forgetPassword.title") }
    /// "Delete the saved password for “server”? You'll be asked for it the next time you connect."
    public static func forgetPasswordConfirmation(server: String) -> String { loc("network.forgetPassword.confirm \(server)") }
    /// [Forget Password] (destructive).
    public static var forgetPasswordButtonTitle: String { loc("network.forgetPassword.button") }
    /// "Connect As…".
    public static var connectAsTitle: String { loc("network.host.connectAs") }
}
