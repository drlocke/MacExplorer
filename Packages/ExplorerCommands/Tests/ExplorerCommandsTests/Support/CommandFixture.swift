import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// An app model over the Model's fakes with every handler of this package installed, stores in
/// a temporary folder, a private pasteboard and recording UI contracts. The fake tree lives under
/// ``root`` (`<temp>/root`), the fake home is `<root>/Users/alex`.
@MainActor
final class CommandFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let app: AppModel
    let dialogs = RecordingDialogPresenter()
    let actions = RecordingApplicationActions()
    let defaultBrowser = FakeDefaultFileBrowser(isDefault: false)
    let terminal = RecordingTerminal()
    let finder = RecordingFinder()
    let printer = RecordingPrinter()
    let launcher = RecordingLauncher()
    let services = RecordingServices()
    let textScale = FakeTextScale()
    let drives = RecordingDriveServices()
    let network = RecordingNetworkServices()
    let cloud = FakeCloudServices()
    let images = RecordingImageServices()
    let systemLinks = RecordingSystemLinks()
    let tools = RecordingToolServices()
    let quickActions = RecordingQuickActions()
    let ai = FakeAIServices()
    let music = RecordingMusic()
    let slideShow = RecordingSlideShow()
    let panels = RecordingPanels()
    let archiveEncodings = FakeArchiveEncodings()
    let editors = FakeEditorResolver()
    let versionProbe = FakeVersionProbe()
    let sharing = RecordingSharingPresenter()
    let notifications = RecordingNotificationPresenter()
    let operationServices: OperationServices
    let templates: FakeTemplates
    let environment: CommandEnvironment
    let handlers: CommandHandlerSet
    let root: String

    /// The recorders attached to windows and tabs (the models hold them weakly).
    private(set) var chromes: [UUID: RecordingChromeController] = [:]
    private(set) var previews: [UUID: RecordingPreviewController] = [:]
    private(set) var browsers: [UUID: RecordingBrowserViewController] = [:]

    var home: String { root + "/Users/alex" }
    var fileSystem: FakeFileSystem { fakes.fileSystem }
    var jobs: FakeJobBuilder { fakes.jobs }

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, app: AppModel, root: String) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.app = app
        self.root = root
        templates = FakeTemplates(list: NewItemTemplate.BuiltIn.allCases.prefix(5).map(NewItemTemplate.builtIn)
                                      + [.user(URL(filePath: root + "/Templates/Invoice.docx"), isFolder: false)],
                                  folder: URL(filePath: root + "/Templates", directoryHint: .isDirectory))
        operationServices = OperationServices.standard(applicationSupportDirectory: temp.url("support"), homeDirectory: URL(filePath: root + "/Users/alex"))
        environment = CommandEnvironment(application: actions, defaultFileBrowser: defaultBrowser, terminal: terminal, templates: templates,
                                         finder: finder, printer: printer, services: services, textScale: textScale, launcher: launcher,
                                         drives: drives, network: network, cloud: cloud, folderSharing: network, images: images,
                                         systemLinks: systemLinks, tools: tools, quickActions: quickActions, ai: ai, music: music,
                                         slideShow: slideShow, panels: panels, operationServices: operationServices)
        environment.archiveEncodings = archiveEncodings
        environment.editorResolver = editors
        environment.canComposeMail = { _ in true }
        environment.versionProbe = versionProbe
        app.dialogs = dialogs
        app.sharing = sharing
        app.notifications = notifications
        handlers = ExplorerCommandHandlers.install(in: app, environment: environment)
    }

    isolated deinit {
        app.tearDown()
    }

    /// A fixture; `settings` are stored before the model starts, `configure` scripts the fakes.
    static func make(settings: [String: SettingValue] = [:], configure: (FakeServices, String) -> Void = { _, _ in }) async throws -> CommandFixture {
        let temp = try TemporaryDirectory(prefix: "ExplorerCommandsTests")
        let root = try temp.createFolder("root").commandPath
        let pasteboard = TestPasteboard()
        let fakes = FakeServices(homeDirectory: URL(filePath: root + "/Users/alex", directoryHint: .isDirectory), pasteboard: pasteboard.pasteboard)
        fakes.fileSystem.addFolder(root + "/Users/alex")
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies", "Library"] {
            fakes.fileSystem.addFolder(root + "/Users/alex/" + folder)
            // The standard folders also exist on disk, so the stores' bookmarks (pins, recent
            // destinations) resolve.
            _ = try temp.createFolder("root/Users/alex/" + folder)
        }
        configure(fakes, root)
        let app = await ModelTestHarness.makeApp(fakes: fakes, storeDirectory: temp.url("store"), settings: settings)
        return CommandFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, app: app, root: root)
    }

    // MARK: Paths

    /// A URL under the fake home.
    func url(_ relativePath: String) -> URL {
        URL(filePath: relativePath.isEmpty ? home : home + "/" + relativePath)
    }

    /// A folder URL under the fake home.
    func folderURL(_ relativePath: String) -> URL {
        URL(filePath: relativePath.isEmpty ? home : home + "/" + relativePath, directoryHint: .isDirectory)
    }

    /// A folder location under the fake home.
    func location(_ relativePath: String) -> Location {
        .folder(folderURL(relativePath))
    }

    /// The item identity of a path under the fake home.
    func id(_ relativePath: String) -> ItemID {
        ItemID(url: url(relativePath))
    }

    /// Adds files to a folder under home.
    @discardableResult
    func files(_ names: [String], in folder: String, size: Int64 = 1_024) -> [FileItem] {
        fileSystem.addFolder(home + "/" + folder)
        return names.map { fileSystem.addFile(home + "/" + folder + "/" + $0, size: size) }
    }

    /// Adds a folder under home.
    @discardableResult
    func folder(_ relativePath: String) -> FileItem {
        fileSystem.addFolder(home + "/" + relativePath)
    }

    /// Adds a folder under home that also exists on disk (bookmarks of stores resolve it).
    @discardableResult
    func realFolder(_ relativePath: String) throws -> FileItem {
        _ = try temp.createFolder("root/Users/alex/" + relativePath)
        return folder(relativePath)
    }

    // MARK: Windows

    /// Opens a key window at a folder under home with recording chrome, preview and browser
    /// view, and waits until its contents are loaded.
    @discardableResult
    func openWindow(at relativePath: String) async throws -> WindowModel {
        try await openWindow(at: location(relativePath))
    }

    /// Opens a key window at a location and waits until it settled.
    @discardableResult
    func openWindow(at location: Location) async throws -> WindowModel {
        let window = await app.openWindow(at: location)
        attach(window)
        app.keyWindowID = window.id
        try await waitUntilLoaded(window.activeTab)
        return window
    }

    /// Attaches recording contracts to a window and its tabs.
    func attach(_ window: WindowModel) {
        let chrome = chromes[window.id] ?? RecordingChromeController()
        chromes[window.id] = chrome
        window.chrome = chrome
        let preview = previews[window.id] ?? RecordingPreviewController()
        previews[window.id] = preview
        window.preview = preview
        for tab in window.tabs { attach(tab) }
    }

    /// Attaches a recording browser view to a tab.
    @discardableResult
    func attach(_ tab: TabModel) -> RecordingBrowserViewController {
        let browser = browsers[tab.id] ?? RecordingBrowserViewController()
        browsers[tab.id] = browser
        tab.browserView = browser
        return browser
    }

    func chrome(_ window: WindowModel) -> RecordingChromeController { chromes[window.id] ?? RecordingChromeController() }
    func preview(_ window: WindowModel) -> RecordingPreviewController { previews[window.id] ?? RecordingPreviewController() }
    func browser(_ tab: TabModel?) -> RecordingBrowserViewController? { tab.flatMap { browsers[$0.id] } }

    /// Waits until a tab shows its loaded contents.
    func waitUntilLoaded(_ tab: TabModel?) async throws {
        guard let tab else { throw FixtureError.missingTab }
        // Bounded, but generous: under parallel builds the first listing took more than 5 s.
        try await eventuallyOnMain(timeout: .seconds(20), "tab loads \(tab.location)") {
            guard let directory = tab.directory else { return tab.placeholder != nil }
            switch directory.loadState {
            case .loaded, .failed, .stopped: return !tab.contents.isArranging && !tab.isNavigating
            default: return false
            }
        }
    }

    /// Selects items of a tab by their paths under home and waits until the selection holds.
    func select(_ relativePaths: [String], in tab: TabModel?) async throws {
        guard let tab else { throw FixtureError.missingTab }
        let ids = relativePaths.map(id)
        try await eventuallyOnMain("items appear") { ids.allSatisfy { tab.contents.item(withID: $0) != nil } }
        tab.selection.setSelection(ids, focus: ids.first)
    }

    /// Lets main-actor tasks run.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
        for _ in 0..<5 { await Task.yield() }
    }

    /// Replaces the mounted volumes and waits until the model mirrors them.
    func setVolumes(_ volumes: [VolumeRecord], unmounted: [UnmountedDisk] = []) async throws {
        let list = VolumeList(volumes: volumes, unmountedDisks: unmounted)
        fakes.volumes.send(.volumesChanged(list))
        try await eventuallyOnMain("volumes propagate") { self.app.volumes == list }
    }

    /// Changes a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ value: Value, for key: SettingKey<Value>) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain("setting \(key.name) propagates") { self.app.settings[key] == value }
    }

    /// Waits until a setting has a value (commands write through the store).
    func waitForSetting<Value: Equatable>(_ key: SettingKey<Value>, _ value: Value) async throws {
        try await eventuallyOnMain("setting \(key.name) = \(value)") { self.app.settings[key] == value }
    }

    // MARK: Commands

    /// The menu-bar context of a window (the key window by default).
    func context(_ window: WindowModel? = nil, surface: CommandSurface = .menuBar, modifiers: CommandModifiers = [],
                 payload: CommandPayload? = nil) -> CommandContext {
        app.dispatcher.context(for: window, surface: surface, modifiers: modifiers, payload: payload)
    }

    /// The state of a command in the key window's menu-bar context.
    func state(_ command: CommandID, surface: CommandSurface = .menuBar, payload: CommandPayload? = nil) -> CommandState {
        app.dispatcher.state(of: command, in: context(surface: surface, payload: payload))
    }

    /// Performs a command in the key window's menu-bar context.
    @discardableResult
    func perform(_ command: CommandID, surface: CommandSurface = .menuBar, modifiers: CommandModifiers = [],
                 payload: CommandPayload? = nil) async -> CommandResult {
        await app.dispatcher.perform(command, in: context(surface: surface, modifiers: modifiers, payload: payload))
    }

    /// The title a surface shows for a command in a context.
    func title(_ command: CommandID, in context: CommandContext) -> String {
        app.dispatcher.title(of: command, state: app.dispatcher.state(of: command, in: context), context: context)
    }

    /// The texts posted to VoiceOver, after letting the announcement queue drain (0.5 s apart).
    func postedAnnouncements() -> [String] {
        for _ in 0..<12 { fakes.scheduler.advance(by: 0.6) }
        return app.announcements.log.map(\.text)
    }

    /// The last built intent.
    var lastIntent: FileOperationIntent? { jobs.intents.last }
}

enum FixtureError: Error {
    case missingTab
    case missingJob
}
