import ExplorerCore
import Foundation

/// One version kept by the document revision store (`NSFileVersion`, DEV-153).
public struct DocumentVersionRecord: Sendable, Hashable {
    /// The archived `persistentIdentifier` of the version.
    public var identifier: Data
    public var modificationDate: Date
    /// Where the version's contents can be read.
    public var url: URL
    /// The computer that saved the version (iCloud versions), if known.
    public var savingComputer: String?

    public init(identifier: Data, modificationDate: Date, url: URL, savingComputer: String? = nil) {
        self.identifier = identifier
        self.modificationDate = modificationDate
        self.url = url
        self.savingComputer = savingComputer
    }
}

/// Access to the document versions of a file; tests inject a fake or use the real store on a
/// temporary file.
public protocol DocumentVersionStore: Sendable {
    /// The other versions of the item, newest first.
    func versions(of url: URL) throws -> [DocumentVersionRecord]
    /// Replaces the item's contents with a version (called inside a coordinated write).
    func replaceItem(at url: URL, withVersion identifier: Data) throws
    /// Deletes one version from the store.
    func removeVersion(_ identifier: Data, of url: URL) throws
}

/// The production store on `NSFileVersion` (versions live in `/.DocumentRevisions-V100`).
public struct SystemDocumentVersionStore: DocumentVersionStore {
    public init() {}

    public func versions(of url: URL) throws -> [DocumentVersionRecord] {
        let versions = NSFileVersion.otherVersionsOfItem(at: url) ?? []
        return versions.compactMap { version -> DocumentVersionRecord? in
            guard let identifier = Self.archive(version.persistentIdentifier) else { return nil }
            return DocumentVersionRecord(identifier: identifier, modificationDate: version.modificationDate ?? .distantPast,
                                         url: version.url, savingComputer: version.localizedNameOfSavingComputer)
        }
        .sorted { $0.modificationDate > $1.modificationDate }
    }

    public func replaceItem(at url: URL, withVersion identifier: Data) throws {
        let version = try Self.version(identifier, of: url)
        _ = try version.replaceItem(at: url, options: [])
    }

    public func removeVersion(_ identifier: Data, of url: URL) throws {
        try Self.version(identifier, of: url).remove()
    }

    static func archive(_ identifier: any NSCoding) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: identifier, requiringSecureCoding: false)
    }

    static func version(_ identifier: Data, of url: URL) throws -> NSFileVersion {
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: identifier)
        unarchiver.requiresSecureCoding = false
        guard let persistentIdentifier = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey),
              let version = NSFileVersion.version(itemAt: url, forPersistentIdentifier: persistentIdentifier)
        else { throw ExplorerError(.notFound, url: url) }
        return version
    }
}

/// Mounts local APFS snapshots (DEV-155). Mounting a snapshot needs administrator rights and
/// 1.0 has no privileged helper (D-55), so the app injects no mounter: Previous Versions then
/// points to Time Machine, which shows the local snapshots itself
/// (``FileVersionList/localSnapshotsInTimeMachine``). Tests inject fakes.
public protocol SnapshotMounting: Sendable {
    /// Mounts `snapshot` of the volume at `volume` read-only (`mount_apfs -s … -o nobrowse,ro`)
    /// and returns the mount point.
    func mount(snapshot: String, ofVolume volume: URL) async throws -> URL
    /// Unmounts a snapshot mount point.
    func unmount(_ mountPoint: URL) async throws
}
