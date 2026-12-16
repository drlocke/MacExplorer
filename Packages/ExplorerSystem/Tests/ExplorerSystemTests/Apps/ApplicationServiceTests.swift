import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSystem

@Suite(.timeLimit(.minutes(3)))
struct ApplicationServiceTests {
    struct Apps {
        let directory: TemporaryDirectory
        let textEdit: URL, preview: URL, bbedit: URL, xcodeOld: URL, xcodeNew: URL
        init() throws {
            directory = try TemporaryDirectory()
            let folder = try directory.createFolder("Applications")
            textEdit = try AppBundleFixture.make(in: folder, name: "TextEdit", bundleIdentifier: "com.apple.TextEdit")
            preview = try AppBundleFixture.make(in: folder, name: "Preview", bundleIdentifier: "com.apple.Preview")
            bbedit = try AppBundleFixture.make(in: folder, name: "BBEdit", bundleIdentifier: "com.barebones.bbedit")
            let old = try directory.createFolder("Old")
            xcodeOld = try AppBundleFixture.make(in: old, name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", version: "16.4")
            xcodeNew = try AppBundleFixture.make(in: folder, name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", version: "26.0")
        }
    }

    @Test func openingGroupsFilesByDefaultAppWithOneCallPerApp() async throws {
        let apps = try Apps()
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = ["txt": apps.textEdit, "png": apps.preview]
        let service = ApplicationService(workspace: workspace)
        let files = ["a.txt", "b.png", "c.txt", "d.txt", "e.png", "f.unknownext"].map { apps.directory.url($0) }
        let plan = await service.openPlan(for: files)
        #expect(plan.groups.count == 2)
        #expect(plan.groups[0].application.name == "TextEdit")
        #expect(plan.groups[0].urls.map(\.lastPathComponent) == ["a.txt", "c.txt", "d.txt"])
        #expect(plan.groups[1].urls.map(\.lastPathComponent) == ["b.png", "e.png"])
        #expect(plan.unassociated.map(\.lastPathComponent) == ["f.unknownext"])
        #expect(plan.itemCount == 6)
        let failures = await service.open(plan)
        #expect(failures.isEmpty)
        #expect(workspace.calls.filter { if case .open = $0 { true } else { false } }.count == 2)
        #expect(workspace.setDefaultCalls.isEmpty, "opening never changes a default app")
    }

    @Test func aFailingAppDoesNotStopTheOthers() async throws {
        let apps = try Apps()
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = ["txt": apps.textEdit, "png": apps.preview]
        workspace.failingApps = [apps.textEdit]
        let service = ApplicationService(workspace: workspace)
        let failures = await service.open(await service.openPlan(for: [apps.directory.url("a.txt"), apps.directory.url("b.png")]))
        #expect(failures.count == 1)
        #expect(failures.first?.application.name == "TextEdit")
        #expect(failures.first?.error.itemName == "TextEdit")
        #expect(workspace.calls.count == 2)
    }

    @Test(arguments: [(15, false), (16, true), (1, false)])
    func openConfirmationThreshold(count: Int, asks: Bool) {
        #expect(ApplicationService.requiresOpenConfirmation(count: count, threshold: 15) == asks)
    }

    @Test func openConfirmationTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(ApplicationService.openConfirmationMessage(count: 16) == "Are you sure you want to open 16 items?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ApplicationService.openConfirmationMessage(count: 16) == "Möchtest du wirklich 16 Objekte öffnen?")
        }
    }

