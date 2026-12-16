import Darwin
import Foundation

/// Whether file-system access on the current thread may download ("materialize") dataless
/// cloud files (DEV-067, VIEWS-G274).
///
/// Background workers (folder sizes, search crawler, thumbnails, metadata, Git, archive
/// listing) run with ``doNotMaterialize``: an access that would need a download fails
/// (`EDEADLK` for directories) instead of downloading. Threads that perform a user-initiated
/// open or copy run with ``materialize``. The policy is thread state set with `setiopolicy_np`
/// (`IOPOL_SCOPE_THREAD`); it performs no I/O of its own (D-37). Because Swift tasks can
/// switch threads at suspension points, apply it only around synchronous work on a dedicated
/// thread (``withIOPolicy(_:_:)``).
public enum DatalessIOPolicy: Int32, Sendable, Hashable, CaseIterable {
    /// The inherited process default.
    case `default` = 0
    /// Never download dataless files (`IOPOL_MATERIALIZE_DATALESS_FILES_OFF`).
    case doNotMaterialize = 1
    /// Download dataless files on access (`IOPOL_MATERIALIZE_DATALESS_FILES_ON`).
    case materialize = 2

    /// The policy of the calling thread.
    public static var currentThread: DatalessIOPolicy {
        let value = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        guard value >= 0 else { return .default }
        return DatalessIOPolicy(rawValue: value & IOPOL_MATERIALIZE_DATALESS_FILES_BASIC_MASK) ?? .default
    }

    /// Sets the policy of the calling thread; throws the POSIX error when the call fails.
    public static func setCurrentThread(_ policy: DatalessIOPolicy) throws(ExplorerError) {
        if setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy.rawValue) != 0 {
            throw ExplorerError.posix(errno)
        }
    }
}

/// Runs `body` on the calling thread with the dataless-file I/O policy `policy` and restores
/// the previous policy afterwards (DEV-067). `body` must be synchronous: the policy is thread
/// state and does not follow a task across suspension points.
public func withIOPolicy<T, E: Error>(_ policy: DatalessIOPolicy, _ body: () throws(E) -> T) throws(E) -> T {
    let previous = DatalessIOPolicy.currentThread
    let changed = previous != policy
        && setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, policy.rawValue) == 0
    if !changed, previous != policy {
        Log.fs.error("setiopolicy_np failed with errno \(errno, privacy: .public); continuing with the inherited policy")
    }
    defer {
        if changed { _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, previous.rawValue) }
    }
    return try body()
}
