import AppKit
import CoreServices
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import MacExplorer

/// Two fixture apps, Old and New, that claim a test-only document type (`.mxfixture`), built
/// and registered with Launch Services from a test's temporary folder (CMD-203). No real type of
/// the user changes; ``tearDown()`` makes Old the default again and unregisters both apps.
nonisolated struct FixtureApps: Sendable {
    /// The test-only document type.
    static let typeIdentifier = "de.macexplorer.test.mxfixture"
    /// Its file name extension.
    static let fileExtension = "mxfixture"

    let old: URL
    let new: URL

    /// Whether the read-back tests run: macOS asks the user to confirm every change of a type's
    /// default app (CoreServicesUIAgent: "Open documents with “mxfixture” with “test.old”?"), even
    /// for a test-only type, so the suite runs only on request
    /// (`TEST_RUNNER_MACEXPLORER_LAUNCH_SERVICES_TESTS=1`) in a session where someone answers the
    /// confirmations; automated runs never show a system prompt.
    static var runsOnRequest: Bool {
        ProcessInfo.processInfo.environment["MACEXPLORER_LAUNCH_SERVICES_TESTS"] == "1"
    }

    /// The type, once Launch Services knows it.
    static var type: UTType? { UTType(typeIdentifier) }

    /// Builds both apps in `folder` and registers them.
    static func make(in folder: URL) throws -> FixtureApps {
        let apps = FixtureApps(old: try makeApp("Old", in: folder), new: try makeApp("New", in: folder))
        for app in [apps.old, apps.new] {
            let status = LSRegisterURL(app as CFURL, true)
            guard status == 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "LSRegisterURL failed (\(status))"]) }
        }
        return apps
    }

    /// An app bundle that edits the test type; its executable only exits (nothing is ever launched
    /// by the tests: the app's open requests are recorded).
    private static func makeApp(_ name: String, in folder: URL) throws -> URL {
        let app = folder.appending(component: "\(name).app", directoryHint: .isDirectory) // posix-name: fixture app name
        let contents = app.appending(component: "Contents", directoryHint: .isDirectory)
        let macOS = contents.appending(component: "MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let type: [String: Any] = [
            "UTTypeIdentifier": typeIdentifier, "UTTypeDescription": "MacExplorer test document", "UTTypeConformsTo": ["public.data"],
            "UTTypeTagSpecification": ["public.filename-extension": [fileExtension]],
        ]
        let plist: [String: Any] = [
            "CFBundleIdentifier": "de.macexplorer.test.\(name.lowercased())", "CFBundleName": name, "CFBundleExecutable": "Fixture",
            "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0", "LSMinimumSystemVersion": "26.0",
            "LSUIElement": true,
            "CFBundleDocumentTypes": [["CFBundleTypeName": "MacExplorer test document", "CFBundleTypeRole": "Editor", "LSHandlerRank": "Alternate",
                                       "LSItemContentTypes": [typeIdentifier]]],
            "UTExportedTypeDeclarations": [type],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appending(component: "Info.plist"))
        let executable = macOS.appending(component: "Fixture")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return app
    }

    /// Makes Old the type's default again and unregisters both apps.
    func tearDown() async {
        if let type = Self.type { try? await NSWorkspace.shared.setDefaultApplication(at: old, toOpen: type) }
        for app in [old, new] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")
            process.arguments = ["-u", app.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            if (try? process.run()) != nil { _ = await awaitChildExit(process) }
        }
    }
}

