import ExplorerCore
import Foundation
import Synchronization

/// A previous version of a file or folder (DEV-152).
public struct FileVersion: Sendable, Hashable, Identifiable {
    /// Where the version comes from.
    public enum Source: Sendable, Hashable {
        /// Saved by an autosaving app (`NSFileVersion`, DEV-153).
        case document(identifier: Data)
        /// A Time Machine backup (DEV-154): the item inside the backup and the backup disk's name.
        case timeMachine(backup: URL, diskName: String)
        /// A local APFS snapshot mounted by a ``SnapshotMounting`` (DEV-155).
        case localSnapshot(name: String)
    }

    public var id: String
    /// The current item the version belongs to.
    public var itemURL: URL
    /// The display name shown in the Name column (NAV-G001: a `:` on disk shows as `/`).
    public var name: String
    /// The modification date of the version (Date modified column, date groups).
    public var modificationDate: Date
    public var size: Int64?
    public var source: Source
    /// Where the version's contents can be read.
    public var contentURL: URL

    public init(id: String, itemURL: URL, name: String, modificationDate: Date, size: Int64?, source: Source, contentURL: URL) {
        self.id = id
        self.itemURL = itemURL
        self.name = name
        self.modificationDate = modificationDate
        self.size = size
        self.source = source
        self.contentURL = contentURL
    }

    /// The Location column: "Document version", "Time Machine (Disk)", "Local snapshot".
    public var locationText: String {
        switch source {
        case .document: loc("versions.location.document")
        case .timeMachine(_, let diskName): loc("versions.location.timeMachine \(diskName)")
        case .localSnapshot: loc("versions.location.snapshot")
        }
    }

    /// Only document versions can be deleted from their store.
    public var canBeDeleted: Bool {
        if case .document = source { return true }
        return false
    }
}

/// The Previous Versions list of one item (DEV-152).
public struct FileVersionList: Sendable, Hashable {
    public var itemURL: URL
    /// Newest first.
    public var versions: [FileVersion]
    /// Notes below the list (local snapshots shown in Time Machine, Full Disk Access needed
    /// for backups).
    public var notes: [String]
    /// The item's volume has local snapshots that are not listed here because mounting them
    /// needs administrator rights (D-55); Time Machine shows them (`file.browseTimeMachine`,
    /// "Open in Time Machine"). The note in ``notes`` says so.
    public var localSnapshotsInTimeMachine: Bool

    public init(itemURL: URL, versions: [FileVersion], notes: [String], localSnapshotsInTimeMachine: Bool = false) {
        self.itemURL = itemURL
        self.versions = versions
        self.notes = notes
        self.localSnapshotsInTimeMachine = localSnapshotsInTimeMachine
    }

    /// "No previous versions available." when the list is empty.
    public var emptyMessage: String? { versions.isEmpty ? loc("versions.empty") : nil }

    /// The versions grouped by the relative date buckets (Today, Yesterday, Earlier this week …),
    /// newest group first.
    public func groupedByDate(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> [(bucket: GroupBucket.RelativeDate, versions: [FileVersion])] {
        let buckets = GroupBucket.RelativeDateBuckets(now: now, calendar: calendar)
        var groups: [GroupBucket.RelativeDate: [FileVersion]] = [:]
        for version in versions { groups[buckets.bucket(for: version.modificationDate), default: []].append(version) }
        return GroupBucket.RelativeDate.allCases.reversed().compactMap { bucket in
            groups[bucket].map { (bucket, $0.sorted { $0.modificationDate > $1.modificationDate }) }
        }
    }
}

/// Whether Time Machine backups can be listed (DEV-154).
public enum TimeMachineAvailability: String, Sendable, Hashable, Error {
    case available
    /// No backup destination is configured.
    case noDestination
    /// `tmutil listbackups` needs Full Disk Access.
    case needsFullDiskAccess
    /// `tmutil` failed for another reason.
    case unavailable
}

/// The result of restoring a version over the current item.
public struct VersionRestoreResult: Sendable, Hashable {
    /// The replaced current version, now in the Trash (undo restores it).
    public var replacedVersionInTrash: URL?

