import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerStores

/// A controllable clock for deterministic frecency, LRU and backup names.
final class TestClock: Sendable {
    private let date: Mutex<Date>

    init(_ start: Date = Date(timeIntervalSinceReferenceDate: 800_000_000)) {
        date = Mutex(start)
    }

    var now: Date { date.withLock { $0 } }

    func advance(by seconds: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(seconds) }
    }

    func set(_ newDate: Date) {
        date.withLock { $0 = newDate }
    }

    var storeClock: StoreClock { StoreClock { [self] in now } }
}

/// A temporary store directory and a temporary home folder with the standard folders, so no
/// test touches the user's real data.
struct StoreFixture {
    let temp: TemporaryDirectory
    let clock: TestClock
    let home: URL
    let directory: StoreDirectory
    var environment: StoreEnvironment

    static let standardFolders = ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"]

    init(standardFolders: [String] = StoreFixture.standardFolders, coalescing: Duration = .milliseconds(10)) throws {
        temp = try TemporaryDirectory(prefix: "ExplorerStoresTests")
        clock = TestClock()
        home = try temp.createFolder("home")
        for folder in standardFolders { _ = try temp.createFolder("home/" + folder) }
        directory = StoreDirectory(url: temp.url("store"))
        environment = StoreEnvironment(directory: directory, clock: clock.storeClock, homeDirectory: home, coalescingInterval: coalescing)
    }

    /// A URL inside the temporary folder.
    func url(_ relativePath: String) -> URL { temp.url(relativePath) }

    /// Creates a folder inside the temporary folder.
    @discardableResult
    func folder(_ relativePath: String) throws -> URL { try temp.createFolder(relativePath) }

    /// Creates a file inside the temporary folder.
    @discardableResult
    func file(_ relativePath: String, contents: String = "x") throws -> URL { try temp.createFile(relativePath, contents: contents) }

    /// The URL of a store file.
    func storeFile(_ name: String) -> URL { directory.fileURL(name) }

    /// Writes raw bytes as a store file.
    func writeStoreFile(_ name: String, _ text: String) throws {
        try FileManager.default.createDirectory(at: directory.url, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: storeFile(name))
    }

    /// The JSON object of a store file.
    func storeJSON(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: storeFile(name))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The names in `Backups/`.
    func backups() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.backupsURL.path)) ?? []).sorted()
    }

    /// Whether a store file exists.
    func storeFileExists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: storeFile(name).path)
    }

    /// Default Quick access options for the temporary home.
    var quickAccessOptions: QuickAccessStore.Options { .defaults(inHome: home) }

    /// Recent items options that do not exclude the temporary folder.
    func recentItemsOptions(onFolderRecorded: (@Sendable (URL) -> Void)? = nil) -> RecentItemsStore.Options {
        RecentItemsStore.Options(excludedRoots: [], onFolderRecorded: onFolderRecorded)
    }
}

/// Settings wiring that never touches the real defaults, managed preferences or Finder.
struct SettingsFixture {
    let storage: InMemorySettingsStorage
    var managed: [String: SettingValue]
    var finder: [String: [String: SettingValue]]
    var arguments: [String]

    init(storage: InMemorySettingsStorage = InMemorySettingsStorage(), managed: [String: SettingValue] = [:], finder: [String: [String: SettingValue]] = [:], arguments: [String] = []) {
        self.storage = storage
        self.managed = managed
        self.finder = finder
        self.arguments = arguments
    }

    func options(schemaVersion: Int = SettingsMigration.currentSchemaVersion, steps: [Int: SettingsMigration.Step] = SettingsMigration.steps, seeds: Bool = true) -> SettingsStore.Options {
        SettingsStore.Options(
            storage: storage,
            managedPreferences: StaticManagedPreferences(managed),
            launchArguments: arguments,
            finderPreferences: FinderPreferencesReader(domains: StaticPreferenceDomains(finder)),
            seedsFromFinder: seeds,
            coalescingInterval: .milliseconds(10),
            schemaVersion: schemaVersion,
            migrationSteps: steps
        )
    }

    /// Opens the settings together with its linked stores.
    func open(_ fixture: StoreFixture, schemaVersion: Int = SettingsMigration.currentSchemaVersion, steps: [Int: SettingsMigration.Step] = SettingsMigration.steps, seeds: Bool = true) -> (SettingsStore, KeyBindingsStore, CommandBarLayoutStore) {
        let keyBindings = KeyBindingsStore.openSynchronously(fixture.environment)
        let commandBar = CommandBarLayoutStore.openSynchronously(fixture.environment)
        let settings = SettingsStore.openSynchronously(fixture.environment, keyBindings: keyBindings, commandBar: commandBar, options: options(schemaVersion: schemaVersion, steps: steps, seeds: seeds))
        return (settings, keyBindings, commandBar)
    }

    /// The stored settings document as a JSON object.
    func document() throws -> [String: Any] {
        let data = try #require(storage.documentData(forKey: SettingsStore.documentKey))
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// The stored `values` map.
    func storedValues() throws -> [String: Any] {
        try #require(try document()["values"] as? [String: Any])
    }
}

/// Records every element of a stream (for change-notification tests).
final class StreamRecorder<Element: Sendable>: Sendable {
    private let storage = Mutex<[Element]>([])
    private let task = Mutex<Task<Void, Never>?>(nil)

    init(_ stream: AsyncStream<Element>) {
        let started = Task { [weak self] in
            for await element in stream { self?.append(element) }
        }
        task.withLock { $0 = started }
    }

    private func append(_ element: Element) {
        storage.withLock { $0.append(element) }
    }

    /// The elements received so far.
    var elements: [Element] { storage.withLock { $0 } }

    /// Stops recording.
    func cancel() {
        task.withLock { $0?.cancel() }
    }

    deinit {
        task.withLock { $0?.cancel() }
    }
}

/// Preference domains whose values a test can change (Finder changes while MacExplorer runs).
/// It records every read, and has no way to write a real domain.
final class MutablePreferenceDomains: PreferenceDomainReading {
    private let values = Mutex<[String: [String: SettingValue]]>([:])
    private let reads = Mutex(0)

    init(_ initial: [String: [String: SettingValue]] = [:]) {
        values.withLock { $0 = initial }
    }

    func set(_ value: SettingValue?, forKey key: String, inDomain domain: String) {
        values.withLock { $0[domain, default: [:]][key] = value }
    }

    func value(forKey key: String, inDomain domain: String?) -> Any? {
        reads.withLock { $0 += 1 }
        let snapshot = values.withLock { $0 }
        return StaticPreferenceDomains(snapshot).value(forKey: key, inDomain: domain)
    }

    var readCount: Int { reads.withLock { $0 } }
    var snapshot: [String: [String: SettingValue]] { values.withLock { $0 } }
}