    @Test func openWithListsTheDefaultFirstThenOthersAlphabetically() async throws {
        let apps = try Apps()
        let file = try apps.directory.createFile("notes.txt", contents: "x")
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = ["txt": apps.textEdit]
        workspace.capableApps = ["txt": [apps.xcodeNew, apps.bbedit, apps.textEdit, apps.xcodeOld, apps.preview]]
        workspace.typeDefaults = [UTType.plainText.identifier: apps.textEdit]
        let list = await ApplicationService(workspace: workspace).openWithList(for: [file])
        #expect(list.entries.map(\.application.name) == ["TextEdit", "BBEdit", "Preview", "Xcode", "Xcode"])
        #expect(list.entries.first?.isDefault == true)
        #expect(list.defaultApplication?.name == "TextEdit")
        // Duplicates at different versions show the version, newest first.
        #expect(list.entries[3].application.version == "26.0")
        LocalizationOverride.withLanguage("en") {
            #expect(list.entries[0].title == "TextEdit (default)")
            #expect(list.entries[3].title == "Xcode (26.0)")
            #expect(list.entries[1].title == "BBEdit")
        }
        LocalizationOverride.withLanguage("de") { #expect(list.entries[0].title == "TextEdit (Standard)") }
        #expect(list.appStoreSearchURL?.absoluteString == "macappstore://apps.apple.com/search?term=txt")
        #expect(!list.isEmpty)
    }

    @Test func multipleSelectionListsOnlyAppsThatOpenAll() async throws {
        let apps = try Apps()
        let text = try apps.directory.createFile("a.txt", contents: "x")
        let image = try apps.directory.createFile("b.png", contents: "x")
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = ["txt": apps.textEdit, "png": apps.preview]
        workspace.capableApps = ["txt": [apps.textEdit, apps.preview, apps.bbedit], "png": [apps.preview, apps.xcodeNew]]
        let list = await ApplicationService(workspace: workspace).openWithList(for: [text, image])
        #expect(list.entries.map(\.application.name) == ["Preview"])
        #expect(list.entries.first?.isDefault == false, "no shared default")
        #expect(list.defaultApplication == nil)
        let empty = await ApplicationService(workspace: workspace).openWithList(for: [])
        #expect(empty.isEmpty)
    }

    @Test func thePerFileDefaultCarriesTheCheckMark() async throws {
        let apps = try Apps()
        let file = try apps.directory.createFile("a.txt", contents: "x")
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = [file.path: apps.bbedit, "txt": apps.textEdit]
        workspace.capableApps = ["txt": [apps.textEdit, apps.bbedit]]
        workspace.typeDefaults = [UTType.plainText.identifier: apps.textEdit]
        let list = await ApplicationService(workspace: workspace).openWithList(for: [file])
        #expect(list.entries.first { $0.isPerFileDefault }?.application.name == "BBEdit")
    }

    @Test func alwaysOpenWithSetsThePerFileDefaultOnly() async throws {
        let apps = try Apps()
        let a = try apps.directory.createFile("a.txt", contents: "x")
        let workspace = WorkspaceRecorder()
        let service = ApplicationService(workspace: workspace)
        try await service.openAlways([a], with: apps.bbedit)
        #expect(workspace.calls == [.setDefaultForFile(app: apps.bbedit, file: a), .open([a], app: apps.bbedit)])
        try await service.open([a], with: apps.preview)
        #expect(workspace.calls.last == .open([a], app: apps.preview))
        #expect(workspace.setDefaultCalls.count == 1, "Open With (Just Once) changes no default")
    }

    @Test func alwaysChangesTheTypeWideDefault() async throws {
        let apps = try Apps()
        let a = try apps.directory.createFile("a.txt", contents: "x")
        let workspace = WorkspaceRecorder()
        let change = try await ApplicationService(workspace: workspace).setDefaultApplication(apps.bbedit, forContentTypeOf: a, fallsBackToFile: true)
        #expect(change == .allFilesOfType(.plainText))
        #expect(change.note == nil)
        #expect(workspace.calls == [.setDefaultForType(app: apps.bbedit, type: UTType.plainText.identifier)])
    }

    @Test func unknownExtensionsFallBackToThisFileOnly() async throws {
        let apps = try Apps()
        let file = try apps.directory.createFile("data.zzqx", contents: "x")
        let workspace = WorkspaceRecorder()
        let change = try await ApplicationService(workspace: workspace).setDefaultApplication(apps.bbedit, forContentTypeOf: file, fallsBackToFile: true)
        #expect(change == .thisFileOnly)
        #expect(workspace.calls == [.setDefaultForFile(app: apps.bbedit, file: file)])
        LocalizationOverride.withLanguage("en") { #expect(change.note?.contains("for this file only") == true) }
        LocalizationOverride.withLanguage("de") { #expect(change.note?.contains("nur für diese Datei") == true) }
    }

    @Test func aRefusedTypeWideChangeFallsBackOrThrowsNamingAppAndType() async throws {
        let apps = try Apps()
        let file = try apps.directory.createFile("page.html", contents: "<p>x</p>")
        let workspace = WorkspaceRecorder()
        workspace.refusedTypes = [UTType.html.identifier]
        let service = ApplicationService(workspace: workspace)
        #expect(try await service.setDefaultApplication(apps.bbedit, forContentTypeOf: file, fallsBackToFile: true) == .thisFileOnly)
        do {
            _ = try await service.setDefaultApplication(apps.bbedit, forContentTypeOf: file, fallsBackToFile: false)
            Issue.record("expected a refusal")
        } catch {
            #expect(error.itemName == "BBEdit")
            let message = LocalizationOverride.withLanguage("en") { error.underlyingDescription ?? "" }
            #expect(message.contains("BBEdit"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ApplicationService.changeFailureMessage(applicationName: "BBEdit", typeName: "HTML-Text") == "„BBEdit“ konnte nicht als Standard-App für „HTML-Text“ festgelegt werden.")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(ApplicationService.changeAllConfirmationMessage(applicationName: "BBEdit")
                == "Are you sure you want to change all similar documents to open with the application “BBEdit”?")
        }
    }

    @Test func urlSchemesAndContentTypes() async throws {
        let apps = try Apps()
        let workspace = WorkspaceRecorder()
        workspace.defaultApps = ["https": apps.preview, "mailto": apps.textEdit]
        workspace.typeDefaults = [UTType.png.identifier: apps.preview]
        let service = ApplicationService(workspace: workspace)
        #expect(await service.defaultApplication(forURLScheme: "https")?.name == "Preview")
        #expect(await service.defaultApplication(forURLScheme: "mailto:")?.name == "TextEdit")
        #expect(await service.defaultApplication(forURLScheme: "") == nil)
        #expect(await service.defaultApplication(for: .png)?.name == "Preview")
        #expect(await service.applications(for: .png).map(\.name) == ["Preview"])
        try await service.setDefaultApplication(apps.bbedit, forURLScheme: "ssh")
        #expect(workspace.calls.last == .setDefaultForScheme(app: apps.bbedit, scheme: "ssh"))
        #expect(ApplicationService.schemeProbeURL("https://")?.absoluteString == "https://example.invalid")
    }

    @Test func preferredAppsFallBackWithANote() async throws {
        let apps = try Apps()
        let workspace = WorkspaceRecorder()
        workspace.bundles = ["com.apple.TextEdit": apps.textEdit]
        let service = ApplicationService(workspace: workspace)
        let installed = await service.preferredApplication(bundleIdentifier: "com.apple.TextEdit")
        #expect(installed.application?.name == "TextEdit")
        #expect(installed.note == nil)
        let missing = await service.preferredApplication(bundleIdentifier: "com.example.gone", fallbackBundleIdentifier: "com.apple.TextEdit")
        #expect(missing.isFallback)
        #expect(missing.application?.name == "TextEdit")
        LocalizationOverride.withLanguage("en") { #expect(missing.note == "“com.example.gone” isn’t installed. The system default is used.") }
    }

    @Test func installedApplicationsAreScannedOneLevelDeep() async throws {
        let apps = try Apps()
        let utilities = try apps.directory.createFolder("Applications/Utilities")
        try AppBundleFixture.make(in: utilities, name: "Console", bundleIdentifier: "com.apple.Console")
        let service = ApplicationService(workspace: WorkspaceRecorder(), applicationFolders: [apps.directory.url("Applications")])
        let names = await service.installedApplications().map(\.name)
        #expect(names == ["BBEdit", "Console", "Preview", "TextEdit", "Xcode"])
    }

    @Test func aliasesAndSymbolicLinksAreResolvedFirst() throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFile("real.txt", contents: "x")
        let link = try directory.createSymlink("link.txt", to: target.path)
        let alias = try directory.createAlias("alias", to: target)
        #expect(ApplicationService.resolvedTarget(link).resolvingSymlinksInPath() == target.resolvingSymlinksInPath())
        #expect(ApplicationService.resolvedTarget(alias).resolvingSymlinksInPath() == target.resolvingSymlinksInPath())
        #expect(ApplicationService.resolvedTarget(target) == target)
        #expect(ApplicationService.appStoreSearchURL(for: directory.url("noextension")) == nil)
    }

    @Test func foldersArchivesAndDiskImagesOpenInsideMacExplorerAndAppsLaunch() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let app = try AppBundleFixture.make(in: directory.url, name: "Tool", bundleIdentifier: "com.example.tool")
        let archive = try directory.createFile("photos.tar.gz", contents: "x")
        let zip = try directory.createFile("data.zip", contents: "PK")
        let image = try directory.createFile("installer.dmg", contents: "x")
        let iso = try directory.createFile("disc.iso", contents: "x")
        let document = try directory.createFile("letter.txt", contents: "x")
        let package = try directory.createFolder("Notes.rtfd")
        let link = try directory.createSymlink("FolderLink", to: folder.path)
        #expect(ApplicationService.openDisposition(for: folder) == .browse(folder))
        #expect(ApplicationService.openDisposition(for: app) == .launch(app))
        #expect(ApplicationService.openDisposition(for: archive) == .browseArchive(archive))
        #expect(ApplicationService.openDisposition(for: zip, archives: .archiveUtility) == .openWithDefaultApp(zip))
        #expect(ApplicationService.openDisposition(for: image) == .mountDiskImage(image))
        #expect(ApplicationService.openDisposition(for: iso) == .mountDiskImage(iso))
        #expect(ApplicationService.openDisposition(for: image, diskImages: .defaultApp) == .openWithDefaultApp(image))
        #expect(ApplicationService.openDisposition(for: document) == .openWithDefaultApp(document))
        #expect(ApplicationService.openDisposition(for: package) == .openWithDefaultApp(package))
        guard case .browse(let resolved) = ApplicationService.openDisposition(for: link) else {
            Issue.record("a link to a folder browses the folder")
            return
        }
        #expect(resolved.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
        #expect(ApplicationService.openDisposition(for: URL(fileURLWithPath: "/")) == .browse(URL(fileURLWithPath: "/")))
    }

    @MainActor @Test func appIconsHaveTheRequestedSize() throws {
        let apps = try Apps()
        let icon = ApplicationService.icon(for: ApplicationMetadataReader().info(for: apps.textEdit), size: 16)
        #expect(icon.size == NSSize(width: 16, height: 16))
    }

    @Test func metadataOfBundles() throws {
        let apps = try Apps()
        let info = ApplicationMetadataReader().info(for: apps.xcodeOld)
        #expect(info.bundleIdentifier == "com.apple.dt.Xcode")
        #expect(info.version == "16.4")
        #expect(info.name == "Xcode")
        #expect(!info.isSameBundle(as: ApplicationMetadataReader().info(for: apps.xcodeNew)))
        let bare = try apps.directory.createFolder("Bare.app")
        #expect(ApplicationMetadataReader().info(for: bare).name == "Bare")
        #expect(ApplicationMetadataReader.strippingAppExtension("Tool.APP") == "Tool")
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: "/System/Applications/TextEdit.app")))
    func realLaunchServicesLookupsOnlyRead() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("readme.txt", contents: "Hello")
        let service = ApplicationService()
        let applications = await service.applications(for: file)
        #expect(!applications.isEmpty)
        #expect(await service.defaultApplication(for: file) != nil)
    }
}