    public init(replacedVersionInTrash: URL?) {
        self.replacedVersionInTrash = replacedVersionInTrash
    }
}

/// Lists, opens, restores and deletes previous versions of files (DEV-152…DEV-155): document
/// versions (`NSFileVersion`), Time Machine backups (`tmutil`) and local snapshots.
///
/// Local snapshots are listed only through an injected ``SnapshotMounting``: mounting one needs
/// administrator rights and 1.0 has no privileged helper (D-55), so MacExplorer never asks for a
/// password just to show the list. Without a mounter, an item on a volume with local snapshots
/// gets a note that points to Time Machine, which browses them itself.
public final class FileVersionService: Sendable {
    /// The idle time after which mounted snapshots are unmounted.
    public static let snapshotIdleTimeout: Duration = .seconds(300)
    public static let tmutilURL = URL(fileURLWithPath: "/usr/bin/tmutil")

    private let documentStore: any DocumentVersionStore
    private let coordinator: any FileCoordinating
    private let processRunner: any ProcessRunning
    private let tmutil: URL
    private let snapshotMounter: (any SnapshotMounting)?
    private let scheduler: any DeferredWorkScheduling
    private let trash: any ItemTrashing
    private let workspace: any WorkspaceClient
    private let sessionTemporaryDirectory: URL
    private let volumeInfo: @Sendable (URL) -> (root: URL, name: String)?
    private let mounts = SnapshotMountRegistry()
    private let queue = IntegrationSupport.makeQueue("versions", qos: .utility)

    /// - Parameters:
    ///   - documentStore: `NSFileVersion` access.
    ///   - coordinator: file coordination for document restores.
    ///   - processRunner, tmutil: run `tmutil` (tests inject fake output).
    ///   - snapshotMounter: mounts local snapshots; `nil` in the app (D-55: the list points to
    ///     Time Machine instead).
    ///   - scheduler: schedules the idle unmount of snapshots (tests use a manual clock).
    ///   - trash: keeps the replaced current version (tests use a temporary folder).
    ///   - workspace: opens read-only copies with their default app.
    ///   - sessionTemporaryDirectory: where read-only copies are placed.
    ///   - volumeInfo: the volume root and name of an item (for the backup path mapping).
    public init(
        documentStore: any DocumentVersionStore = SystemDocumentVersionStore(),
        coordinator: any FileCoordinating = SystemFileCoordinator(),
        processRunner: any ProcessRunning = ProcessRunner(),
        tmutil: URL = FileVersionService.tmutilURL,
        snapshotMounter: (any SnapshotMounting)? = nil,
        scheduler: any DeferredWorkScheduling = DeferredWorkScheduler(),
        trash: any ItemTrashing = FileManagerTrash(),
        workspace: any WorkspaceClient = SystemWorkspace(),
        sessionTemporaryDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("MacExplorer/Versions", isDirectory: true),
        volumeInfo: @escaping @Sendable (URL) -> (root: URL, name: String)? = FileVersionService.volumeInfo
    ) {
        self.documentStore = documentStore
        self.coordinator = coordinator
        self.processRunner = processRunner
        self.tmutil = tmutil
        self.snapshotMounter = snapshotMounter
        self.scheduler = scheduler
        self.trash = trash
        self.workspace = workspace
        self.sessionTemporaryDirectory = sessionTemporaryDirectory
        self.volumeInfo = volumeInfo
    }

    // MARK: - Listing

