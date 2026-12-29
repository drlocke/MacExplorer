import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers
@testable import ExplorerSystem

// Fakes of the network services (Bonjour, multicast discovery, TCP probes, NetFS, Keychain,
// workspace), shared by the Network test files.

/// Bonjour results injected by the test; resolution answers from a table.
final class DeviceFakeBonjour: BonjourBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    private let hub = DeviceEventHub<BonjourBrowseEvent>()
    private var endpoints: [BonjourServiceID: ResolvedEndpoint] = [:]
    private var browsedTypes: [[String]] = []
    private var resolveLog: [BonjourServiceID] = []
    private var running = 0
    private var peak = 0
    private let resolveDelay: Duration

    init(resolveDelay: Duration = .zero) {
        self.resolveDelay = resolveDelay
    }

    func setEndpoint(_ endpoint: ResolvedEndpoint, for id: BonjourServiceID) { lock.withLock { endpoints[id] = endpoint } }
    func emit(_ event: BonjourBrowseEvent) { hub.publish(event) }
    var browseRequests: [[String]] { lock.withLock { browsedTypes } }
    var resolvedServices: [BonjourServiceID] { lock.withLock { resolveLog } }
    var peakConcurrentResolves: Int { lock.withLock { peak } }
    var subscriberCount: Int { hub.subscriberCount }

    func browse(types: [String]) -> AsyncStream<BonjourBrowseEvent> {
        lock.withLock { browsedTypes.append(types) }
        return hub.subscribe()
    }

    func resolve(_ service: BonjourServiceID, timeout: Duration) async throws -> ResolvedEndpoint {
        lock.withLock {
            resolveLog.append(service)
            running += 1
            peak = max(peak, running)
        }
        defer { lock.withLock { running -= 1 } }
        if resolveDelay > .zero { try await Task.sleep(for: resolveDelay) }
        guard let endpoint = lock.withLock({ endpoints[service] }) else { throw ExplorerError(.timeout, itemName: service.name) }
        return endpoint
    }
}

/// Fixed WS-Discovery/SSDP rounds.
final class DeviceFakeDeviceDiscovery: DeviceDiscovering, @unchecked Sendable {
    private let lock = NSLock()
    private var result: DeviceDiscoveryResult
    private var rounds = 0

    init(_ result: DeviceDiscoveryResult = .devices([])) {
        self.result = result
    }

    func set(_ result: DeviceDiscoveryResult) { lock.withLock { self.result = result } }
    var roundCount: Int { lock.withLock { rounds } }

    func discover(duration: Duration) async -> DeviceDiscoveryResult {
        lock.withLock {
            rounds += 1
            return result
        }
    }
}

/// TCP probes with fixed answers per host, a delay and concurrency tracking.
final class DeviceFakeTCPProber: TCPProbing, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: TCPProbeResult] = [:]
    private var log: [(String, UInt16)] = []
    private var running = 0
    private var peak = 0
    private let delay: Duration

    init(delay: Duration = .zero, answers: [String: TCPProbeResult] = [:]) {
        self.delay = delay
        self.answers = answers
    }

    func set(_ result: TCPProbeResult, for host: String) { lock.withLock { answers[host] = result } }
    var probes: [(host: String, port: UInt16)] { lock.withLock { log.map { ($0.0, $0.1) } } }
    var peakConcurrency: Int { lock.withLock { peak } }

    func probe(host: String, port: UInt16, timeout: Duration) async -> TCPProbeResult {
        lock.withLock {
            log.append((host, port))
            running += 1
            peak = max(peak, running)
        }
        if delay > .zero { try? await Task.sleep(for: delay) }
        return lock.withLock {
            running -= 1
            return answers[host] ?? answers[host.lowercased()] ?? .closed
        }
    }
}

/// NetFS with recorded options and scripted results.
final class DeviceFakeNetFS: NetFSMounting, @unchecked Sendable {
    struct Call: Sendable {
        var url: URL
        var mountPath: URL?
        var options: NetFSMountOptions
    }

    private let lock = NSLock()
    private var log: [Call] = []
    private var results: [String: Result<[URL], NetFSMountFailure>] = [:]
    private var refusal: Int32?
    private var fallback: Result<[URL], NetFSMountFailure> = .success([URL(fileURLWithPath: "/Volumes/share", isDirectory: true)])

    var calls: [Call] { lock.withLock { log } }

    /// The result for mounts of a host.
    func set(_ result: Result<[URL], NetFSMountFailure>, forHost host: String) { lock.withLock { results[host.lowercased()] = result } }
    /// Mounts with a saved login fail with this status (SRV-011).
    func refuseCredentials(status: Int32) { lock.withLock { refusal = status } }
    func setFallback(_ result: Result<[URL], NetFSMountFailure>) { lock.withLock { fallback = result } }

