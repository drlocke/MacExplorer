import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// An app model whose file system, folder watching, clock and operation engine are the real ones
/// over a home folder in a ``TemporaryDirectory`` (NAV-G001, DEV-060, OPS-007, VIEW-193); every
/// other service is a fake. The engine's Trash is a folder of the fixture, never the user's Trash,
/// and its conflicts, errors and questions go to the recording dialog presenter.
@MainActor
final class LiveModelFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let app: AppModel
    let dialogs: RecordingDialogPresenter
    /// The home folder (`<temp>/Users/alex`).
    let home: URL

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, app: AppModel, home: URL) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.app = app
        self.home = home
        dialogs = RecordingDialogPresenter()
        app.dialogs = dialogs
    }

    isolated deinit {
        app.tearDown()
    }

    /// A fixture; `configure` changes the services before the app model is built (live Quick
    /// Look files, archives …).
    static func make(settings: [String: SettingValue] = [:],
                     configure: (inout AppServices, TemporaryDirectory) throws -> Void = { _, _ in }) async throws -> LiveModelFixture {
        let temp = try TemporaryDirectory(prefix: "ExplorerModelLiveTests")
        let home = try temp.createFolder("Users/alex")
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
            _ = try temp.createFolder("Users/alex/" + folder)
        }
        let pasteboard = TestPasteboard()
        let fakes = FakeServices(homeDirectory: home, pasteboard: pasteboard.pasteboard)
        var services = fakes.makeAppServices()
        let fileSystem = FileSystemService()
        services.fileSystem = fileSystem
        services.lister = fileSystem.lister
        services.details = fileSystem
        services.watcher = DirectoryWatchHubAdapter(hub: DirectoryWatchHub())
        services.folderAccess = LiveFolderAccess()
        services.scheduler = SystemScheduler.shared
        var operationServices = OperationServices.standard(applicationSupportDirectory: temp.url("Application Support"), homeDirectory: home)
        operationServices.trash = FolderTrash(folder: temp.url("Trash"))
        let processRunner = ProcessRunner()
        // Undo writes tags and other metadata back, as in the app (`AppServices.live`).
        operationServices.metadataRestorer = WriterUndoRestorer(dependencies: WriterUndo.Dependencies(passwords: ArchivePasswordStore(), processRunner: processRunner))
        // Conflicts, errors and questions reach the fixture's recording presenter.
        let bridge = OperationDialogBridge()
        services.dialogBridge = bridge
        services.operations = FileOperationEngine(services: operationServices, interaction: bridge.interaction())
        services.jobs = LiveJobFactory(services: operationServices, archiveReader: ArchiveReader(processRunner: processRunner), processRunner: processRunner)
        services.undo = LiveUndoExecutor(services: operationServices)
        try configure(&services, temp)
        let stores = await ModelTestHarness.makeStores(directory: temp.url("store"), homeDirectory: home, settings: settings)
        let app = AppModel(services: services, stores: stores)
        return LiveModelFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, app: app, home: home)
    }

    /// A URL under the home folder.
    func url(_ relativePath: String, isDirectory: Bool = false) -> URL {
        home.appending(path: relativePath, directoryHint: isDirectory ? .isDirectory : .notDirectory)
    }

    /// Opens a window at a folder under the home folder and waits until it listed.
    func openWindow(at relativePath: String) async throws -> WindowModel {
        let window = await app.openWindow(at: .folder(url(relativePath, isDirectory: true)))
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain(timeout: ModelFixture.loadTimeout, "tab loads \(tab.location)") {
            guard let directory = tab.directory else { return false }
            if case .loaded = directory.loadState { return !tab.contents.isArranging && !tab.isNavigating }
            return false
        }
        return window
    }

    /// Every `.DS_Store` file below the fixture's folder.
    func dsStoreFiles() -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: temp.url.path) else { return [] }
        return enumerator.compactMap { $0 as? String }.filter { ($0 as NSString).lastPathComponent == ".DS_Store" }
    }
}