    /// All previous versions of an item, merged and sorted newest first (DEV-152).
    public func versions(of url: URL) async -> FileVersionList {
        var versions = await documentVersions(of: url)
        var notes: [String] = []
        switch await timeMachineVersions(of: url) {
        case .success(let backups): versions += backups
        case .failure(let availability):
            if availability == .needsFullDiskAccess { notes.append(loc("versions.note.fullDiskAccess")) }
        }
        var snapshotsInTimeMachine = false
        if snapshotMounter == nil {
            if await !localSnapshotNames(forVolumeOf: url).isEmpty {
                snapshotsInTimeMachine = true
                let volumeInfo = volumeInfo
                let volumeName = await IntegrationSupport.run(on: queue) { volumeInfo(url)?.name }
                notes.append(Self.localSnapshotsNote(volumeName: volumeName))
            }
        } else {
            versions += await snapshotVersions(of: url)
        }
        versions.sort { $0.modificationDate > $1.modificationDate }
        return FileVersionList(itemURL: url, versions: versions, notes: notes, localSnapshotsInTimeMachine: snapshotsInTimeMachine)
    }

    /// "“Macintosh HD” has local snapshots. To see versions from them, choose File ▸ Browse Time
    /// Machine Backups…" (DEV-155, D-55); without a volume name "This disk has local snapshots. …".
    public static func localSnapshotsNote(volumeName: String?) -> String {
        guard let volumeName, !volumeName.isEmpty else { return loc("versions.note.localSnapshots") }
        return loc("versions.note.localSnapshotsOnVolume \(volumeName)")
    }

    /// Document versions (DEV-153).
    public func documentVersions(of url: URL) async -> [FileVersion] {
        let store = documentStore
        let records: [DocumentVersionRecord] = await IntegrationSupport.run(on: queue) {
            do {
                return try store.versions(of: url)
            } catch {
                Log.error(ExplorerError(error, url: url), category: .system, context: "Listing document versions failed")
                return []
            }
        }
        return records.map { record in
            FileVersion(id: "document:" + record.identifier.base64EncodedString(), itemURL: url, name: FileNameCodec.displayName(of: url),
                        modificationDate: record.modificationDate, size: Self.size(of: record.url), source: .document(identifier: record.identifier),
                        contentURL: record.url)
        }
    }

    // MARK: Time Machine (DEV-154)

    /// Whether Time Machine backups can be listed.
    public func timeMachineAvailability() async -> TimeMachineAvailability {
        switch await backupList() {
        case .success: .available
        case .failure(let availability): availability
        }
    }

    /// Backups containing a version that differs from the current item (modification date or size).
    public func timeMachineVersions(of url: URL) async -> Result<[FileVersion], TimeMachineAvailability> {
        let backups: [URL]
        switch await backupList() {
        case .success(let list): backups = list
        case .failure(let availability): return .failure(availability)
        }
        let diskName = await destinationName()
        let volumeInfo = volumeInfo
        let versions: [FileVersion] = await IntegrationSupport.run(on: queue) {
            guard let volume = volumeInfo(url) else { return [] }
            let current = Self.fingerprint(of: url)
            var seen = Set<Fingerprint>()
            if let current { seen.insert(current) }
            var result: [FileVersion] = []
            for backup in backups.reversed() {
                guard let mapped = Self.backupLocation(of: url, volumeRoot: volume.root, volumeName: volume.name, backup: backup),
                      let fingerprint = Self.fingerprint(of: mapped), seen.insert(fingerprint).inserted
                else { continue }
                result.append(FileVersion(id: "timeMachine:" + mapped.path, itemURL: url, name: FileNameCodec.displayName(of: url),
                                          modificationDate: fingerprint.date, size: fingerprint.size,
                                          source: .timeMachine(backup: mapped, diskName: diskName), contentURL: mapped))
            }
            return result
        }
        return .success(versions)
    }

    /// `tmutil listbackups -m`: the backup folders, oldest first.
    func backupList() async -> Result<[URL], TimeMachineAvailability> {
        guard let result = try? await processRunner.run(ProcessRequest(executable: tmutil, arguments: ["listbackups", "-m"], timeout: .seconds(20))) else {
            return .failure(.unavailable)
        }
        let text = result.standardOutputText + "\n" + result.standardErrorText
        guard result.succeeded else {
            let lower = text.lowercased()
            if lower.contains("not permitted") || lower.contains("full disk access") { return .failure(.needsFullDiskAccess) }
            if lower.contains("no machine directory") || lower.contains("no destinations") || lower.contains("no backups") {
                return .failure(.noDestination)
            }
            return .failure(.unavailable)
        }
        return .success(Self.parseBackupList(result.standardOutputText))
    }