    func mount(_ url: URL, at mountPath: URL?, options: NetFSMountOptions) async throws -> [URL] {
        let result = lock.withLock { () -> Result<[URL], NetFSMountFailure> in
            log.append(Call(url: url, mountPath: mountPath, options: options))
            if let refusal, options.credentials != nil { return .failure(NetFSMountFailure(status: refusal)) }
            return results[url.host(percentEncoded: false)?.lowercased() ?? ""] ?? fallback
        }
        return try result.get()
    }
}

/// A fake network file-system installation (`/System/Library/Filesystems`, `/sbin`).
struct DeviceFakeProtocolSupport {
    let directory: URL

    /// Installs the given file systems into a temporary folder.
    static func make(in root: URL, installed: [NetworkFileSystem]) throws -> NetworkProtocolSupport {
        let filesystems = root.appendingPathComponent("Filesystems", isDirectory: true)
        let tools = root.appendingPathComponent("sbin", isDirectory: true)
        try FileManager.default.createDirectory(at: filesystems, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        for fileSystem in installed {
            try FileManager.default.createDirectory(at: filesystems.appendingPathComponent(fileSystem.bundleName + ".fs"), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: tools.appendingPathComponent(fileSystem.mountToolName).path, contents: Data())
        }
        return NetworkProtocolSupport(filesystemsDirectory: filesystems, toolsDirectory: tools)
    }
}

/// Internet-password items in memory (tests never touch the user's Keychain).
final class DeviceFakeInternetKeychain: InternetPasswordKeychain, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [SavedServerCredential]
    private var deletes: [(String, String?, String?)] = []

    init(_ items: [SavedServerCredential] = []) {
        stored = items
    }

    var remaining: [SavedServerCredential] { lock.withLock { stored } }
    var deleteRequests: [(server: String, account: String?, protocolCode: String?)] { lock.withLock { deletes.map { ($0.0, $0.1, $0.2) } } }

    func items(server: String, protocolCode: String?) throws -> [SavedServerCredential] {
        lock.withLock { stored.filter { $0.server == server && (protocolCode == nil || $0.protocolCode == protocolCode) } }
    }

    func delete(server: String, account: String?, protocolCode: String?) throws -> Int {
        lock.withLock {
            deletes.append((server, account, protocolCode))
            let before = stored.count
            stored.removeAll { $0.server == server && (account == nil || $0.account == account) && (protocolCode == nil || $0.protocolCode == protocolCode) }
            return before - stored.count
        }
    }
}

/// Records workspace calls of remote access.
final class DeviceFakeWorkspace: RemoteAccessWorkspace, @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [URL] = []
    private var openedWith: [([URL], URL)] = []
    private var applications: [String: URL]
    private var defaultHandlers: [String: URL]
    private var typeHandlers: [URL]
    private var failure: (any Error)?

    init(applications: [String: URL] = [:], defaultHandlers: [String: URL] = [:], typeHandlers: [URL] = []) {
        self.applications = applications
        self.defaultHandlers = defaultHandlers
        self.typeHandlers = typeHandlers
    }

    func fail(with error: (any Error)?) { lock.withLock { failure = error } }
    var openedURLs: [URL] { lock.withLock { opened } }
    var openedWithApplication: [(urls: [URL], application: URL)] { lock.withLock { openedWith.map { ($0.0, $0.1) } } }

    func open(_ url: URL) async throws {
        try lock.withLock {
            if let failure { throw failure }
            opened.append(url)
        }
    }

    func open(_ urls: [URL], withApplicationAt application: URL) async throws {
        try lock.withLock {
            if let failure { throw failure }
            openedWith.append((urls, application))
        }
    }

    func applicationURL(bundleIdentifier: String) -> URL? { lock.withLock { applications[bundleIdentifier] } }
    func defaultApplication(toOpen url: URL) -> URL? { lock.withLock { defaultHandlers[url.scheme ?? ""] } }
    func applications(toOpen contentType: UTType) -> [URL] { lock.withLock { typeHandlers } }
}

/// Bonjour record helpers.
enum NetworkFixtures {
    static func service(_ name: String, _ type: BonjourServiceType, txt: [String: String] = [:]) -> BonjourServiceRecord {
        BonjourServiceRecord(id: BonjourServiceID(name: name, type: type.rawValue), txt: txt)
    }

    static func id(_ name: String, _ type: BonjourServiceType) -> BonjourServiceID {
        BonjourServiceID(name: name, type: type.rawValue)
    }
}
