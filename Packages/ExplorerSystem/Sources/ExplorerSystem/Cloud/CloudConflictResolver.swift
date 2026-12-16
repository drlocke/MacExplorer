import ExplorerCore
import Foundation

/// One version of an item with sync conflicts (DEV-068).
public struct CloudFileVersion: Sendable, Hashable, Identifiable {
    /// A stable identifier within one resolution (the version's storage URL).
    public var id: String
    /// Whether this is the item's current version (the others are conflicts).
    public var isCurrent: Bool
    /// When the version was saved.
    public var modificationDate: Date?
    /// `localizedNameOfSavingComputer` ("Alex's MacBook Pro").
    public var savingComputer: String?
    /// Where the version's contents are stored.
    public var contentsURL: URL

    public init(id: String, isCurrent: Bool, modificationDate: Date?, savingComputer: String?, contentsURL: URL) {
        self.id = id
        self.isCurrent = isCurrent
        self.modificationDate = modificationDate
        self.savingComputer = savingComputer
        self.contentsURL = contentsURL
    }
}

/// The version operations the resolver needs. Production: ``SystemFileVersionStore``
/// (`NSFileVersion` under `NSFileCoordinator`); tests inject an in-memory store.
public protocol CloudVersionStoring: Sendable {
    /// The current version and the unresolved conflict versions.
    func versions(of url: URL) throws -> [CloudFileVersion]
    /// Replaces the item with a version (`replaceItem(at:options:)`).
    func replaceItem(at url: URL, with versionID: String) throws
    /// Copies a version's contents to a new file.
    func copyVersion(_ versionID: String, of url: URL, to destination: URL) throws
    /// Marks conflict versions resolved (`isResolved = true`).
    func markResolved(_ versionIDs: [String], of url: URL) throws
    /// Removes the other versions (`removeOtherVersionsOfItem(at:)`).
    func removeOtherVersions(of url: URL) throws
}

/// The Resolve Conflicts… sheet's actions (DEV-068): Keep This Version, Keep Both (the other
/// version is saved as a copy named with the duplicate style) and Keep All; afterwards the
/// conflicts are marked resolved.
public struct CloudConflictResolver: Sendable {
    private let store: any CloudVersionStoring
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.versions")

    public init(store: any CloudVersionStoring = SystemFileVersionStore()) {
        self.store = store
    }

    /// The current version first, then the conflicts by modification date (newest first).
    public func versions(of url: URL) async throws -> [CloudFileVersion] {
        let store = store
        return try await queue.run {
            let versions = try store.versions(of: url)
            return versions.sorted { lhs, rhs in
                if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
                return (lhs.modificationDate ?? .distantPast) > (rhs.modificationDate ?? .distantPast)
            }
        }
    }

    /// Keep This Version: the chosen version becomes the item, every conflict is resolved and
    /// the other versions are removed.
    public func keepVersion(_ versionID: String, of url: URL) async throws {
        let store = store
        try await queue.run {
            let versions = try store.versions(of: url)
            guard let chosen = versions.first(where: { $0.id == versionID }) else { throw ExplorerError(.notFound, url: url) }
            if !chosen.isCurrent { try store.replaceItem(at: url, with: chosen.id) }
            try store.markResolved(versions.filter { !$0.isCurrent }.map(\.id), of: url)
            try store.removeOtherVersions(of: url)
        }
    }

    /// Keep Both: the current item stays and the conflict version is saved next to it as a copy
    /// ("Report - Copy.docx" / Finder style "Report copy.docx"); returns the copy.
    public func keepBoth(_ versionID: String, of url: URL, namingStyle: NameGenerator.Style = .windows) async throws -> URL {
        let store = store
        return try await queue.run {
            let versions = try store.versions(of: url)
            guard let other = versions.first(where: { $0.id == versionID && !$0.isCurrent }) else { throw ExplorerError(.notFound, url: url) }
            let destination = Self.copyDestination(for: url, namingStyle: namingStyle, reserved: [])
            try store.copyVersion(other.id, of: url, to: destination)
            try store.markResolved([other.id], of: url)
            return destination
        }
    }