@Suite(.timeLimit(.minutes(3)))
struct TerminalLauncherTests {
    final class ServiceRecorder: ServicePerforming, @unchecked Sendable {
        let result: Bool
        private let lock = NSLock()
        private var _calls: [String] = []
        var calls: [String] { lock.withLock { _calls } }
        init(result: Bool) { self.result = result }
        func perform(service serviceName: String, withFolder folder: URL) async -> Bool {
            lock.withLock { _calls.append("\(serviceName)|\(folder.lastPathComponent)") }
            return result
        }
    }

    struct Fixture {
        let directory: TemporaryDirectory
        let terminal: URL, iTerm: URL, warp: URL, wezTerm: URL
        let workspace = WorkspaceRecorder()
        init() throws {
            directory = try TemporaryDirectory()
            let apps = try directory.createFolder("Apps")
            terminal = try AppBundleFixture.make(in: apps, name: "Terminal", bundleIdentifier: "com.apple.Terminal")
            iTerm = try AppBundleFixture.make(in: apps, name: "iTerm", bundleIdentifier: "com.googlecode.iterm2")
            warp = try AppBundleFixture.make(in: apps, name: "Warp", bundleIdentifier: "dev.warp.Warp-Stable")
            wezTerm = try AppBundleFixture.make(in: apps, name: "WezTerm", bundleIdentifier: "com.github.wez.wezterm")
            workspace.bundles = ["com.apple.Terminal": terminal, "com.googlecode.iterm2": iTerm, "dev.warp.Warp-Stable": warp,
                                 "com.github.wez.wezterm": wezTerm]
        }
        /// The folder paths opened with an app.
        var openedFolders: [String] {
            workspace.calls.compactMap { call in
                guard case .open(let urls, _) = call else { return nil }
                return urls.first.map { URL(fileURLWithPath: $0.path).path }
            }
        }

