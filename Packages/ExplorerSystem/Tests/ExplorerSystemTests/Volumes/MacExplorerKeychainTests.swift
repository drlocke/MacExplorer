import ExplorerCore
import Foundation
import Security
import Synchronization
import Testing
@testable import ExplorerSystem

/// MacExplorer's own Keychain items (MAC-G076, D-70): the cleanup shared by the uninstall flow
/// and `--reset-integration`. A fake deletes; the user's Keychain is never touched.
@Suite(.timeLimit(.minutes(3)))
struct MacExplorerKeychainTests {
    /// A fake Keychain holding a number of items per service.
    final class FakeKeychain: Sendable {
        private let items: Mutex<[String: Int]>
        private let failure: OSStatus?
        private let queries = Mutex<[[String: String]]>([])

        init(items: [String: Int], failure: OSStatus? = nil) {
            self.items = Mutex(items)
            self.failure = failure
        }

        var recorded: [[String: String]] { queries.withLock { $0 } }
        var remaining: [String: Int] { items.withLock { $0 } }

        var delete: MacExplorerKeychain.Deleting {
            { [self] query in
                queries.withLock { $0.append(query) }
                if let failure { return failure }
                let service = query[kSecAttrService as String] ?? ""
                return items.withLock { items in
                    guard let count = items[service], count > 0 else { return errSecItemNotFound }
                    items[service] = count - 1
                    return errSecSuccess
                }
            }
        }
    }

    @Test func removesEveryItemOfBothServicesOneMatchAtATime() throws {
        let keychain = FakeKeychain(items: [DevicePasswordKeys.diskImageService: 3, DevicePasswordKeys.volumeService: 1, "com.other.app": 2])
        let removed = try MacExplorerKeychain(delete: keychain.delete).removeAllItems()
        #expect(removed == 4)
        #expect(keychain.remaining[DevicePasswordKeys.diskImageService] == 0)
        #expect(keychain.remaining[DevicePasswordKeys.volumeService] == 0)
        #expect(keychain.remaining["com.other.app"] == 2, "other apps' items stay")
        #expect(keychain.recorded.allSatisfy { $0[kSecClass as String] == kSecClassGenericPassword as String })
        #expect(Set(keychain.recorded.compactMap { $0[kSecAttrService as String] }) == Set(MacExplorerKeychain.services))
    }

    @Test func aKeychainErrorStopsTheCleanup() async throws {
        let keychain = FakeKeychain(items: [DevicePasswordKeys.diskImageService: 1], failure: errSecAuthFailed)
        let cleanup = MacExplorerKeychain(delete: keychain.delete)
        #expect(throws: ExplorerError.self) { try cleanup.removeAllItems() }
        #expect(keychain.recorded.count == 1)
        await #expect(throws: ExplorerError.self) { try await cleanup.cleaner() }
    }

    @Test func anEmptyKeychainIsFine() throws {
        let keychain = FakeKeychain(items: [:])
        #expect(try MacExplorerKeychain(delete: keychain.delete).removeAllItems() == 0)
        #expect(keychain.recorded.count == MacExplorerKeychain.services.count)
    }
}