    /// Keep All: every conflict version is saved as a copy; returns the copies.
    public func keepAll(of url: URL, namingStyle: NameGenerator.Style = .windows) async throws -> [URL] {
        let store = store
        return try await queue.run {
            let conflicts = try store.versions(of: url).filter { !$0.isCurrent }
            var copies: [URL] = []
            for version in conflicts {
                let destination = Self.copyDestination(for: url, namingStyle: namingStyle, reserved: Set(copies.map(\.lastPathComponent)))
                try store.copyVersion(version.id, of: url, to: destination)
                copies.append(destination)
            }
            try store.markResolved(conflicts.map(\.id), of: url)
            try store.removeOtherVersions(of: url)
            return copies
        }
    }

    /// The unique copy name next to the item (the duplicate naming style, `files.copyNaming`).
    static func copyDestination(for url: URL, namingStyle: NameGenerator.Style, reserved: Set<String>) -> URL {
        let folder = url.deletingLastPathComponent()
        let generator = NameGenerator(style: namingStyle)
        let name = generator.uniqueName(for: url.lastPathComponent, isFolder: false, strategy: .copySuffix) { candidate in
            reserved.contains(candidate) || FileManager.default.fileExists(atPath: folder.appendingPathComponent(candidate).path) // posix-name: generated from the item's on-disk name
        }
        return folder.appendingPathComponent(name, isDirectory: false) // posix-name: generated from the item's on-disk name
    }

    /// [Keep This Version] / [Keep Both] / [Keep All].
    public static var keepThisVersionTitle: String { loc("cloud.conflict.keepThis") }
    /// [Keep Both].
    public static var keepBothTitle: String { loc("cloud.conflict.keepBoth") }
    /// [Keep All].
    public static var keepAllTitle: String { loc("cloud.conflict.keepAll") }
    /// "Saved on “Alex's MacBook Pro”".
    public static func savedOnText(_ computer: String) -> String { loc("cloud.conflict.savedOn \(computer)") }
}

/// `NSFileVersion` under `NSFileCoordinator`.
public struct SystemFileVersionStore: CloudVersionStoring {
    public init() {}

    public func versions(of url: URL) throws -> [CloudFileVersion] {
        var result: [CloudFileVersion] = []
        try coordinate(reading: url) { url in
            if let current = NSFileVersion.currentVersionOfItem(at: url) {
                result.append(Self.record(current, isCurrent: true))
            }
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
                result.append(Self.record(version, isCurrent: false))
            }
        }
        return result
    }

    public func replaceItem(at url: URL, with versionID: String) throws {
        try coordinate(writing: url) { url in
            guard let version = Self.version(versionID, of: url) else { throw ExplorerError(.notFound, url: url) }
            _ = try version.replaceItem(at: url, options: [])
        }
    }

    public func copyVersion(_ versionID: String, of url: URL, to destination: URL) throws {
        try coordinate(reading: url) { url in
            guard let version = Self.version(versionID, of: url) else { throw ExplorerError(.notFound, url: url) }
            try FileManager.default.copyItem(at: version.url, to: destination)
        }
    }

    public func markResolved(_ versionIDs: [String], of url: URL) throws {
        try coordinate(writing: url) { url in
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] where versionIDs.contains(version.url.path) {
                version.isResolved = true
            }
        }
    }

    public func removeOtherVersions(of url: URL) throws {
        try coordinate(writing: url) { url in
            try NSFileVersion.removeOtherVersionsOfItem(at: url)
        }
    }

    private static func record(_ version: NSFileVersion, isCurrent: Bool) -> CloudFileVersion {
        CloudFileVersion(id: version.url.path, isCurrent: isCurrent, modificationDate: version.modificationDate,
                         savingComputer: version.localizedNameOfSavingComputer, contentsURL: version.url)
    }

    private static func version(_ id: String, of url: URL) -> NSFileVersion? {
        if let current = NSFileVersion.currentVersionOfItem(at: url), current.url.path == id { return current }
        return NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.first { $0.url.path == id }
    }

    private func coordinate(reading url: URL, _ body: (URL) throws -> Void) throws {
        try coordinate(url, writing: false, body)
    }

    private func coordinate(writing url: URL, _ body: (URL) throws -> Void) throws {
        try coordinate(url, writing: true, body)
    }

    private func coordinate(_ url: URL, writing: Bool, _ body: (URL) throws -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var bodyError: (any Error)?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
                do { try body(url) } catch { bodyError = error }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                do { try body(url) } catch { bodyError = error }
            }
        }
        if let coordinationError { throw ExplorerError(coordinationError, url: url) }
        if let bodyError { throw ExplorerError(bodyError, url: url) }
    }
}
