import ExplorerCore
import Foundation
@testable import ExplorerSystem

/// Cloud resource values and actions of fake items ("fake resource values", DEV-062 … DEV-073).
final class DeviceFakeCloudAccess: CloudResourceAccessing, @unchecked Sendable {
    enum Call: Hashable {
        case setPinned(Bool, String)
        case startDownloading(String)
        case evict(String)
        case setExcluded(Bool, String)
        case pause(String)
        case resume(String, CloudResumeBehavior)
    }

    private let lock = NSLock()
    private var snapshots: [String: CloudResourceSnapshot] = [:]
    private var pins: Set<String> = []
    private var log: [Call] = []
    private var evictFailures: [String: any Error] = [:]
    private var downloadFailures: [String: any Error] = [:]
    private var conflictOnResume = false
    private var snapshotReads: [String] = []

    func set(_ snapshot: CloudResourceSnapshot, at url: URL) { lock.withLock { snapshots[url.path] = snapshot } }
    func update(_ url: URL, _ change: (inout CloudResourceSnapshot) -> Void) {
        lock.withLock {
            var snapshot = snapshots[url.path] ?? CloudResourceSnapshot(name: url.lastPathComponent)
            change(&snapshot)
            snapshots[url.path] = snapshot
        }
    }
    func pin(_ url: URL) { lock.withLock { _ = pins.insert(url.path) } }
    func failEvict(_ url: URL, with error: any Error) { lock.withLock { evictFailures[url.path] = error } }
    func failDownload(_ url: URL, with error: any Error) { lock.withLock { downloadFailures[url.path] = error } }
    func setConflictOnResume(_ value: Bool) { lock.withLock { conflictOnResume = value } }

    var calls: [Call] { lock.withLock { log } }
    var reads: [String] { lock.withLock { snapshotReads } }
    var pinnedPaths: Set<String> { lock.withLock { pins } }

    func snapshot(of url: URL, domainRoot: URL?) throws -> CloudResourceSnapshot {
        try lock.withLock {
            snapshotReads.append(url.path)
            guard var snapshot = snapshots[url.path] else { throw ExplorerError.posix(ENOENT, url: url) }
            // The pin state is the item's or an ancestor's attribute up to the domain root.
            var current = url.standardizedFileURL
            let root = domainRoot?.standardizedFileURL.path ?? "/"
            while true {
                if pins.contains(current.path) { snapshot.isPinned = true; break }
                if current.path == root || current.path == "/" { break }
                current.deleteLastPathComponent()
            }
            return snapshot
        }
    }

    func setPinned(_ pinned: Bool, at url: URL) throws {
        lock.withLock {
            log.append(.setPinned(pinned, url.path))
            if pinned { pins.insert(url.path) } else { pins.remove(url.path) }
        }
    }

    func hasPinAttribute(at url: URL) -> Bool { lock.withLock { pins.contains(url.path) } }

    func startDownloading(_ url: URL) throws {
        try lock.withLock {
            log.append(.startDownloading(url.path))
            if let failure = downloadFailures[url.path] { throw failure }
            snapshots[url.path]?.isDownloading = true
        }
    }

    func evict(_ url: URL) throws {
        try lock.withLock {
            log.append(.evict(url.path))
            if let failure = evictFailures[url.path] { throw failure }
            snapshots[url.path]?.downloadingStatus = .notDownloaded
        }
    }

    func setExcludedFromSync(_ excluded: Bool, at url: URL) throws {
        lock.withLock {
            log.append(.setExcluded(excluded, url.path))
            snapshots[url.path]?.isExcludedFromSync = excluded
        }
    }

    func pauseSync(_ url: URL) async throws {
        lock.withLock {
            log.append(.pause(url.path))
            snapshots[url.path]?.isSyncPaused = true
        }
    }

    func resumeSync(_ url: URL, behavior: CloudResumeBehavior) async throws {
        try lock.withLock {
            log.append(.resume(url.path, behavior))
            if conflictOnResume, behavior == .failOnConflict { throw CloudSyncConflict(url: url) }
            snapshots[url.path]?.isSyncPaused = false
        }
    }
}

/// An in-memory `NSFileVersion` store.
final class DeviceMemoryVersionStore: CloudVersionStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var versions: [String: [CloudFileVersion]] = [:]
    private var resolved: Set<String> = []
    private var log: [String] = []

    func set(_ list: [CloudFileVersion], for url: URL) { lock.withLock { versions[url.path] = list } }
    var calls: [String] { lock.withLock { log } }
    var resolvedIDs: Set<String> { lock.withLock { resolved } }

    func versions(of url: URL) throws -> [CloudFileVersion] {
        lock.withLock { (versions[url.path] ?? []).filter { $0.isCurrent || !resolved.contains($0.id) } }
    }

    func replaceItem(at url: URL, with versionID: String) throws {
        lock.withLock { log.append("replace \(versionID)") }
    }

    func copyVersion(_ versionID: String, of url: URL, to destination: URL) throws {
        let contents = lock.withLock { () -> URL? in
            log.append("copy \(versionID) → \(destination.lastPathComponent)")
            return versions[url.path]?.first { $0.id == versionID }?.contentsURL
        }
        if let contents { try FileManager.default.copyItem(at: contents, to: destination) }
    }

    func markResolved(_ versionIDs: [String], of url: URL) throws {
        lock.withLock {
            log.append("resolve \(versionIDs.sorted().joined(separator: ","))")
            resolved.formUnion(versionIDs)
        }
    }

    func removeOtherVersions(of url: URL) throws {
        lock.withLock { log.append("removeOthers") }
    }
}