    /// Lines that are absolute paths.
    static func parseBackupList(_ text: String) -> [URL] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The name of the backup disk (`tmutil destinationinfo -X`), "Time Machine" when unknown.
    func destinationName() async -> String {
        guard let result = try? await processRunner.run(ProcessRequest(executable: tmutil, arguments: ["destinationinfo", "-X"], timeout: .seconds(10))),
              result.succeeded,
              let plist = try? PropertyListSerialization.propertyList(from: result.standardOutput, format: nil) as? [String: Any],
              let destinations = plist["Destinations"] as? [[String: Any]],
              let name = destinations.lazy.compactMap({ $0["Name"] as? String }).first
        else { return "Time Machine" }
        return name
    }

    /// The item's location inside a backup: `<backup>/<Volume>/<path below the volume root>`,
    /// also trying `<Volume> - Data` (APFS system/data split), `nil` when it does not exist.
    static func backupLocation(of url: URL, volumeRoot: URL, volumeName: String, backup: URL) -> URL? {
        let itemPath = url.standardizedFileURL.path
        let rootPath = volumeRoot.standardizedFileURL.path
        var relative = itemPath
        if rootPath != "/" {
            guard IntegrationSupport.path(itemPath, isInside: rootPath) else { return nil }
            relative = String(itemPath.dropFirst(rootPath.count))
        }
        relative = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // The backup folders carry the volume's display name; a "/" in it is stored as ":".
        let volumeFolder = FileNameCodec.posix(fromDisplay: volumeName)
        for folder in [volumeFolder, volumeFolder + " - Data"] {
            let candidate = backup.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(relative) // posix-name: codec-converted volume folder, POSIX path below the volume root
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: Local snapshots (DEV-155)

    /// `tmutil listlocalsnapshots <volume>`: the snapshot names, oldest first.
    public func localSnapshotNames(forVolumeOf url: URL) async -> [String] {
        let root = volumeInfo(url)?.root ?? URL(fileURLWithPath: "/")
        guard let result = try? await processRunner.run(ProcessRequest(executable: tmutil, arguments: ["listlocalsnapshots", root.path], timeout: .seconds(20))),
              result.succeeded
        else { return [] }
        return Self.parseSnapshotList(result.standardOutputText)
    }

    static func parseSnapshotList(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("com.apple.TimeMachine.") }
    }

    /// The date encoded in a snapshot name (`com.apple.TimeMachine.2024-05-17-103000.local`).
    public static func snapshotDate(_ name: String) -> Date? {
        let parts = name.split(separator: ".")
        guard let stamp = parts.first(where: { $0.count == 17 && $0.first?.isNumber == true }) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.date(from: String(stamp))
    }

    func snapshotVersions(of url: URL) async -> [FileVersion] {
        guard let mounter = snapshotMounter, let volume = volumeInfo(url) else { return [] }
        let names = await localSnapshotNames(forVolumeOf: url)
        var result: [FileVersion] = []
        var seen = Set<Fingerprint>()
        if let current = Self.fingerprint(of: url) { seen.insert(current) }
        for name in names.reversed() {
            guard let mountPoint = try? await mountedSnapshot(name, volume: volume.root, mounter: mounter) else { continue }
            let relative = String(url.standardizedFileURL.path.dropFirst(volume.root.standardizedFileURL.path == "/" ? 0 : volume.root.standardizedFileURL.path.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let candidate = mountPoint.appendingPathComponent(relative) // posix-name: POSIX path below the volume root
            guard let fingerprint = Self.fingerprint(of: candidate), seen.insert(fingerprint).inserted else { continue }
            result.append(FileVersion(id: "snapshot:\(name):\(relative)", itemURL: url, name: FileNameCodec.displayName(of: url),
                                      modificationDate: fingerprint.date, size: fingerprint.size, source: .localSnapshot(name: name), contentURL: candidate))
        }
        return result
    }

    /// Mounts a snapshot once and (re)starts its 5-minute idle unmount.
    func mountedSnapshot(_ name: String, volume: URL, mounter: any SnapshotMounting) async throws -> URL {
        let mountPoint: URL
        let key = SnapshotMountRegistry.Key(volume: volume, name: name)
        if let existing = mounts.mountPoint(of: key) {
            mountPoint = existing
        } else {
            mountPoint = try await mounter.mount(snapshot: name, ofVolume: volume)
            mounts.register(key, mountPoint: mountPoint)
        }
        let registry = mounts
        let work = scheduler.schedule(after: Self.snapshotIdleTimeout) {
            guard let point = registry.remove(key) else { return }
            do {
                try await mounter.unmount(point)
            } catch {
                Log.error(ExplorerError(error, url: point), category: .system, context: "Unmounting a snapshot failed")
            }
        }
        mounts.replaceIdleWork(of: key, with: work)
        return mountPoint
    }

    /// The snapshots currently mounted.
    public var mountedSnapshotNames: [String] { mounts.names }

    /// Unmounts the snapshots of the volume mounted at `volumeRoot` (a mounted snapshot keeps
    /// its volume busy, so it goes before an eject or unmount, DEVICES-G10).
    public func unmountSnapshots(ofVolume volumeRoot: URL) async {
        guard let mounter = snapshotMounter else { return }
        for point in mounts.removeAll(onVolume: volumeRoot) {
            do {
                try await mounter.unmount(point)
            } catch {
                Log.error(ExplorerError(error, url: point), category: .system, context: "Unmounting a snapshot before an unmount failed")
            }
        }
    }

    // MARK: - Actions

    /// [Open]: copies the version into the session temporary folder, makes the copy read-only
    /// and opens it with its default app. Returns the copy.
    @discardableResult
    public func openReadOnlyCopy(of version: FileVersion) async throws(ExplorerError) -> URL {
        let folder = sessionTemporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true) // posix-name: UUID folder name
        let copy = FileNameCodec.appending(displayName: version.name, to: folder)
        do {
            try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: version.contentURL, to: copy)
                try Self.makeReadOnly(copy)
            }
        } catch {
            throw ExplorerError(error, url: version.contentURL)
        }
        let workspace = workspace
        let opened = await IntegrationSupport.run(on: queue) { workspace.open(copy) }
        if !opened { Log.system.error("The read-only copy of a version was not opened") }
        return copy
    }