/// Launch Services as it is, except that nothing is opened or launched (the open requests are
/// recorded): the tests read the real defaults back without starting the fixture apps.
nonisolated final class NonLaunchingWorkspace: WorkspaceClient {
    private let system = SystemWorkspace()
    private let opened = Mutex<[(urls: [URL], application: URL)]>([])

    /// The open requests in order.
    var openRequests: [(urls: [URL], application: URL)] { opened.withLock { $0 } }

    func applicationURL(toOpen url: URL) -> URL? { system.applicationURL(toOpen: url) }
    func applicationURLs(toOpen url: URL) -> [URL] { system.applicationURLs(toOpen: url) }
    func applicationURL(toOpen contentType: UTType) -> URL? { system.applicationURL(toOpen: contentType) }
    func applicationURLs(toOpen contentType: UTType) -> [URL] { system.applicationURLs(toOpen: contentType) }
    func applicationURL(bundleIdentifier: String) -> URL? { system.applicationURL(bundleIdentifier: bundleIdentifier) }
    func setDefaultApplication(at applicationURL: URL, toOpen contentType: UTType) async throws {
        try await system.setDefaultApplication(at: applicationURL, toOpen: contentType)
    }
    func setDefaultApplication(at applicationURL: URL, toOpenFileAt url: URL) async throws {
        try await system.setDefaultApplication(at: applicationURL, toOpenFileAt: url)
    }
    func setDefaultApplication(at applicationURL: URL, toOpenURLsWithScheme scheme: String) async throws {
        throw CocoaError(.featureUnsupported)
    }
    func open(_ urls: [URL], withApplicationAt applicationURL: URL, options: AppOpenOptions) async throws {
        opened.withLock { $0.append((urls, applicationURL)) }
    }
    func openApplication(at applicationURL: URL, options: AppOpenOptions) async throws {}
    func open(_ url: URL) -> Bool { false }
    func recycle(_ urls: [URL]) async throws -> [URL: URL] { throw CocoaError(.featureUnsupported) }
}

extension AppE2E {
    /// CMD-203: the three ways of changing a default app, read back from the real Launch Services
    /// with a test-only type (`a.mxfixture`, `b.mxfixture`) that the fixture apps Old (the
    /// default) and New claim: [Always] in Choose Another App… changes the type, Always Open
    /// With ▸ New only the file, and Properties ▸ Opens with New + [Change All…] the type (Cancel
    /// changes nothing). Opening a file never changes a default.
    @Suite(.timeLimit(.minutes(2)),
           .enabled(if: FixtureApps.runsOnRequest, "macOS asks the user to confirm each change of a default app; run with MACEXPLORER_LAUNCH_SERVICES_TESTS=1"))
    struct OpenWithE2ETests {
        /// The fixture: the dialog coordinator over a recording host, the apps, the files.
        @MainActor final class Scene {
            let harness: DialogHarness
            let workspace: NonLaunchingWorkspace
            let apps: FixtureApps
            let type: UTType
            let a: URL
            let b: URL
            let window: WindowModel
            let tab: TabModel

            private init(harness: DialogHarness, workspace: NonLaunchingWorkspace, apps: FixtureApps, type: UTType, a: URL, b: URL,
                         window: WindowModel, tab: TabModel) {
                self.harness = harness
                self.workspace = workspace
                self.apps = apps
                self.type = type
                self.a = a
                self.b = b
                self.window = window
                self.tab = tab
            }

