import ExplorerCore
import Foundation

/// Runs allow-listed tools with administrator rights (DEV-204). The privileged helper client
/// (`PrivilegedExecutor`, ExplorerOperations) is adapted to this protocol by the app, because
/// service packages never import each other. Only the commands named in DEV-204 are sent
/// (`diskutil rename`, `diskutil enableOwnership|disableOwnership`, `sharing -a|-r`, …).
public protocol AdministratorCommandRunning: Sendable {
    /// Runs `request` as root after the user authenticated; throws ``ExplorerError`` on failure
    /// (`cancelled` when the user cancelled the authentication).
    func runAsAdministrator(_ request: ProcessRequest) async throws -> ProcessResult
}

/// One-time reads at the root of a freshly mounted volume. They run once per mount instance
/// (the disk is awake right after mounting) and never from timers (VIEWS-G260).
public protocol VolumeRootProbing: Sendable {
    /// Whether `root/DCIM` is a folder (camera memory cards, DEV-027).
    func hasDCIMFolder(at root: URL) -> Bool
    /// The top-level entries of the user's trash folder `root/.Trashes/<uid>` (DEVICES-G7).
    /// Returns `[]` when the folder does not exist and throws when it cannot be read.
    func trashEntries(at root: URL, userID: UInt32) throws -> [URL]
    /// The allocated size of an item (`totalFileAllocatedSize`, recursive for folders), or
    /// `nil` when `deadline` passed before the size was known.
    func allocatedSize(of item: URL, deadline: ContinuousClock.Instant) -> Int64?
}

/// The production probe (`FileManager` and resource values).
public struct SystemVolumeRootProbe: VolumeRootProbing {
    public init() {}

    public func hasDCIMFolder(at root: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let path = root.appendingPathComponent("DCIM", isDirectory: true).path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func trashEntries(at root: URL, userID: UInt32) throws -> [URL] {
        let folder = root.appendingPathComponent(".Trashes", isDirectory: true).appendingPathComponent(String(userID), isDirectory: true) // posix-name: fixed .Trashes folder plus the numeric user ID
        do {
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return []
        }
    }

    public func allocatedSize(of item: URL, deadline: ContinuousClock.Instant) -> Int64? {
        let clock = ContinuousClock()
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? item.resourceValues(forKeys: keys) else { return 0 }
        if values.isDirectory != true || values.isSymbolicLink == true { return Int64(values.totalFileAllocatedSize ?? 0) }
        guard let enumerator = FileManager.default.enumerator(at: item, includingPropertiesForKeys: Array(keys), options: [],
                                                              errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            if clock.now > deadline { return nil }
            total += Int64((try? child.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return clock.now > deadline ? nil : total
    }
}