    /// [Restore]: replaces the current item with the version. The replaced current version goes
    /// to the Trash (undo restores it). Document versions are restored with
    /// `NSFileVersion.replaceItem(at:)` under `NSFileCoordinator`; backup and snapshot versions
    /// with `tmutil restore` (metadata preserved) or a copy.
    public func restore(_ version: FileVersion) async throws(ExplorerError) -> VersionRestoreResult {
        let item = version.itemURL
        switch version.source {
        case .document(let identifier):
            let store = documentStore, coordinator = coordinator, trash = trash
            do {
                let trashed: URL? = try await IntegrationSupport.run(on: queue) {
                    let backup = try Self.trashCopy(of: item, trash: trash)
                    try coordinator.coordinateReplacing(at: item) { coordinated in
                        try store.replaceItem(at: coordinated, withVersion: identifier)
                    }
                    return backup
                }
                return VersionRestoreResult(replacedVersionInTrash: trashed)
            } catch {
                throw ExplorerError(error, url: item)
            }
        case .timeMachine, .localSnapshot:
            let staging: URL
            do {
                staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: item, create: true)
                    .appendingPathComponent(item.lastPathComponent) // posix-name: the item's on-disk name
            } catch {
                throw ExplorerError(error, url: item)
            }
            try await restoreCopy(of: version.contentURL, to: staging)
            let trash = trash
            do {
                let trashed: URL? = try await IntegrationSupport.run(on: queue) {
                    let moved = FileManager.default.fileExists(atPath: item.path) ? try trash.trashItem(at: item) : nil
                    try FileManager.default.moveItem(at: staging, to: item)
                    try? FileManager.default.removeItem(at: staging.deletingLastPathComponent())
                    return moved
                }
                return VersionRestoreResult(replacedVersionInTrash: trashed)
            } catch {
                throw ExplorerError(error, url: item)
            }
        }
    }