            /// Runs `body` in a fresh scene; the apps are unregistered and the fixture is torn down
            /// afterwards, also when `body` fails.
            static func run(_ body: @MainActor (Scene) async throws -> Void) async throws {
                let workspace = NonLaunchingWorkspace()
                let harness = try await DialogHarness.make { configuration in
                    let base = configuration.customizeServices
                    configuration.customizeServices = { services in
                        base(&services)
                        services.applications = ApplicationService(workspace: workspace)
                    }
                }
                let fixture = harness.fixture
                let apps: FixtureApps
                do {
                    apps = try FixtureApps.make(in: try fixture.folder("Fixture Apps"))
                } catch {
                    harness.tearDown()
                    throw error
                }
                do {
                    let a = try fixture.file("Documents/Open/a.\(FixtureApps.fileExtension)")
                    let b = try fixture.file("Documents/Open/b.\(FixtureApps.fileExtension)")
                    try await eventuallyOnMain(timeout: .seconds(20), "Launch Services knows the fixture type and both apps") {
                        guard let type = FixtureApps.type, type.tags[.filenameExtension]?.contains(FixtureApps.fileExtension) == true else { return false }
                        let claiming = NSWorkspace.shared.urlsForApplications(toOpen: type).map(\.standardizedFileURL)
                        return claiming.contains(apps.old.standardizedFileURL) && claiming.contains(apps.new.standardizedFileURL)
                            && UTType(filenameExtension: FixtureApps.fileExtension) == type && NSWorkspace.shared.urlForApplication(toOpen: a) != nil
                    }
                    let type = try #require(FixtureApps.type)
                    try await NSWorkspace.shared.setDefaultApplication(at: apps.old, toOpen: type)
                    let (window, tab) = try await fixture.openKeyWindow(at: a.deletingLastPathComponent())
                    let scene = Scene(harness: harness, workspace: workspace, apps: apps, type: type, a: a, b: b, window: window, tab: tab)
                    try await scene.expectDefaults(a: apps.old, b: apps.old, type: apps.old, "the start: Old opens everything")
                    try await body(scene)
                } catch {
                    for presentation in harness.host.visible { presentation.window.close() }
                    await apps.tearDown()
                    harness.tearDown()
                    throw error
                }
                for presentation in harness.host.visible { presentation.window.close() }
                await apps.tearDown()
                harness.tearDown()
            }

            var fixture: AppTestFixture { harness.fixture }

            /// Reads the defaults back until they match (Launch Services updates asynchronously).
            func expectDefaults(a expectedA: URL, b expectedB: URL, type expectedType: URL, _ step: String,
                                sourceLocation: SourceLocation = #_sourceLocation) async throws {
                func current() -> (URL?, URL?, URL?) {
                    (NSWorkspace.shared.urlForApplication(toOpen: a)?.standardizedFileURL, NSWorkspace.shared.urlForApplication(toOpen: b)?.standardizedFileURL,
                     NSWorkspace.shared.urlForApplication(toOpen: type)?.standardizedFileURL)
                }
                let expected = (expectedA.standardizedFileURL, expectedB.standardizedFileURL, expectedType.standardizedFileURL)
                await MemoryBudgetE2ETests.poll(seconds: 10) { current() == expected }
                let (readA, readB, readType) = current()
                #expect(readA == expected.0, "\(step): a opens with \(readA?.lastPathComponent ?? "nothing")", sourceLocation: sourceLocation)
                #expect(readB == expected.1, "\(step): b opens with \(readB?.lastPathComponent ?? "nothing")", sourceLocation: sourceLocation)
                #expect(readType == expected.2, "\(step): the type opens with \(readType?.lastPathComponent ?? "nothing")", sourceLocation: sourceLocation)
            }
        }

        /// [Always] in Choose Another App… on `a`: New becomes the default of the type (`a`, `b`).
        @Test func alwaysInChooseAnotherAppChangesTheType() async throws {
            try await Scene.run { scene in
                let fixture = scene.fixture
                try await fixture.select([scene.a], in: scene.tab)
                let coordinator = try scene.harness.coordinator
                let presented = scene.harness.host.presentations.count
                let task = Task { await fixture.environment.menuTarget.perform(.fileChooseAnotherApp)?.value }
                _ = try await scene.harness.waitForPresentation(after: presented, "Choose Another App")
                let sheet = try #require(coordinator.properties.applicationChooser.currentSheet)
                try await eventuallyOnMain(timeout: .seconds(10), "the sheet lists New") {
                    sheet.applicationRows.contains { $0.url.standardizedFileURL == scene.apps.new.standardizedFileURL }
                }
                let new = try #require(sheet.applicationRows.first { $0.url.standardizedFileURL == scene.apps.new.standardizedFileURL })
                sheet.select(new)
                sheet.alwaysButton.performClick(nil)
                _ = await task.value
                try await scene.expectDefaults(a: scene.apps.new, b: scene.apps.new, type: scene.apps.new, "[Always]")
                #expect(scene.workspace.openRequests.contains { $0.application.standardizedFileURL == scene.apps.new.standardizedFileURL }, "a opens with New")
            }
        }

