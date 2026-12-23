import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSystem

@Suite(.timeLimit(.minutes(3)))
struct QuickActionServiceTests {
    static let fakeShortcuts = URL(fileURLWithPath: "/fake/shortcuts")
    static let fakeAutomator = URL(fileURLWithPath: "/fake/automator")

    /// Writes a `.workflow` bundle with an optional `NSServices` entry and `workflowMetaData`.
    @discardableResult
    static func makeWorkflow(in folder: URL, _ name: String, service: [String: Any]?, metadata: [String: Any]?) throws -> URL {
        let bundle = folder.appendingPathComponent("\(name).workflow", isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        if let service {
            let info: [String: Any] = ["NSServices": [service]]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
        }
        if let metadata {
            let document: [String: Any] = ["AMApplicationVersion": "2.10", "workflowMetaData": metadata]
            try PropertyListSerialization.data(fromPropertyList: document, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("document.wflow"))
        }
        return bundle
    }

    static func service(_ title: String, fileTypes: [String]? = nil, requiredApp: String? = nil, icon: String? = nil) -> [String: Any] {
        var service: [String: Any] = ["NSMenuItem": ["default": title], "NSMessage": "runWorkflowAsService"]
        if let fileTypes { service["NSSendFileTypes"] = fileTypes }
        if let requiredApp { service["NSRequiredContext"] = ["NSApplicationIdentifier": requiredApp] }
        if let icon { service["NSIconName"] = icon }
        return service
    }

    static func metadata(input: String, app: String? = nil, type: String = QuickActionService.servicesWorkflowType) -> [String: Any] {
        var metadata: [String: Any] = ["workflowTypeIdentifier": type, "serviceInputTypeIdentifier": input]
        if let app { metadata["serviceApplicationBundleID"] = app }
        return metadata
    }

    /// A Services folder with every kind of workflow the discovery must accept or skip.
    static func makeServicesFolder(_ directory: TemporaryDirectory) throws -> URL {
        let folder = try directory.createFolder("Services")
        try makeWorkflow(in: folder, "Resize", service: service("Resize Images", fileTypes: ["public.image"], icon: "photo"),
                         metadata: metadata(input: "com.apple.Automator.fileSystemObject.image"))
        try makeWorkflow(in: folder, "Folder Tool", service: service("Folder Tool"),
                         metadata: metadata(input: "com.apple.Automator.fileSystemObject.folder", app: "com.apple.finder"))
        try makeWorkflow(in: folder, "Any File", service: nil, metadata: metadata(input: "com.apple.Automator.fileSystemObject"))
        try makeWorkflow(in: folder, "Text Only", service: service("Text Only"), metadata: metadata(input: "com.apple.Automator.text"))
        try makeWorkflow(in: folder, "Safari Only", service: service("Safari Only", fileTypes: ["public.item"], requiredApp: "com.apple.Safari"),
                         metadata: nil)
        try makeWorkflow(in: folder, "Folder Action", service: nil,
                         metadata: metadata(input: "com.apple.Automator.fileSystemObject", type: "com.apple.Automator.folderAction"))
        try makeWorkflow(in: folder, "Legacy Files", service: ["NSMenuItem": ["default": "Legacy Files"], "NSSendTypes": ["NSFilenamesPboardType"]],
                         metadata: nil)
        _ = try directory.createFolder("Services/Broken.workflow")
        _ = try directory.createFile("Services/readme.txt", contents: "not a workflow")
        return folder
    }

    /// The physical path (`realpath`), as `pwd -P` prints it (`/private/var/…`).
    static func physicalPath(_ url: URL) -> String {
        guard let resolved = realpath(url.path, nil) else { return url.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    // MARK: - Shortcuts

    @Test func shortcutListsAreParsed() {
        let text = """
        Resize Images (0F3C0C1E-8A0B-4E63-9C6B-5A8E2C1D7F00)
        Make GIF

        Convert (small) (7D1B5E2A-3C4F-4A5B-8C9D-0E1F2A3B4C5D)
        Notes (draft)
        Make GIF
        """
        let shortcuts = QuickActionService.parseShortcutList(text)
        #expect(shortcuts.map(\.name) == ["Resize Images", "Make GIF", "Convert (small)", "Notes (draft)"])
        #expect(shortcuts[0].identifier == "0F3C0C1E-8A0B-4E63-9C6B-5A8E2C1D7F00")
        #expect(shortcuts[1].identifier == nil)
        #expect(shortcuts[3].identifier == nil)
        #expect(QuickActionService.parseShortcutList("").isEmpty)
    }

    @Test func theShortcutListIsCachedUntilInvalidatedOrRefreshed() async {
        let script = ProcessScript { _ in .text("One\nTwo\n") }
        let service = QuickActionService(processRunner: script, servicesFolders: [], shortcutsTool: Self.fakeShortcuts)
        #expect(await service.availableShortcuts().map(\.name) == ["One", "Two"])
        #expect(await service.availableShortcuts().count == 2)
        #expect(script.requests.count == 1)
        #expect(script.requests[0].executable == Self.fakeShortcuts)
        #expect(script.requests[0].arguments == ["list", "--show-identifiers"])
        #expect(script.requests[0].timeout == QuickActionService.listTimeout)
        _ = await service.availableShortcuts(refresh: true)
        #expect(script.requests.count == 2)
        service.invalidateShortcuts()
        _ = await service.availableShortcuts()
        #expect(script.requests.count == 3)
    }

    @Test func aFailingShortcutsToolYieldsNoShortcutsAndIsAskedAgain() async {
        let script = ProcessScript { _ in .failure(1, error: "Couldn’t communicate with a helper application.") }
        let service = QuickActionService(processRunner: script, servicesFolders: [], shortcutsTool: Self.fakeShortcuts)
        #expect(await service.availableShortcuts().isEmpty)
        #expect(await service.availableShortcuts().isEmpty)
        #expect(script.requests.count == 2)
    }

    @Test func shortcutsRunWithTheItemsAsArgumentArray() async throws {
        let script = ProcessScript()
        let service = QuickActionService(processRunner: script, servicesFolders: [], environment: ["HOME": "/fake/home"],
                                         shortcutsTool: Self.fakeShortcuts)
        let first = URL(fileURLWithPath: "/tmp/a b.jpg")
        let second = URL(fileURLWithPath: "/tmp/it's; rm -rf ~.png")
        try await service.runShortcut(named: "Resize Images", with: [first, second])
        let request = try #require(script.requests.first)
        #expect(request.executable == Self.fakeShortcuts)
        #expect(request.arguments == ["run", "Resize Images", "--input-path", first.path, "--input-path", second.path])
        #expect(request.timeout == nil)
        #expect(request.environment?["HOME"] == "/fake/home")
        // Automatic rules set a limit (RULE-005).
        try await service.runShortcut(named: "Resize Images", with: [first], timeout: .seconds(5))
        #expect(script.requests.last?.timeout == .seconds(5))
    }

    @Test func enabledShortcutsKeepTheUserOrderAndMissingOnesAreHidden() async throws {
        let directory = try TemporaryDirectory()
        let image = try directory.createFile("photo.jpg", contents: "x")
        let script = ProcessScript { _ in .text("B (0F3C0C1E-8A0B-4E63-9C6B-5A8E2C1D7F00)\nA\nC\n") }
        let service = QuickActionService(processRunner: script, servicesFolders: [], shortcutsTool: Self.fakeShortcuts)
        let menu = await service.menu(for: [image], enabledShortcuts: ["C", "Gone", "A", "C"])
        #expect(menu.shortcuts.map(\.name) == ["C", "A"])
        #expect(menu.workflows.isEmpty)
        #expect(!menu.isEmpty)

        let silent = ProcessScript()
        let withoutShortcuts = QuickActionService(processRunner: silent, servicesFolders: [], shortcutsTool: Self.fakeShortcuts)
        #expect(await withoutShortcuts.menu(for: [image], enabledShortcuts: []).isEmpty)
        #expect(silent.requests.isEmpty)
        #expect(await withoutShortcuts.menu(for: [], enabledShortcuts: ["A"]).isEmpty)
    }

    // MARK: - Automator workflows

    @Test func workflowsThatAcceptFilesOrFoldersAreDiscovered() async throws {
        let directory = try TemporaryDirectory()
        let folder = try Self.makeServicesFolder(directory)
        let service = QuickActionService(processRunner: ProcessScript(), servicesFolders: [folder, directory.url("Missing")])
        let workflows = await service.workflows()
        #expect(workflows.map(\.name) == ["Any File", "Folder Tool", "Legacy Files", "Resize Images"])
        let byName = Dictionary(uniqueKeysWithValues: workflows.map { ($0.name, $0) })
        #expect(byName["Resize Images"]?.acceptedContentTypes == ["public.image"])
        #expect(byName["Resize Images"]?.iconName == "photo")
        #expect(byName["Resize Images"]?.url.lastPathComponent == "Resize.workflow")
        #expect(byName["Folder Tool"]?.acceptedContentTypes == ["public.folder"])
        #expect(byName["Any File"]?.acceptedContentTypes == ["public.item"])
        #expect(byName["Legacy Files"]?.acceptedContentTypes == ["public.item"])
    }

    @Test func workflowsAreOfferedOnlyWhenTheyAcceptEveryItem() async throws {
        let directory = try TemporaryDirectory()
        let folder = try Self.makeServicesFolder(directory)
        let jpeg = try directory.createFile("Items/photo.jpg", data: Data([0xFF, 0xD8, 0xFF]))
        let png = try directory.createFile("Items/icon.png", contents: "x")
        let text = try directory.createFile("Items/notes.txt", contents: "text")
        let subfolder = try directory.createFolder("Items/Projects")
        let service = QuickActionService(processRunner: ProcessScript(), servicesFolders: [folder])

        let images = await service.menu(for: [jpeg, png], enabledShortcuts: [])
        #expect(images.workflows.map(\.name) == ["Any File", "Legacy Files", "Resize Images"])
        let mixed = await service.menu(for: [jpeg, text], enabledShortcuts: [])
        #expect(mixed.workflows.map(\.name) == ["Any File", "Legacy Files"])
        let folders = await service.menu(for: [subfolder], enabledShortcuts: [])
        #expect(folders.workflows.map(\.name) == ["Any File", "Folder Tool", "Legacy Files"])
        #expect(await service.workflows(accepting: []).isEmpty)
        #expect(await service.workflows(accepting: [.pdf]).map(\.name) == ["Any File", "Legacy Files"])
    }

    @Test func theWorkflowListIsCachedUntilAServicesFolderOrWorkflowChanges() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Services")
        let bundle = try Self.makeWorkflow(in: folder, "Resize", service: Self.service("Resize Images", fileTypes: ["public.image"]), metadata: nil)
        let info = bundle.appendingPathComponent("Contents/Info.plist")
        // Whole seconds survive the round trip through the file system exactly.
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: info.path)
        let service = QuickActionService(processRunner: ProcessScript(), servicesFolders: [folder])
        #expect(await service.workflows().map(\.name) == ["Resize Images"])

        // Same modification date: the cached description is used.
        try PropertyListSerialization.data(fromPropertyList: ["NSServices": [Self.service("Scale Images", fileTypes: ["public.image"])]],
                                           format: .xml, options: 0).write(to: info)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: info.path)
        #expect(await service.workflows().map(\.name) == ["Resize Images"])

        // A changed description and a new bundle are picked up.
        try FileManager.default.setAttributes([.modificationDate: date.addingTimeInterval(10)], ofItemAtPath: info.path)
        #expect(await service.workflows().map(\.name) == ["Scale Images"])
        try Self.makeWorkflow(in: folder, "Archive", service: Self.service("Archive Files", fileTypes: ["public.item"]), metadata: nil)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(20)], ofItemAtPath: folder.path)
        #expect(await service.workflows().map(\.name) == ["Archive Files", "Scale Images"])
    }

    @Test func workflowsRunThroughAutomatorWithArgumentArrays() async throws {
        let workflow = AutomatorWorkflow(url: URL(fileURLWithPath: "/Services/Resize.workflow"), name: "Resize Images",
                                         acceptedContentTypes: ["public.image"])
        let script = ProcessScript()
        let service = QuickActionService(processRunner: script, servicesFolders: [], automatorTool: Self.fakeAutomator)
        let one = URL(fileURLWithPath: "/tmp/a b.jpg")
        let two = URL(fileURLWithPath: "/tmp/c'd.png")

        try await service.runWorkflow(workflow, with: [one])
        #expect(script.requests.last?.executable == Self.fakeAutomator)
        #expect(script.requests.last?.arguments == ["-i", one.path, workflow.url.path])
        #expect(script.requests.last?.standardInput == nil)
        #expect(script.requests.last?.timeout == nil)

        try await service.runWorkflow(workflow, with: [one, two])
        #expect(script.requests.last?.arguments == ["-i", "-", workflow.url.path])
        #expect(script.requests.last?.standardInput == Data("\(one.path)\n\(two.path)\n".utf8))

        let newline = URL(fileURLWithPath: "/tmp/line\nbreak.jpg")
        let before = script.requests.count
        try await service.runWorkflow(workflow, with: [one, newline])
        #expect(script.requests.count == before + 2)
        #expect(script.requests.suffix(2).map(\.arguments) == [["-i", one.path, workflow.url.path], ["-i", newline.path, workflow.url.path]])

        try await service.runWorkflow(workflow, with: [])
        #expect(script.requests.last?.arguments == [workflow.url.path])
    }

    @Test func automatorInputTypesMapToContentTypes() {
        let map = QuickActionService.acceptedContentTypes(forAutomatorInputType:)
        #expect(map("com.apple.Automator.fileSystemObject") == ["public.item"])
        #expect(map("com.apple.Automator.fileSystemObject.folder") == ["public.folder"])
        #expect(map("com.apple.Automator.fileSystemObject.image") == ["public.image"])
        #expect(map("com.apple.Automator.fileSystemObject.movie") == ["public.movie"])
        #expect(map("com.apple.Automator.fileSystemObject.PDF") == ["com.adobe.pdf"])
        #expect(map("com.apple.Automator.fileSystemObject.somethingNew") == ["public.item"])
        #expect(map("com.apple.Automator.text") == nil)
        #expect(map("com.apple.Automator.nothing") == nil)
        #expect(map("com.apple.Automator.fileSystemObjectLike") == nil)
    }

    @Test func servicesFoldersAreTheUsersAndTheComputers() {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        #expect(QuickActionService.defaultServicesFolders(homeDirectory: home).map(\.path) == ["/Users/alex/Library/Services", "/Library/Services"])
    }

    // MARK: - Custom actions

    @Test func aCustomCommandReceivesEveryQuotedPathInTheCurrentFolder() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.createFolder("Home")
        let current = try directory.createFolder("Current Folder")
        let first = try directory.createFile("Current Folder/first file.txt", contents: "1")
        let second = try directory.createFile("Current Folder/it's second.txt", contents: "2")
        let service = QuickActionService(servicesFolders: [], environment: ["HOME": home.path])
        // The command line `CustomAction.commandLine` (ExplorerStores) builds for
        // `printf '%s\n' %F > "$HOME/out.txt"; pwd >> "$HOME/out.txt"`.
        let paths = [first, second].map { IntegrationSupport.shellQuoted($0.path) }.joined(separator: " ")
        let line = "printf '%s\\n' \(paths) > \"$HOME/out.txt\"; pwd -P >> \"$HOME/out.txt\""
        try await service.runCustomCommand(named: "List", executable: QuickActionService.shellURL, arguments: ["-lc", line],
                                           workingDirectory: current)
        let output = try String(contentsOf: home.appendingPathComponent("out.txt"), encoding: .utf8)
        #expect(output.split(separator: "\n").map(String.init) == [first.path, second.path, Self.physicalPath(current)])
    }

    @Test func aFailingCustomCommandReportsTheActionAndItsExitStatus() async throws {
        let directory = try TemporaryDirectory()
        let service = QuickActionService(servicesFolders: [], environment: ["HOME": directory.url.path])
        var caught: ExplorerError?
        do {
            try await service.runCustomCommand(named: "Deploy", executable: QuickActionService.shellURL,
                                               arguments: ["-lc", "echo 'first problem' >&2; echo 'second problem' >&2; exit 3"],
                                               workingDirectory: directory.url)
        } catch {
            caught = error
        }
        let error = try #require(caught)
        #expect(error.kind == .processFailed(exitStatus: 3))
        #expect(error.itemName == "Deploy")
        #expect(error.underlyingDescription == "first problem\nsecond problem")
        LocalizationOverride.withLanguage("en") {
            let text = QuickActionService.failureText(for: error, actionName: "Deploy")
            #expect(text.message == "“Deploy” failed with exit status 3.")
            #expect(text.details == "first problem\nsecond problem")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(QuickActionService.failureText(for: error, actionName: "Deploy").message == "„Deploy“ ist mit dem Exit-Status 3 fehlgeschlagen.")
        }
    }

    @Test func aToolThatCannotStartSaysSo() async throws {
        let script = ProcessScript { _ in ProcessScript.Response(thrown: ExplorerError(.processFailed(exitStatus: -1))) }
        let service = QuickActionService(processRunner: script, servicesFolders: [], shortcutsTool: Self.fakeShortcuts)
        var caught: ExplorerError?
        do {
            try await service.runShortcut(named: "Resize Images", with: [])
        } catch {
            caught = error
        }
        let error = try #require(caught)
        #expect(error.itemName == "Resize Images")
        LocalizationOverride.withLanguage("en") {
            #expect(QuickActionService.failureText(for: error, actionName: "Resize Images").message == "“Resize Images” couldn’t be run.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(QuickActionService.failureText(for: error, actionName: "Resize Images").message == "„Resize Images“ konnte nicht ausgeführt werden.")
        }
        let missing = QuickActionService(servicesFolders: [], shortcutsTool: URL(fileURLWithPath: "/nonexistent/shortcuts"))
        await #expect(throws: ExplorerError.self) { try await missing.runShortcut(named: "X", with: []) }
    }

    @Test func errorExcerptsKeepTheFirstNonEmptyLines() {
        #expect(QuickActionService.errorExcerpt("") == nil)
        #expect(QuickActionService.errorExcerpt("\n  \n") == nil)
        let text = (1 ... 8).map { "line \($0)" }.joined(separator: "\n\n")
        #expect(QuickActionService.errorExcerpt(text) == (1 ... 5).map { "line \($0)" }.joined(separator: "\n"))
    }
}

struct MarkupQuickActionTests {
    @MainActor @Test func markupIsOfferedOnlyForItemsTheExtensionAccepts() throws {
        #expect(!QuickActionService.canMarkup([]))
        #expect(!QuickActionService.markup([]))
        let directory = try TemporaryDirectory()
        let image = try Fixtures.writeImage(to: directory.url("photo.png"))
        // The Markup extension may be missing on a build machine; the query must answer either way.
        _ = QuickActionService.canMarkup([image])
        #expect(QuickActionService.markupServiceName.rawValue == "com.apple.MarkupUI.Markup")
    }
}
