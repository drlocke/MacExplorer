import ExplorerCore
import Foundation

/// The jobs that undo the writer operations' metadata changes: the engine's `UndoExecutor` runs
/// the returned job for `UndoRecord.InverseStep.restoreMetadata(_:values:)` (OPS-109).
///
/// - property values (``PropertyField`` keys) → ``PropertyWriteJob``,
/// - permissions (``PermissionsJob/modeUndoKey`` …) → ``PermissionsJob``,
/// - entries added to a ZIP (``ZipUpdateJob/removeEntriesUndoKey``) → ``ZipUpdateJob`` deleting them,
/// - file compression (``FileCompressionJob/undoKey``) → ``FileCompressionJob``,
/// - custom icons (``CustomIconJob/undoKey``) → ``CustomIconJob``,
/// - link targets (``ReplaceAliasJob/undoKey``, ``SymbolicLinkRetargetJob/undoKey``,
///   ``InternetShortcutUpdateJob/undoKey``) → the same job writing the previous contents back.
public enum WriterUndo {
    /// What the restoration jobs need.
    public struct Dependencies: Sendable {
        public var passwords: ArchivePasswordStore
        public var privileged: (any PrivilegedExecuting)?
        public var processRunner: any ProcessRunning

        public init(passwords: ArchivePasswordStore, privileged: (any PrivilegedExecuting)? = nil, processRunner: any ProcessRunning = ProcessRunner()) {
            self.passwords = passwords
            self.privileged = privileged
            self.processRunner = processRunner
        }
    }

    /// Whether an undo value key belongs to the writer jobs.
    public static func handles(_ key: String) -> Bool {
        PropertyField(rawValue: key) != nil || key.hasPrefix("permissions.") || key == ZipUpdateJob.removeEntriesUndoKey
            || key == FileCompressionJob.undoKey || key == CustomIconJob.undoKey || LinkUpdate.handles(key)
    }

    /// The job that writes `values` back at `item`, `nil` when no value belongs to the writers.
    public static func restorationJob(values: [String: SettingValue], at item: URL, dependencies: Dependencies,
                                      now: @escaping @Sendable () -> Date = Date.init) -> (any OperationJob)? {
        if let entries = values[ZipUpdateJob.removeEntriesUndoKey]?.arrayValue?.compactMap(\.stringValue), !entries.isEmpty {
            return ZipUpdateJob(archive: item, change: .delete(entries: entries), passwords: dependencies.passwords, now: now)
        }
        if let compressed = values[FileCompressionJob.undoKey]?.boolValue {
            return FileCompressionJob(targets: [item], compress: compressed, processRunner: dependencies.processRunner, now: now)
        }
        if let job = LinkUpdate.restorationJob(values: values, at: item, now: now) {
            return job
        }
        if let icon = values[CustomIconJob.undoKey] {
            return CustomIconJob(target: item, image: icon.stringValue.flatMap { Data(base64Encoded: $0) }, now: now)
        }
        if values.keys.contains(where: { $0.hasPrefix("permissions.") }) {
            return PermissionsJob(restoring: values, at: item, now: now)
        }
        let properties = values.filter { PropertyField(rawValue: $0.key) != nil }
        guard !properties.isEmpty else { return nil }
        return PropertyWriteJob(restoring: properties, at: item, privileged: dependencies.privileged, now: now)
    }
}