        func launcher(services: ServiceRecorder = ServiceRecorder(result: true), runner: ProcessScript = ProcessScript()) -> TerminalLauncher {
            TerminalLauncher(workspace: workspace, services: services, processRunner: runner, commandDirectory: directory.url("Commands"))
        }
    }

    @Test func aFolderOpensAtItselfAndAFileAtItsFolder() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("Project")
        let file = try fixture.directory.createFile("Project/main.swift", contents: "")
        let launcher = fixture.launcher()
        try await launcher.openWindow(at: folder, terminalBundleIdentifier: "com.apple.Terminal")
        try await launcher.openWindow(at: file, terminalBundleIdentifier: "com.apple.Terminal")
        #expect(fixture.openedFolders == [folder.path, folder.path])
        #expect(fixture.workspace.calls.allSatisfy { if case .open(_, fixture.terminal) = $0 { true } else { false } })
        let package = try fixture.directory.createFolder("Project/Bundle.app")
        #expect(TerminalLauncher.workingFolder(for: package).path == folder.path)
    }

    @Test func aMissingTerminalFallsBackToTerminal() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("Work")
        let resolution = try await fixture.launcher().openWindow(at: folder, terminalBundleIdentifier: "com.mitchellh.ghostty")
        #expect(resolution.isFallback)
        #expect(resolution.terminal == .terminal)
        #expect(fixture.openedFolders == [folder.path])
        LocalizationOverride.withLanguage("en") { #expect(resolution.note == "“Ghostty” isn’t installed. Terminal is used instead.") }
        LocalizationOverride.withLanguage("de") { #expect(resolution.note == "„Ghostty“ ist nicht installiert. Stattdessen wird Terminal verwendet.") }
        let unknown = try await fixture.launcher().resolve(bundleIdentifier: "com.example.unknown")
        #expect(unknown.isFallback)
    }

    @Test func withoutTerminalThereIsAnError() async throws {
        let launcher = TerminalLauncher(workspace: WorkspaceRecorder(), services: ServiceRecorder(result: true), processRunner: ProcessScript())
        await #expect(throws: ExplorerError.self) { try await launcher.resolve(bundleIdentifier: "com.apple.Terminal") }
    }

    @Test func tabsUseTheServiceAndFallBackToAWindow() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("Tabbed")
        let services = ServiceRecorder(result: true)
        try await fixture.launcher(services: services).openTab(at: folder, terminalBundleIdentifier: "com.apple.Terminal")
        #expect(services.calls == ["New Terminal Tab at Folder|Tabbed"])
        #expect(fixture.workspace.calls.isEmpty)
        let failing = ServiceRecorder(result: false)
        try await fixture.launcher(services: failing).openTab(at: folder, terminalBundleIdentifier: "com.apple.Terminal")
        #expect(failing.calls.count == 1)
        #expect(fixture.openedFolders == [folder.path])
    }

    @Test func warpUsesItsURLSchemeWithAnEncodedPath() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("A & B+C")
        try await fixture.launcher().openWindow(at: folder, terminalBundleIdentifier: "dev.warp.Warp-Stable")
        guard case .openURL(let url) = fixture.workspace.calls.first else {
            Issue.record("expected a URL open")
            return
        }
        #expect(url.absoluteString.hasPrefix("warp://action/new_window?path="))
        #expect(url.absoluteString.contains("A%20%26%20B%2BC"))
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == folder.path)
    }

    @Test func wezTermLaunchesWithArgumentsAndSpawnsTabs() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("Wez")
        let runner = ProcessScript()
        let launcher = fixture.launcher(runner: runner)
        try await launcher.openWindow(at: folder, terminalBundleIdentifier: "com.github.wez.wezterm")
        #expect(fixture.workspace.calls == [.openApplication(fixture.wezTerm, arguments: ["start", "--cwd", folder.path], newInstance: true)])
        try await launcher.openTab(at: folder, terminalBundleIdentifier: "com.github.wez.wezterm")
        #expect(runner.requests.first?.arguments == ["cli", "spawn", "--cwd", folder.path])
        #expect(runner.requests.first?.executable.path.hasSuffix("Contents/MacOS/wezterm") == true)
    }

    @Test func typedCommandsRunFromAPrivateCommandFile() async throws {
        let fixture = try Fixture()
        let folder = try fixture.directory.createFolder("It's here")
        let launcher = fixture.launcher()
        let script = try await launcher.runCommand("ls -la", in: folder, terminalBundleIdentifier: "dev.warp.Warp-Stable")
        let contents = try String(contentsOf: script, encoding: .utf8)
        #expect(contents == "#!/bin/zsh\ncd -- '\(folder.path.replacingOccurrences(of: "'", with: "'\\''"))' && ls -la\n")
        let mode = try FileManager.default.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
        // Warp does not run command files, so Terminal runs it.
        #expect(fixture.workspace.calls == [.open([script], app: fixture.terminal)])
        await launcher.removeStaleCommandFiles()
        #expect(!FileManager.default.fileExists(atPath: script.path))
        LocalizationOverride.withLanguage("en") { #expect(TerminalLauncher.runCommandTitle("ls") == "Run “ls” in Terminal") }
        LocalizationOverride.withLanguage("de") { #expect(TerminalLauncher.runCommandTitle("ls") == "„ls“ im Terminal ausführen") }
    }

    @Test func knownTerminals() async throws {
        let fixture = try Fixture()
        let installed = await fixture.launcher().installedTerminals().map(\.terminal.bundleIdentifier)
        #expect(installed == ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.github.wez.wezterm"])
        #expect(TerminalApp.known(bundleIdentifier: "COM.APPLE.TERMINAL") == .terminal)
        #expect(TerminalApp.known.map(\.bundleIdentifier).contains("com.mitchellh.ghostty"))
    }
}
