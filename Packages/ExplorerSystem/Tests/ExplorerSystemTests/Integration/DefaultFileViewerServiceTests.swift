import ExplorerCore
import ExplorerTestSupport
import Foundation
import Security
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSystem

final class DynamicServicesSpy: DynamicServicesUpdating, @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    var count: Int { lock.withLock { _count } }
    func updateDynamicServices() async { lock.withLock { _count += 1 } }
}

final class RoleHandlerSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [String] = []
    var status: OSStatus = noErr
    var calls: [String] { lock.withLock { _calls } }
    func handler() -> @Sendable (String, String) -> OSStatus {
        { bundle, type in
            self.lock.withLock { self._calls.append("\(bundle)|\(type)") }
            return self.status
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct DefaultFileViewerServiceTests {
    struct Fixture {
        let directory: TemporaryDirectory
        let app: URL, otherCopy: URL, finder: URL, pathFinder: URL
        let identity: AppIdentity
        let workspace = WorkspaceRecorder()
        let preferences = PreferencesInMemory()
        let services = DynamicServicesSpy()
        let roleHandler = RoleHandlerSpy()

        init() throws {
            directory = try TemporaryDirectory()
            let apps = try directory.createFolder("Applications")
            app = try AppBundleFixture.make(in: apps, name: "MacExplorer", bundleIdentifier: "de.macexplorer.MacExplorer", version: "42")
            let downloads = try directory.createFolder("Downloads")
            otherCopy = try AppBundleFixture.make(in: downloads, name: "MacExplorer", bundleIdentifier: "de.macexplorer.MacExplorer", version: "41")
            finder = try AppBundleFixture.make(in: try directory.createFolder("CoreServices"), name: "Finder", bundleIdentifier: "com.apple.finder")
            pathFinder = try AppBundleFixture.make(in: apps, name: "Path Finder", bundleIdentifier: "com.cocoatech.PathFinder")
            identity = AppIdentity(bundleURL: app, bundleIdentifier: "de.macexplorer.MacExplorer", buildVersion: "42")
        }

        func service(identity: AppIdentity? = nil, readOnly: Bool = false) -> DefaultFileViewerService {
            DefaultFileViewerService(identity: identity ?? self.identity, workspace: workspace, preferences: preferences, dynamicServices: services,
                                     finderURL: finder, isReadOnlyVolume: { _ in readOnly }, roleHandlerFallback: roleHandler.handler())
        }

        var fileViewer: String? { preferences.value(forKey: "NSFileViewer", in: .global) as? String }
    }

    @Test func makeDefaultSwitchesBothMechanisms() async throws {
        let fixture = try Fixture()
        fixture.workspace.typeDefaults[UTType.folder.identifier] = fixture.finder
        let service = fixture.service()
        #expect(await service.status().folderHandler == .finder)
        #expect(!(await service.status().isDefault))
        try await service.makeDefault()
        #expect(fixture.workspace.calls == [.setDefaultForType(app: fixture.app, type: UTType.folder.identifier)])
        #expect(fixture.fileViewer == "de.macexplorer.MacExplorer")
        #expect(fixture.preferences.synchronizedDomains.contains(.global))
        let status = await service.status()
        #expect(status.isDefault)
        #expect(status.folderHandler == .thisCopy)
        #expect(!status.isPartiallyDefault)
        #expect(fixture.roleHandler.calls.isEmpty)
    }

    @Test func restoreFinderRevertsBoth() async throws {
        let fixture = try Fixture()
        let service = fixture.service()
        try await service.makeDefault()
        try await service.restoreFinder()
        #expect(fixture.workspace.calls.last == .setDefaultForType(app: fixture.finder, type: UTType.folder.identifier))
        #expect(fixture.fileViewer == nil)
        let status = await service.status()
        #expect(status.folderHandler == .finder)
        #expect(!status.isDefault)
    }

    @Test func anotherAppsFileViewerIsLeftAlone() async throws {
        let fixture = try Fixture()
        fixture.preferences.setValue("com.cocoatech.PathFinder", forKey: "NSFileViewer", in: .global)
        fixture.workspace.typeDefaults[UTType.folder.identifier] = fixture.pathFinder
        let service = fixture.service()
        let status = await service.status()
        guard case .otherApp(let info) = status.folderHandler else {
            Issue.record("expected another app")
            return
        }
        #expect(info.name == "Path Finder")
        #expect(try await service.removeFileViewerIfMacExplorer() == false)
        #expect(fixture.fileViewer == "com.cocoatech.PathFinder")
    }

    @Test func aRefusalFallsBackToLaunchServicesOrThrows() async throws {
        let fixture = try Fixture()
        fixture.workspace.refusedTypes = [UTType.folder.identifier]
        try await fixture.service().makeDefault()
        #expect(fixture.roleHandler.calls == ["de.macexplorer.MacExplorer|public.folder"])
        #expect(fixture.fileViewer == "de.macexplorer.MacExplorer")

        // macOS 26.6.2 and later refuse public.folder for every app but Finder ("bindable
        // public.folder failed validation", the fallback returns paramErr): reveal requests still
        // come to MacExplorer, and the error says that macOS kept the folders.
        let refused = try Fixture()
        refused.workspace.refusedTypes = [UTType.folder.identifier]
        refused.roleHandler.status = -50
        let error = await #expect(throws: ExplorerError.self) { try await refused.service().makeDefault() }
        #expect(error?.kind == .protectedBySystem)
        #expect(refused.fileViewer == "de.macexplorer.MacExplorer", "reveal requests go to MacExplorer")
        let status = DefaultFileViewerStatus(folderHandler: .finder, fileViewer: refused.fileViewer, fileViewerIsMacExplorer: true)
        #expect(status.handlesRevealRequestsOnly)
        #expect(!status.isDefault)
    }

    @Test func aDiskImageOrTranslocatedCopyNeverChangesDefaults() async throws {
        let fixture = try Fixture()
        let readOnly = fixture.service(readOnly: true)
        #expect(readOnly.launchLocationIssue() == .readOnlyVolume)
        await #expect(throws: ExplorerError.self) { try await readOnly.makeDefault() }
        let translocated = AppIdentity(bundleURL: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/MacExplorer.app"),
                                       bundleIdentifier: "de.macexplorer.MacExplorer", buildVersion: "42")
        let service = fixture.service(identity: translocated)
        #expect(service.launchLocationIssue() == .appTranslocation)
        await #expect(throws: ExplorerError.self) { try await service.makeDefault() }
        #expect(fixture.workspace.setDefaultCalls.isEmpty)
        #expect(fixture.fileViewer == nil)
        let health = await service.healthCheck(lastLaunchedBuild: "42")
        #expect(!health.canChangeSystemDefaults)
        LocalizationOverride.withLanguage("en") { #expect(LaunchLocationIssue.appTranslocation.message.contains("Applications folder")) }
        LocalizationOverride.withLanguage("de") { #expect(LaunchLocationIssue.readOnlyVolume.message.contains("„Programme“")) }
    }

    @Test func healthCheckReportsAnotherRegisteredCopyWithoutChangingAnything() async throws {
        let fixture = try Fixture()
        fixture.workspace.typeDefaults[UTType.folder.identifier] = fixture.otherCopy
        fixture.preferences.setValue("de.macexplorer.MacExplorer", forKey: "NSFileViewer", in: .global)
        let health = await fixture.service().healthCheck(lastLaunchedBuild: "42")
        #expect(health.otherRegisteredCopy == fixture.otherCopy)
        #expect(health.canChangeSystemDefaults)
        #expect(!health.defaultFileManagerSetting)
        LocalizationOverride.withLanguage("en") {
            #expect(health.otherCopyMessage == "Another copy of MacExplorer at \(fixture.otherCopy.path) is set as the default file manager. Use this copy?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(health.otherCopyMessage == "Eine andere Kopie von MacExplorer unter \(fixture.otherCopy.path) ist als Standard-Dateimanager festgelegt. Diese Kopie verwenden?")
        }
        #expect(fixture.workspace.setDefaultCalls.isEmpty)
    }

    @Test func anExternallyRemovedFileViewerTurnsTheSettingOff() async throws {
        let fixture = try Fixture()
        let service = fixture.service()
        try await service.makeDefault()
        #expect(await service.healthCheck(lastLaunchedBuild: "42").defaultFileManagerSetting)
        fixture.preferences.setValue(nil, forKey: "NSFileViewer", in: .global)
        let health = await service.healthCheck(lastLaunchedBuild: "42")
        #expect(!health.defaultFileManagerSetting)
        #expect(health.status.isPartiallyDefault)
    }

    @Test func aNewBuildRefreshesTheServicesOnce() async throws {
        let fixture = try Fixture()
        let service = fixture.service()
        #expect(await service.healthCheck(lastLaunchedBuild: "41").updatedDynamicServices)
        #expect(fixture.services.count == 1)
        #expect(!(await service.healthCheck(lastLaunchedBuild: "42").updatedDynamicServices))
        #expect(fixture.services.count == 1)
        #expect(await service.healthCheck(lastLaunchedBuild: nil).updatedDynamicServices)
    }

    @Test func nothingChangesWithoutAClick() async throws {
        let fixture = try Fixture()
        let service = fixture.service()
        _ = await service.status()
        _ = await service.healthCheck(lastLaunchedBuild: nil)
        #expect(fixture.workspace.setDefaultCalls.isEmpty)
        #expect(fixture.fileViewer == nil)
        #expect(fixture.roleHandler.calls.isEmpty)
    }

    @Test func moveToApplicationsCopiesAndRelaunches() async throws {
        let fixture = try Fixture()
        let source = try fixture.directory.createFolder("Volume")
        let bundle = try AppBundleFixture.make(in: source, name: "MacExplorer", bundleIdentifier: "de.macexplorer.MacExplorer")
        let target = try fixture.directory.createFolder("Target")
        let service = fixture.service(identity: AppIdentity(bundleURL: bundle, bundleIdentifier: "de.macexplorer.MacExplorer", buildVersion: "1"))
        let moved = try await service.moveToApplications(applicationsFolder: target)
        #expect(moved == target.appendingPathComponent("MacExplorer.app"))
        #expect(FileManager.default.fileExists(atPath: moved.appendingPathComponent("Contents/Info.plist").path))
        #expect(fixture.workspace.calls.last == .openApplication(moved, arguments: [], newInstance: true))
        // A second move replaces the existing copy.
        _ = try await service.moveToApplications(applicationsFolder: target)
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).filter { !$0.hasPrefix(".") } == ["MacExplorer.app"])
    }

    @Test func sheetTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(DefaultFileViewerService.changedBehaviours.first == "Folders opened from the Dock, Spotlight, Terminal and other apps")
            #expect(DefaultFileViewerService.behavioursStayingWithFinder.count == 7)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DefaultFileViewerService.changedBehaviours.last?.hasPrefix("„Im Finder zeigen“") == true)
        }
    }
}

