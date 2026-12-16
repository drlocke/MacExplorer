import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers
@testable import ExplorerSystem

/// A Launch Services double that records every call; no real app is opened and no default
/// app of the user is changed.
final class WorkspaceRecorder: WorkspaceClient, @unchecked Sendable {
    enum Call: Hashable {
        case open([URL], app: URL)
        case openApplication(URL, arguments: [String], newInstance: Bool)
        case openURL(URL)
        case setDefaultForType(app: URL, type: String)
        case setDefaultForFile(app: URL, file: URL)
        case setDefaultForScheme(app: URL, scheme: String)
        case recycle([URL])
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    /// Default app per path extension ("txt" → TextEdit) or per full path.
    var defaultApps: [String: URL] = [:]
    /// Capable apps per path extension or full path.
    var capableApps: [String: [URL]] = [:]
    /// Default app per content type identifier.
    var typeDefaults: [String: URL] = [:]
    var bundles: [String: URL] = [:]
    var failingApps: Set<URL> = []
    var refusedTypes: Set<String> = []
    var openURLResult = true

    var calls: [Call] { lock.withLock { _calls } }

    private func record(_ call: Call) { lock.withLock { _calls.append(call) } }

    private func key(_ url: URL) -> [String] { [url.path, url.pathExtension.lowercased(), url.scheme ?? ""] }

    func applicationURL(toOpen url: URL) -> URL? { key(url).lazy.compactMap { self.defaultApps[$0] }.first }
    func applicationURLs(toOpen url: URL) -> [URL] {
        let apps = key(url).lazy.compactMap { self.capableApps[$0] }.first ?? []
        guard let first = applicationURL(toOpen: url) else { return apps }
        return [first] + apps.filter { $0 != first }
    }
    func applicationURL(toOpen contentType: UTType) -> URL? { typeDefaults[contentType.identifier] }
    func applicationURLs(toOpen contentType: UTType) -> [URL] { typeDefaults[contentType.identifier].map { [$0] } ?? [] }
    func applicationURL(bundleIdentifier: String) -> URL? { bundles[bundleIdentifier] }

    func setDefaultApplication(at applicationURL: URL, toOpen contentType: UTType) async throws {
        record(.setDefaultForType(app: applicationURL, type: contentType.identifier))
        if refusedTypes.contains(contentType.identifier) || failingApps.contains(applicationURL) {
            throw NSError(domain: NSOSStatusErrorDomain, code: -54)
        }
        typeDefaults[contentType.identifier] = applicationURL
    }

    func setDefaultApplication(at applicationURL: URL, toOpenFileAt url: URL) async throws {
        record(.setDefaultForFile(app: applicationURL, file: url))
        if failingApps.contains(applicationURL) { throw NSError(domain: NSOSStatusErrorDomain, code: -54) }
        defaultApps[url.path] = applicationURL
    }

    func setDefaultApplication(at applicationURL: URL, toOpenURLsWithScheme scheme: String) async throws {
        record(.setDefaultForScheme(app: applicationURL, scheme: scheme))
    }

    func open(_ urls: [URL], withApplicationAt applicationURL: URL, options: AppOpenOptions) async throws {
        record(.open(urls, app: applicationURL))
        if failingApps.contains(applicationURL) { throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError) }
    }

    func openApplication(at applicationURL: URL, options: AppOpenOptions) async throws {
        record(.openApplication(applicationURL, arguments: options.arguments, newInstance: options.createsNewApplicationInstance))
        if failingApps.contains(applicationURL) { throw NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError) }
    }

    func open(_ url: URL) -> Bool {
        record(.openURL(url))
        return openURLResult
    }

    func recycle(_ urls: [URL]) async throws -> [URL: URL] {
        record(.recycle(urls))
        return [:]
    }

    var setDefaultCalls: [Call] {
        calls.filter {
            switch $0 {
            case .setDefaultForType, .setDefaultForFile, .setDefaultForScheme: true
            default: false
            }
        }
    }
}

/// An in-memory preference store; nothing reaches the user's defaults.
final class PreferencesInMemory: SystemPreferencesStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    private(set) var synchronizedDomains: [PreferenceDomain] = []
    var synchronizeResult = true

    init(_ initial: [PreferenceDomain: [String: Any]] = [:]) {
        for (domain, entries) in initial {
            for (key, value) in entries { values[Self.key(key, domain)] = value }
        }
    }

    static func key(_ key: String, _ domain: PreferenceDomain) -> String { "\(domain.applicationID ?? "-")|\(domain.isAnyHost)|\(key)" }

    func value(forKey key: String, in domain: PreferenceDomain) -> Any? {
        lock.withLock { values[Self.key(key, domain)] }
    }

    func setValue(_ value: Any?, forKey key: String, in domain: PreferenceDomain) {
        lock.withLock { values[Self.key(key, domain)] = value }
    }

    @discardableResult
    func synchronize(_ domain: PreferenceDomain) -> Bool {
        lock.withLock { synchronizedDomains.append(domain) }
        return synchronizeResult
    }
}