        /// Always Open With ▸ New on `a`: only `a` opens with New; `b` and the type stay with Old.
        @Test func alwaysOpenWithChangesThisFileOnly() async throws {
            try await Scene.run { scene in
                let fixture = scene.fixture
                try await fixture.select([scene.a], in: scene.tab)
                _ = await fixture.environment.menuTarget.perform(.fileAlwaysOpenWith, payload: .url(scene.apps.new))?.value
                try await scene.expectDefaults(a: scene.apps.new, b: scene.apps.old, type: scene.apps.old, "Always Open With ▸ New")
                // Plain Open With ▸ Old and opening change nothing.
                _ = await fixture.environment.menuTarget.perform(.fileOpenWith, payload: .url(scene.apps.old))?.value
                try await fixture.select([scene.b], in: scene.tab)
                _ = await fixture.environment.menuTarget.perform(.fileOpen)?.value
                try await scene.expectDefaults(a: scene.apps.new, b: scene.apps.old, type: scene.apps.old, "Open With and Open")
            }
        }

        /// Properties ▸ General ▸ Opens with New and [Change All…]: Cancel changes nothing,
        /// Continue makes New the default of the type.
        @Test func changeAllInPropertiesChangesTheTypeAfterTheConfirmation() async throws {
            try await Scene.run { scene in
                let coordinator = try scene.harness.coordinator
                coordinator.showProperties(PropertiesRequest(items: [scene.a], tab: .general))
                try await eventuallyOnMain(timeout: .seconds(10), "Properties opens") { coordinator.properties.controllers.last?.tabIDs.isEmpty == false }
                let controller = try #require(coordinator.properties.controllers.last)
                defer { controller.cancel() }
                let window = try #require(controller.window)
                @MainActor func view<View: NSView>(_ identifier: String, _ type: View.Type) -> View? {
                    descendants(of: window.contentView ?? NSView(), ofType: type).first { $0.accessibilityIdentifier() == identifier }
                }
                try await eventuallyOnMain(timeout: .seconds(10), "Opens with lists New") {
                    view("properties.opensWith", NSPopUpButton.self)?.itemArray.contains { ($0.representedObject as? URL)?.standardizedFileURL == scene.apps.new.standardizedFileURL } == true
                }
                let popUp = try #require(view("properties.opensWith", NSPopUpButton.self))
                let changeAll = try #require(view("properties.opensWith.changeAll", NSButton.self))
                for confirms in [false, true] {
                    // Choosing New in the pop-up makes it this file's default (DEV-187); [Change All…]
                    // then asks before it changes the type.
                    let index = try #require(popUp.itemArray.firstIndex { ($0.representedObject as? URL)?.standardizedFileURL == scene.apps.new.standardizedFileURL })
                    popUp.selectItem(at: index)
                    let action = try #require(popUp.action)
                    NSApp.sendAction(action, to: popUp.target, from: popUp)
                    try await eventuallyOnMain(timeout: .seconds(5), "[Change All…] is enabled") { changeAll.isEnabled }
                    let presented = scene.harness.host.presentations.count
                    changeAll.performClick(nil)
                    let alert = try await scene.harness.waitForPresentation(after: presented, "the Change All confirmation")
                    let buttons = descendants(of: alert.contentView ?? NSView(), ofType: NSButton.self)
                    let button = try #require(confirms ? buttons.first { $0.keyEquivalent == "\r" } : buttons.first { $0.keyEquivalent == "\u{1B}" },
                                              "the alert's \(confirms ? "default" : "cancel") button: \(buttons.map(\.title))")
                    button.performClick(nil)
                    if confirms {
                        try await scene.expectDefaults(a: scene.apps.new, b: scene.apps.new, type: scene.apps.new, "[Change All…] confirmed")
                    } else {
                        await settle(500)
                        try await scene.expectDefaults(a: scene.apps.new, b: scene.apps.old, type: scene.apps.old, "[Change All…] cancelled")
                    }
                }
            }
        }
    }
}