@Suite(.timeLimit(.minutes(3)))
struct IntegrationResetTests {
    final class RegistrationSpy: ServiceRegistrationControlling, @unchecked Sendable {
        var loginItemRegistered = true
        var helperFails = false
        private let lock = NSLock()
        private var _calls: [String] = []
        var calls: [String] { lock.withLock { _calls } }
        func unregisterLoginItem() async throws -> Bool {
            lock.withLock { _calls.append("login") }
            return loginItemRegistered
        }
        func unregisterHelper(plistName: String) async throws -> Bool {
            lock.withLock { _calls.append("helper:\(plistName)") }
            if helperFails { throw NSError(domain: "SMAppServiceErrorDomain", code: 1) }
            return true
        }
    }

    struct Fixture {
        let base: DefaultFileViewerServiceTests.Fixture
        let registration = RegistrationSpy()
        let runner: ProcessScript
        let home: URL, temporary: URL

        init(runner: ProcessScript = ProcessScript()) throws {
            base = try DefaultFileViewerServiceTests.Fixture()
            self.runner = runner
            home = try base.directory.createFolder("Home")
            temporary = try base.directory.createFolder("Temp")
        }

        func reset(keychain: (@Sendable () async throws -> Void)? = nil) -> IntegrationReset {
            IntegrationReset(identity: base.identity, defaultViewer: base.service(), registration: registration, processRunner: runner,
                             dynamicServices: base.services, workspace: base.workspace, homeDirectory: home, temporaryDirectory: temporary,
                             keychainCleaner: keychain)
        }
    }