    /// Undo of [Restore] (``restore(_:)``): puts the replaced version, which the restore moved
    /// to the Trash, back in place of the restored item; the restored contents are discarded.
    /// When the item is gone by now, the replaced version is moved back to its place.
    public func undoRestore(of item: URL, replacedVersion: URL) async throws(ExplorerError) {
        do {
            try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                if FileManager.default.fileExists(atPath: item.path) {
                    _ = try FileManager.default.replaceItemAt(item, withItemAt: replacedVersion, backupItemName: nil, options: [])
                } else {
                    try FileManager.default.moveItem(at: replacedVersion, to: item)
                }
            }
        } catch {
            throw ExplorerError(error, url: item)
        }
    }

    /// [Restore To…] after the conflict question (OPS-059): with `replacing`, an existing item of
    /// the same name goes to the Trash first (undo can bring it back) and the version takes its
    /// place; without it this is ``restore(_:to:name:)``. Returns the copy.
    @discardableResult
    public func restore(_ version: FileVersion, to folder: URL, name: String? = nil, replacing: Bool) async throws(ExplorerError) -> URL {
        if replacing {
            let destination = FileNameCodec.appending(displayName: name ?? version.name, to: folder)
            let trash = trash
            do {
                try await IntegrationSupport.run(on: queue) {
                    if FileManager.default.fileExists(atPath: destination.path) { _ = try trash.trashItem(at: destination) }
                }
            } catch {
                throw ExplorerError(error, url: destination)
            }
        }
        return try await restore(version, to: folder, name: name)
    }

    /// [Restore To…]: copies the version into `folder` under the item's name, or under `name`
    /// (a display name such as the caller's "Keep both" name; NAV-G001 stores a `/` in it as
    /// `:`). Throws `alreadyExists` when the name is taken (the caller resolves the conflict,
    /// OPS-059).
    @discardableResult
    public func restore(_ version: FileVersion, to folder: URL, name: String? = nil) async throws(ExplorerError) -> URL {
        let destination = FileNameCodec.appending(displayName: name ?? version.name, to: folder)
        if FileManager.default.fileExists(atPath: destination.path) {
            throw ExplorerError(.alreadyExists, url: destination)
        }
        if case .document = version.source {
            do {
                try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                    try FileManager.default.copyItem(at: version.contentURL, to: destination)
                }
            } catch {
                throw ExplorerError(error, url: destination)
            }
        } else {
            try await restoreCopy(of: version.contentURL, to: destination)
        }
        return destination
    }

    /// Deletes a document version from the revision store.
    public func delete(_ version: FileVersion) async throws(ExplorerError) {
        guard case .document(let identifier) = version.source else {
            throw ExplorerError(.unsupported, url: version.itemURL)
        }
        let store = documentStore
        do {
            try await IntegrationSupport.run(on: queue) { try store.removeVersion(identifier, of: version.itemURL) }
        } catch {
            throw ExplorerError(error, url: version.itemURL)
        }
    }

    /// "Replace the current version of “X” with the version from 24.09.2026 10:02?"
    public static func restoreConfirmation(for version: FileVersion, locale: Locale = LocalizationOverride.formattingLocale,
                                           timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let date = DateFormatterStyle.short.string(from: version.modificationDate, locale: locale, timeZone: timeZone)
        return loc("versions.restore.confirm \(version.name) \(date)")
    }

    /// The note before `file.browseTimeMachine` opens the Time Machine app.
    public static var browseTimeMachineExplanation: String { loc("versions.browseTimeMachine.explanation") }

    // MARK: - Helpers

    /// `tmutil restore <src> <dst>` (preserves metadata); a plain copy when tmutil fails.
    private func restoreCopy(of source: URL, to destination: URL) async throws(ExplorerError) {
        if let result = try? await processRunner.run(ProcessRequest(executable: tmutil, arguments: ["restore", source.path, destination.path],
                                                                     timeout: .seconds(3600))),
           result.succeeded, FileManager.default.fileExists(atPath: destination.path) {
            return
        }
        do {
            try await IntegrationSupport.runWithoutMaterializing(on: queue) {
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.copyItem(at: source, to: destination)
            }
        } catch {
            throw ExplorerError(error, url: destination)
        }
    }

    /// Copies the current item into a replacement folder and trashes the copy, so the Trash
    /// holds the replaced version under its own name.
    static func trashCopy(of item: URL, trash: any ItemTrashing) throws -> URL? {
        guard FileManager.default.fileExists(atPath: item.path) else { return nil }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: item, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(item.lastPathComponent) // posix-name: the item's on-disk name
        try FileManager.default.copyItem(at: item, to: copy)
        return try trash.trashItem(at: copy)
    }

    static func makeReadOnly(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey])
        if values.isDirectory == true, let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let child as URL in enumerator {
                try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: child.path)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path)
        } else {
            try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        }
    }

    struct Fingerprint: Hashable {
        var date: Date
        var size: Int64?
    }

    static func fingerprint(of url: URL) -> Fingerprint? {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]),
              let date = values.contentModificationDate
        else { return nil }
        let size: Int64? = values.isDirectory == true ? nil : values.fileSize.map(Int64.init)
        return Fingerprint(date: Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.rounded()), size: size)
    }

    static func size(of url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
    }

    /// The volume root and name of a URL (`volumeURLKey`, `volumeNameKey`).
    public static func volumeInfo(_ url: URL) -> (root: URL, name: String)? {
        guard let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeNameKey]),
              let root = values.volume, let name = values.volumeName
        else { return nil }
        return (root, name)
    }
}