/// A process runner that answers from a script and records every request.
final class ProcessScript: ProcessRunning, @unchecked Sendable {
    struct Response {
        var status: Int32 = 0
        var output: Data = Data()
        var error: String = ""
        var delay: Duration? = nil
        var thrown: ExplorerError? = nil
    }

    private let lock = NSLock()
    private var _requests: [ProcessRequest] = []
    private var running = 0
    private(set) var maximumConcurrency = 0
    /// Chooses the response for a request; the default is an empty success.
    var responder: @Sendable (ProcessRequest) -> Response = { _ in Response() }

    var requests: [ProcessRequest] { lock.withLock { _requests } }

    init(responder: @escaping @Sendable (ProcessRequest) -> Response = { _ in Response() }) {
        self.responder = responder
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        let response = lock.withLock { () -> Response in
            _requests.append(request)
            running += 1
            maximumConcurrency = max(maximumConcurrency, running)
            return responder(request)
        }
        defer { lock.withLock { running -= 1 } }
        if let delay = response.delay { try await Task.sleep(for: delay) }
        if let thrown = response.thrown { throw thrown }
        return ProcessResult(exitStatus: response.status, standardOutput: response.output, standardError: Data(response.error.utf8))
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let result = try await self.run(request)
                    continuation.yield(.standardOutput(result.standardOutput))
                    continuation.yield(.exited(status: result.exitStatus, terminatedBySignal: false))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

extension ProcessScript.Response {
    static func text(_ text: String, status: Int32 = 0) -> ProcessScript.Response {
        ProcessScript.Response(status: status, output: Data(text.utf8))
    }

    static func failure(_ status: Int32, error: String) -> ProcessScript.Response {
        ProcessScript.Response(status: status, error: error)
    }
}

/// A Trash inside a temporary folder.
final class TrashIntoFolder: ItemTrashing, @unchecked Sendable {
    let folder: URL
    private let lock = NSLock()
    private(set) var trashed: [URL] = []

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func trashItem(at url: URL) throws -> URL {
        var destination = folder.appendingPathComponent(url.lastPathComponent)
        var counter = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(counter) " + url.lastPathComponent)
            counter += 1
        }
        try FileManager.default.moveItem(at: url, to: destination)
        lock.withLock { trashed.append(destination) }
        return destination
    }
}

/// A scheduler whose time advances only when the test says so.
final class ManualWorkScheduler: DeferredWorkScheduling, @unchecked Sendable {
    final class Work: DeferredWork, @unchecked Sendable {
        let fireTime: Duration
        let interval: Duration?
        let action: @Sendable () async -> Void
        var nextFire: Duration
        var isCancelled = false

        init(fireTime: Duration, interval: Duration?, action: @escaping @Sendable () async -> Void) {
            self.fireTime = fireTime
            self.interval = interval
            self.action = action
            self.nextFire = fireTime
        }

        func cancel() { isCancelled = true }
    }

    private let lock = NSLock()
    private var now: Duration = .zero
    private var works: [Work] = []

    var pendingCount: Int { lock.withLock { works.filter { !$0.isCancelled }.count } }

    @discardableResult
    func schedule(after delay: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork {
        let work = lock.withLock { Work(fireTime: now + delay, interval: nil, action: action) }
        lock.withLock { works.append(work) }
        return work
    }

    @discardableResult
    func scheduleRepeating(every interval: Duration, _ action: @escaping @Sendable () async -> Void) -> any DeferredWork {
        let work = lock.withLock { Work(fireTime: now + interval, interval: interval, action: action) }
        lock.withLock { works.append(work) }
        return work
    }

    /// Advances the clock and runs every work that is due, in order.
    func advance(by duration: Duration) async {
        let target = lock.withLock { now + duration }
        while true {
            let due: Work? = lock.withLock {
                works.filter { !$0.isCancelled && $0.nextFire <= target }.min { $0.nextFire < $1.nextFire }
            }
            guard let due else { break }
            lock.withLock {
                now = due.nextFire
                if let interval = due.interval { due.nextFire = due.nextFire + interval } else { due.isCancelled = true }
            }
            await due.action()
        }
        lock.withLock { now = target }
    }
}

/// Test fixtures of app bundles with Info.plists.
enum AppBundleFixture {
    @discardableResult
    static func make(in folder: URL, name: String, bundleIdentifier: String, version: String = "1.0") throws -> URL {
        let bundle = folder.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = bundle.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleIdentifier, "CFBundleName": name, "CFBundleShortVersionString": version,
            "CFBundleVersion": version, "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return bundle
    }
}

/// Looks up a key in the English or German compiled table of this package.
func integrationString(_ key: String, language: String) -> String {
    LocalizationOverride.withLanguage(language) { locDynamic(key) }
}