    @Test func everyStepRunsInOrderAndReportsItsResult() async throws {
        let fixture = try Fixture()
        try await fixture.base.service().makeDefault()
        let report = await fixture.reset().run(IntegrationResetOptions())
        #expect(report.results.map(\.step) == [.restoreFolderHandler, .removeFileViewer, .unregisterLoginItem, .unregisterHelper,
                                                .unregisterLaunchServices, .resetPrivacyGrants])
        #expect(report.succeeded)
        #expect(fixture.base.workspace.calls.last == .setDefaultForType(app: fixture.base.finder, type: UTType.folder.identifier))
        #expect(fixture.base.fileViewer == nil)
        #expect(fixture.registration.calls == ["login", "helper:de.macexplorer.MacExplorer.helper.plist"])
        let tools = fixture.runner.requests.map { ([$0.executable.lastPathComponent] + $0.arguments).joined(separator: " ") }
        #expect(tools == ["lsregister -u \(fixture.base.app.path)", "tccutil reset All de.macexplorer.MacExplorer"])
        #expect(fixture.base.services.count == 1)
        #expect(!fixture.base.workspace.calls.contains(.recycle([fixture.base.app])))
    }

    @Test func aFailingStepDoesNotStopTheOthers() async throws {
        let runner = ProcessScript { request in
            request.executable.lastPathComponent == "tccutil" ? .failure(1, error: "tccutil: Failed to reset All") : .init()
        }
        let fixture = try Fixture(runner: runner)
        fixture.registration.helperFails = true
        fixture.registration.loginItemRegistered = false
        let report = await fixture.reset().run(IntegrationResetOptions(removesUserData: false, movesAppToTrash: true))
        #expect(report.outcome(of: .unregisterLoginItem) == .notNeeded)
        #expect(report.outcome(of: .unregisterHelper)?.succeeded == false)
        #expect(report.outcome(of: .unregisterLaunchServices) == .done)
        #expect(report.privacyGrantsRemain)
        #expect(report.outcome(of: .moveAppToTrash) == .done)
        #expect(fixture.base.workspace.calls.contains(.recycle([fixture.base.app])))
        #expect(!report.succeeded)
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines.contains("✓ Stop opening MacExplorer at login"))
            #expect(report.summaryLines.contains { $0.hasPrefix("✗ Remove the MacExplorer helper: ") })
        }
    }

    @Test func alsoRemoveMyDataDeletesEveryDataLocation() async throws {
        let fixture = try Fixture()
        let locations = IntegrationReset.userDataLocations(homeDirectory: fixture.home, temporaryDirectory: fixture.temporary,
                                                           bundleIdentifier: "de.macexplorer.MacExplorer")
        for location in locations {
            try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: location.appendingPathComponent("file"))
        }
        let unrelated = try fixture.base.directory.createFile("Home/Library/Application Support/Other/keep.json", contents: "{}")
        let report = await fixture.reset().run(IntegrationResetOptions(removesUserData: true))
        #expect(report.outcome(of: .removeUserData) == .done)
        for location in locations { #expect(!FileManager.default.fileExists(atPath: location.path), "\(location.path)") }
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
        #expect(fixture.runner.requests.contains { $0.executable.lastPathComponent == "defaults" && $0.arguments == ["delete", "de.macexplorer.MacExplorer"] })
        #expect(locations.map { $0.path.replacingOccurrences(of: fixture.home.path, with: "~") }.contains("~/Library/Saved Application State/de.macexplorer.MacExplorer.savedState"))
    }

    @Test func keychainItemsOnlyWithTheOption() async throws {
        let fixture = try Fixture()
        let removed = LockedFlag()
        let reset = fixture.reset { removed.set() }
        _ = await reset.run(IntegrationResetOptions())
        #expect(!removed.value)
        let report = await reset.run(IntegrationResetOptions(removesKeychainItems: true))
        #expect(removed.value)
        #expect(report.outcome(of: .removeKeychainItems) == .done)
        #expect(await fixture.reset().run(IntegrationResetOptions(removesKeychainItems: true)).outcome(of: .removeKeychainItems) == .notNeeded)
    }

    @Test func thePurgeVariantRemovesOnlyTheKeychainItemsMacExplorerCreated() async throws {
        let fixture = try Fixture()
        let keychain = MacExplorerKeychainTests.FakeKeychain(items: [
            DevicePasswordKeys.diskImageService: 2, DevicePasswordKeys.volumeService: 1, "com.apple.NetworkServices": 1, "com.other.app": 3,
        ])
        let reset = fixture.reset(keychain: MacExplorerKeychain(delete: keychain.delete).cleaner)
        _ = await reset.run(IntegrationReset.headlessOptions(arguments: ["--reset-integration"], environment: [:]))
        #expect(keychain.recorded.isEmpty, "without --purge the Keychain is not touched")
        let report = await reset.run(IntegrationReset.headlessOptions(arguments: ["--reset-integration", "--purge"], environment: [:]))
        #expect(report.outcome(of: .removeKeychainItems) == .done)
        #expect(report.outcome(of: .removeUserData) == .done)
        #expect(keychain.remaining[DevicePasswordKeys.diskImageService] == 0)
        #expect(keychain.remaining[DevicePasswordKeys.volumeService] == 0)
        #expect(keychain.remaining["com.apple.NetworkServices"] == 1, "network passwords shared with Finder stay")
        #expect(keychain.remaining["com.other.app"] == 3)
        #expect(keychain.recorded.allSatisfy { $0[kSecClass as String] == kSecClassGenericPassword as String },
                "internet passwords (NetFS, Finder) are never queried")
        #expect(Set(keychain.recorded.compactMap { $0[kSecAttrService as String] }).isSubset(of: Set(MacExplorerKeychain.services)))
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines.contains("✓ Remove disk image and volume passwords saved by MacExplorer"))
        }
        #expect(LocalizationOverride.withLanguage("de") { IntegrationResetStep.removeKeychainItems.title }
            == "Von MacExplorer gesicherte Passwörter von Images und Volumes entfernen")

        let locked = MacExplorerKeychainTests.FakeKeychain(items: [DevicePasswordKeys.diskImageService: 1], failure: errSecAuthFailed)
        let failing = await fixture.reset(keychain: MacExplorerKeychain(delete: locked.delete).cleaner)
            .run(IntegrationReset.headlessOptions(arguments: ["--purge"], environment: [:]))
        #expect(failing.outcome(of: .removeKeychainItems)?.succeeded == false, "a locked Keychain is reported")
        #expect(failing.outcome(of: .removeUserData) == .done, "and does not stop the other steps")
    }

    @Test func headlessOptions() {
        #expect(IntegrationReset.headlessOptions(arguments: ["MacExplorer", "--reset-integration"], environment: [:]) == IntegrationResetOptions())
        #expect(IntegrationReset.headlessOptions(arguments: ["--reset-integration", "--purge"], environment: [:]).removesUserData)
        #expect(IntegrationReset.headlessOptions(arguments: ["--reset-integration"], environment: ["PURGE": "1"]).removesUserData)
        #expect(!IntegrationReset.headlessOptions(arguments: [], environment: ["PURGE": "0"]).removesUserData)
        // The purge variant also removes MacExplorer's own Keychain items; without it they stay.
        #expect(IntegrationReset.headlessOptions(arguments: ["--reset-integration", "--purge"], environment: [:]).removesKeychainItems)
        #expect(IntegrationReset.headlessOptions(arguments: ["--reset-integration"], environment: ["PURGE": "yes"]).removesKeychainItems)
        #expect(!IntegrationReset.headlessOptions(arguments: ["--reset-integration"], environment: [:]).removesKeychainItems)
        #expect(!IntegrationReset.headlessOptions(arguments: ["--reset-integration"], environment: ["PURGE": "0"]).removesKeychainItems)
        #expect(IntegrationReset.headlessOptions(arguments: ["--purge"], environment: [:]).steps.suffix(2) == [.removeUserData, .removeKeychainItems])
        #expect(!IntegrationReset.headlessOptions(arguments: ["--purge"], environment: [:]).movesAppToTrash)
        #expect(IntegrationResetOptions(removesUserData: true, movesAppToTrash: true).steps.last == .moveAppToTrash)
        LocalizationOverride.withLanguage("de") {
            #expect(IntegrationResetStep.restoreFolderHandler.title == "Finder als Standard-Dateibrowser wiederherstellen")
        }
    }

    @Test func finderAsHandlerNeedsNoRestore() async throws {
        let fixture = try Fixture()
        fixture.base.workspace.typeDefaults[UTType.folder.identifier] = fixture.base.finder
        let report = await fixture.reset().run(IntegrationResetOptions())
        #expect(report.outcome(of: .restoreFolderHandler) == .notNeeded)
        #expect(report.outcome(of: .removeFileViewer) == .notNeeded)
        #expect(fixture.base.workspace.setDefaultCalls.isEmpty)
    }
}

/// A thread-safe flag for closures handed to services.
final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool { lock.withLock { _value } }
    func set() { lock.withLock { _value = true } }
}
