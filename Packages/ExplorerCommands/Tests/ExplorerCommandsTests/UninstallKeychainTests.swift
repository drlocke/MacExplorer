import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Security
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCommands

/// D-70, MAC-G076: Help ▸ Uninstall MacExplorer… with "Also remove my data" removes the passwords
/// MacExplorer saved in the Keychain itself (disk image and volume passwords) and nothing else;
/// network passwords are shared with Finder and stay. Everything runs over fakes: no Launch
/// Services, privacy, login item, preference or Keychain change reaches the system.
@Suite(.timeLimit(.minutes(3))) struct UninstallKeychainTests {
    /// Records the queries of `SecItemDelete` and answers like a Keychain with `items` per service.
    nonisolated final class FakeKeychain: @unchecked Sendable {
        // @unchecked: every access goes through `lock`.
        private let lock = NSLock()
        private var remaining: [String: Int]
        private var recorded: [[String: String]] = []

        init(items: [String: Int]) {
            remaining = items
        }

        var queries: [[String: String]] { lock.withLock { recorded } }

        var keychain: MacExplorerKeychain {
            MacExplorerKeychain { [self] query in
                lock.withLock {
                    recorded.append(query)
                    guard let service = query[kSecAttrService as String], let count = remaining[service], count > 0 else { return errSecItemNotFound }
                    remaining[service] = count - 1
                    return errSecSuccess
                }
            }
        }
    }

    nonisolated struct NoRegistration: ServiceRegistrationControlling {
        func unregisterLoginItem() async throws -> Bool { false }
        func unregisterHelper(plistName: String) async throws -> Bool { false }
    }

    nonisolated struct NoDynamicServices: DynamicServicesUpdating {
        func updateDynamicServices() async {}
    }

    nonisolated final class MemoryPreferences: SystemPreferencesStore, @unchecked Sendable {
        func value(forKey key: String, in domain: PreferenceDomain) -> Any? { nil }
        func setValue(_ value: Any?, forKey key: String, in domain: PreferenceDomain) {}
        func synchronize(_ domain: PreferenceDomain) -> Bool { true }
    }

    /// Launch Services without a folder handler; changes and the Trash are not performed.
    nonisolated struct InertWorkspace: WorkspaceClient {
        func applicationURL(toOpen url: URL) -> URL? { nil }
        func applicationURLs(toOpen url: URL) -> [URL] { [] }
        func applicationURL(toOpen contentType: UTType) -> URL? { nil }
        func applicationURLs(toOpen contentType: UTType) -> [URL] { [] }
        func applicationURL(bundleIdentifier: String) -> URL? { nil }
        func setDefaultApplication(at applicationURL: URL, toOpen contentType: UTType) async throws {}
        func setDefaultApplication(at applicationURL: URL, toOpenFileAt url: URL) async throws {}
        func setDefaultApplication(at applicationURL: URL, toOpenURLsWithScheme scheme: String) async throws {}
        func open(_ urls: [URL], withApplicationAt applicationURL: URL, options: AppOpenOptions) async throws {}
        func openApplication(at applicationURL: URL, options: AppOpenOptions) async throws {}
        func open(_ url: URL) -> Bool { false }
        func recycle(_ urls: [URL]) async throws -> [URL: URL] { [:] }
    }

    /// The live tool services over an uninstall reset whose system steps are fakes.
    private func services(keychain: MacExplorerKeychain, in temp: TemporaryDirectory) throws -> LiveToolServices {
        let home = try temp.createFolder("Home")
        let temporary = try temp.createFolder("Temp")
        let app = try temp.createFolder("MacExplorer.app")
        let identity = AppIdentity(bundleURL: app, bundleIdentifier: "de.macexplorer.MacExplorer", buildVersion: "1")
        let workspace = InertWorkspace()
        let viewer = DefaultFileViewerService(identity: identity, workspace: workspace, preferences: MemoryPreferences(), dynamicServices: NoDynamicServices(),
                                              finderURL: temp.url("Finder.app"), isReadOnlyVolume: { _ in false },
                                              roleHandlerFallback: { _, _ in noErr })
        let reset = IntegrationReset(identity: identity, defaultViewer: viewer, registration: NoRegistration(), processRunner: RecordingCommandRunner(),
                                     dynamicServices: NoDynamicServices(), workspace: workspace, homeDirectory: home, temporaryDirectory: temporary,
                                     keychainCleaner: keychain.cleaner)
        return LiveToolServices(homeDirectory: home, folderActionsSetupPath: temp.url("none").path, reset: reset)
    }

    @Test func removingMyDataAlsoRemovesTheSavedPasswords() async throws {
        let temp = try TemporaryDirectory(prefix: "UninstallKeychainTests")
        let fake = FakeKeychain(items: [DevicePasswordKeys.diskImageService: 2, DevicePasswordKeys.volumeService: 1, DevicePasswordKeys.serverService: 1])
        let tools = try services(keychain: fake.keychain, in: temp)
        let report = await tools.uninstall(HelpCommands.uninstallOptions(removesData: true))
        #expect(report.outcome(of: .removeKeychainItems) == .done)
        #expect(report.outcome(of: .removeUserData) == .done)
        let services = fake.queries.compactMap { $0[kSecAttrService as String] }
        #expect(Set(services) == [DevicePasswordKeys.diskImageService, DevicePasswordKeys.volumeService, DevicePasswordKeys.serverService], "only MacExplorer's own services")
        #expect(services.filter { $0 == DevicePasswordKeys.diskImageService }.count == 3, "two items, then “not found”")
        #expect(fake.queries.allSatisfy { $0[kSecClass as String] == kSecClassGenericPassword as String }, "no internet (network) passwords")
    }

    @Test func keepingMyDataKeepsThePasswords() async throws {
        let temp = try TemporaryDirectory(prefix: "UninstallKeychainTests")
        let fake = FakeKeychain(items: [DevicePasswordKeys.diskImageService: 1])
        let tools = try services(keychain: fake.keychain, in: temp)
        let report = await tools.uninstall(HelpCommands.uninstallOptions(removesData: false))
        #expect(report.outcome(of: .removeKeychainItems) == nil, "the step does not run")
        #expect(fake.queries.isEmpty)
        #expect(report.outcome(of: .restoreFolderHandler) != nil && report.outcome(of: .moveAppToTrash) == .done)
    }
}
