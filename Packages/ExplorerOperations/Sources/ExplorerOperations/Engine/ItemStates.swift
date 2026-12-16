import Darwin
import ExplorerCore
import Foundation

/// Captures the identity of items for undo records (OPS-110, DEVICES-G9): the path, the volume
/// UUID, the file ID where the volume has persistent IDs, the size and modification date of
/// files. Folders are identified by their file ID only (their dates change with their contents).
enum ItemStates {
    /// The state of the item at `url` now; a state with the path only when nothing is there.
    static func capture(_ url: URL, services: OperationServices) -> UndoRecord.ItemState {
        let path = url.standardizedFileURL.path
        var state = UndoRecord.ItemState(path: path)
        var info = stat()
        guard lstat(path, &info) == 0 else { return state }
        let capability = try? services.volumes.capability(for: url)
        state.volumeUUID = capability?.uuid ?? capability?.mountPoint
        if capability?.supportsPersistentIDs ?? false { state.fileID = UInt64(info.st_ino) }
        if !info.isDirectory {
            state.size = Int64(info.st_size)
            state.modificationDate = info.modificationDate
        } else if state.fileID == nil {
            state.size = nil
            state.modificationDate = nil
        }
        return state
    }

    /// The observation of an item's current place for ``UndoRecord/validate(observations:)``.
    static func observe(_ state: UndoRecord.ItemState, services: OperationServices) -> UndoRecord.Observation {
        var info = stat()
        if lstat(state.path, &info) == 0 {
            var found = capture(URL(fileURLWithPath: state.path), services: services)
            // Compare like with like: a state recorded without a file ID is matched by size and date.
            if state.fileID == nil { found.fileID = nil }
            if state.modificationDate == nil, state.size == nil { found.modificationDate = nil; found.size = nil }
            return UndoRecord.Observation(found: found)
        }
        if let uuid = state.volumeUUID, !isMounted(uuid: uuid, path: state.path, services: services) {
            let name = services.volumes.knownName(forUUID: uuid) ?? services.ledger.volumeName(forUUID: uuid) ?? volumeName(for: state.path)
            return UndoRecord.Observation(found: nil, disconnectedVolumeName: name)
        }
        return UndoRecord.Observation(found: nil)
    }

    private static func isMounted(uuid: String, path: String, services: OperationServices) -> Bool {
        if services.volumes.rootPath(forUUID: uuid) != nil { return true }
        // Volumes without a UUID are recorded by mount point.
        var info = stat()
        return uuid.hasPrefix("/") && stat(uuid, &info) == 0
    }

    /// The volume name of a path on a disconnected volume ("/Volumes/KINGSTON/…" → "KINGSTON").
    static func volumeName(for path: String) -> String {
        let components = path.split(separator: "/")
        if components.count >= 2, components[0] == "Volumes" { return String(components[1]) }
        return (path as NSString).lastPathComponent
    }
}