/// The mounted snapshots and their idle-unmount timers, by volume and snapshot name (every
/// volume has its own `com.apple.TimeMachine.…` snapshots).
final class SnapshotMountRegistry: Sendable {
    /// A snapshot of one volume.
    struct Key: Hashable, Sendable {
        var volumePath: String
        var name: String

        init(volume: URL, name: String) {
            volumePath = IntegrationSupport.canonicalPath(volume)
            self.name = name
        }
    }

    private struct Entry {
        var mountPoint: URL
        var idleWork: (any DeferredWork)?
    }

    private let entries = Mutex<[Key: Entry]>([:])

    func mountPoint(of key: Key) -> URL? { entries.withLock { $0[key]?.mountPoint } }

    func register(_ key: Key, mountPoint: URL) {
        entries.withLock { $0[key] = Entry(mountPoint: mountPoint, idleWork: nil) }
    }

    func replaceIdleWork(of key: Key, with work: any DeferredWork) {
        let previous = entries.withLock { entries -> (any DeferredWork)? in
            let old = entries[key]?.idleWork
            entries[key]?.idleWork = work
            return old
        }
        previous?.cancel()
    }

    func remove(_ key: Key) -> URL? {
        entries.withLock { $0.removeValue(forKey: key)?.mountPoint }
    }

    /// Removes the snapshots of one volume and returns their mount points.
    func removeAll(onVolume volume: URL) -> [URL] {
        let path = IntegrationSupport.canonicalPath(volume)
        let removed = entries.withLock { entries -> [Entry] in
            let keys = entries.keys.filter { $0.volumePath == path }
            return keys.compactMap { entries.removeValue(forKey: $0) }
        }
        for entry in removed { entry.idleWork?.cancel() }
        return removed.map(\.mountPoint)
    }

    var names: [String] { entries.withLock { $0.keys.map(\.name).sorted() } }
}

// MARK: - Releasing volumes (DEVICES-G10)

extension FileVersionService: VolumeUser {
    /// Unmounts the snapshots of a volume that is about to be unmounted or ejected.
    public func releaseVolume(_ volume: VolumeRecord) async {
        await unmountSnapshots(ofVolume: volume.mountPoint)
    }
}
