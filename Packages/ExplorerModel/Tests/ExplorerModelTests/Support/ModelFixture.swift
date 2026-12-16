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

/// An app model over fakes, stores in a temporary folder and a private pasteboard. Paths of the
/// fake file system live under ``root`` (a real temporary folder, so bookmark tests can create
/// the same folders on disk).
@MainActor
final class ModelFixture {
    let temp: TemporaryDirectory
    let testPasteboard: TestPasteboard
    let fakes: FakeServices
    let app: AppModel
    let dialogs: RecordingDialogPresenter
    let notifications: RecordingNotificationPresenter

    /// The root of the fake tree (`<temp>/root`).
    let root: String
    /// The fake home folder (`<root>/Users/alex`).
    var home: String { root + "/Users/alex" }

    private init(temp: TemporaryDirectory, testPasteboard: TestPasteboard, fakes: FakeServices, app: AppModel, root: String) {
        self.temp = temp
        self.testPasteboard = testPasteboard
        self.fakes = fakes
        self.app = app
        self.root = root
        dialogs = RecordingDialogPresenter()
        notifications = RecordingNotificationPresenter()
        app.dialogs = dialogs
        app.notifications = notifications
    }

    isolated deinit {
        app.tearDown()
    }

    /// A fixture; `settings` are stored before the model starts, `configure` scripts the fakes.
    static func make(settings: [String: SettingValue] = [:], configure: (FakeServices, String) -> Void = { _, _ in }) async throws -> ModelFixture {
        let temp = try TemporaryDirectory(prefix: "ExplorerModelTests")
        let rootURL = try temp.createFolder("root")
        let root = rootURL.modelPath
        let pasteboard = TestPasteboard()
        let fakes = FakeServices(homeDirectory: URL(filePath: root + "/Users/alex", directoryHint: .isDirectory), pasteboard: pasteboard.pasteboard)
        fakes.fileSystem.addFolder(root + "/Users/alex")
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
            fakes.fileSystem.addFolder(root + "/Users/alex/" + folder)
        }
        configure(fakes, root)
        let app = await ModelTestHarness.makeApp(fakes: fakes, storeDirectory: temp.url("store"), settings: settings)
        return ModelFixture(temp: temp, testPasteboard: pasteboard, fakes: fakes, app: app, root: root)
    }

    /// The deadline of the fixture's own waits (loading, settings): generous, because other
    /// packages build and test in parallel on the same machine.
    static let loadTimeout: Duration = .seconds(15)

    var fileSystem: FakeFileSystem { fakes.fileSystem }
    var scheduler: ManualScheduler { fakes.scheduler }

    /// A folder URL under the fake home.
    func url(_ relativePath: String) -> URL {
        URL(filePath: home + "/" + relativePath)
    }

    /// A folder location under the fake home.
    func location(_ relativePath: String) -> Location {
        .folderLocation(URL(filePath: relativePath.isEmpty ? home : home + "/" + relativePath, directoryHint: .isDirectory))
    }

    /// Adds files `name` to a folder under home.
    @discardableResult
    func files(_ names: [String], in folder: String, size: Int64 = 1_024) -> [FileItem] {
        fileSystem.addFolder(home + "/" + folder)
        return names.map { fileSystem.addFile(home + "/" + folder + "/" + $0, size: size) }
    }

    /// The item identity of a path under home.
    func id(_ relativePath: String) -> ItemID {
        ItemID(url: URL(filePath: home + "/" + relativePath))
    }

    /// Opens a window at a folder under home and waits until its contents are loaded.
    @discardableResult
    func openWindow(at relativePath: String) async throws -> WindowModel {
        let window = await app.openWindow(at: location(relativePath))
        try await waitUntilLoaded(window.activeTab)
        return window
    }

    /// Waits until a tab shows its loaded contents.
    func waitUntilLoaded(_ tab: TabModel?) async throws {
        guard let tab else { throw FixtureError.missingTab }
        try await eventuallyOnMain(timeout: Self.loadTimeout, "tab loads \(tab.location)") {
            guard let directory = tab.directory else { return tab.placeholder != nil }
            switch directory.loadState {
            case .loaded, .failed, .stopped: return !tab.contents.isArranging && !tab.isNavigating
            default: return false
            }
        }
    }

    /// Waits a moment for main-actor tasks to run.
    func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
        for _ in 0..<5 { await Task.yield() }
    }

    /// Changes a setting and waits until the model mirrors it.
    func set<Value: Equatable>(_ value: Value, for key: SettingKey<Value>) async throws {
        _ = app.stores.settings.set(value, for: key)
        try await eventuallyOnMain(timeout: Self.loadTimeout, "setting \(key.name) propagates") { self.app.settings[key] == value }
    }
}

enum FixtureError: Error {
    case missingTab
}

extension FileItem {
    /// A test file item.
    static func file(_ path: String, size: Int64 = 1_024, modified: Date? = nil, kind: ItemKind = .file, flags: ItemFlags = []) -> FileItem {
        FileItem(url: URL(filePath: path), kind: kind, typeDescription: "Document", size: size, dateModified: modified, flags: flags)
    }

    /// A test folder item.
    static func folder(_ path: String) -> FileItem {
        FileItem(url: URL(filePath: path, directoryHint: .isDirectory), kind: .folder, typeDescription: "Folder")
    }
}

/// ``eventuallyOnMain(timeout:interval:_:_:)`` for conditions that await (store reads): polls on
/// the main actor, so the condition may use main-actor state.
@MainActor
func eventuallyAsyncOnMain(timeout: Duration = .seconds(5), _ message: @autoclosure () -> String = "",
                           _ condition: @MainActor () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if try await condition() { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    if try await condition() { return }
    throw EventuallyTimeoutError(timeout: timeout, message: message())
}
