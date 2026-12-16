import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The passwords of encrypted archives for this session (DEV-085): kept only in memory, keyed by
/// the archive's identity (path, file ID, size and modification date), cleared on quit.
///
/// The password prompt runs through the job's recovery flow: an extract or update job reports
/// ``ExplorerError/Kind/archiveError(_:)`` `wrongPassword` for the archive; the dialog layer shows
/// "Password needed", stores the entered password with ``offer(_:for:rememberForSession:)`` and
/// answers *Try Again*; the job then reads it with ``password(for:)``. A password offered without
/// "Remember for this session" is used by the next attempt only.
public final class ArchivePasswordStore: Sendable {
    /// The identity of an archive file.
    public struct ArchiveIdentity: Hashable, Sendable {
        public var path: String
        public var fileID: UInt64
        public var size: Int64
        public var modificationSeconds: Int

        /// The identity of the archive at `url` now, `nil` when it cannot be read.
        public init?(_ url: URL) {
            guard let info = try? WriterPOSIX.status(url) else { return nil }
            path = url.standardizedFileURL.path
            fileID = UInt64(info.st_ino)
            size = Int64(info.st_size)
            modificationSeconds = info.st_mtimespec.tv_sec
        }

        init(path: String) {
            self.path = path
            fileID = 0
            size = 0
            modificationSeconds = 0
        }
    }

    private struct State {
        var remembered: [ArchiveIdentity: ArchivePassword] = [:]
        /// One-shot passwords, keyed by path (the identity of an updated archive changes).
        var pending: [String: ArchivePassword] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    /// The password to try for an archive: a pending one first, then a remembered one.
    public func password(for archive: URL) -> ArchivePassword? {
        let identity = ArchiveIdentity(archive)
        let path = archive.standardizedFileURL.path
        return state.withLock { state in
            if let pending = state.pending.removeValue(forKey: path) { return pending }
            return identity.flatMap { state.remembered[$0] }
        }
    }

    /// Stores a password entered in the prompt.
    public func offer(_ password: ArchivePassword, for archive: URL, rememberForSession: Bool) {
        let path = archive.standardizedFileURL.path
        let identity = ArchiveIdentity(archive)
        state.withLock { state in
            state.pending[path] = password
            if rememberForSession, let identity { state.remembered[identity] = password }
        }
    }

    /// Records that a password worked (remembered passwords of rewritten archives follow the new identity).
    func confirm(_ password: ArchivePassword, for archive: URL, remember: Bool) {
        guard remember, let identity = ArchiveIdentity(archive) else { return }
        state.withLock { $0.remembered[identity] = password }
    }

    /// The password remembered for the archive in this session, without taking a pending one
    /// (Quick Look previews of encrypted entries, DEV-085).
    public func rememberedPassword(for archive: URL) -> ArchivePassword? {
        guard let identity = ArchiveIdentity(archive) else { return nil }
        return state.withLock { $0.remembered[identity] }
    }

    /// Whether a remembered password exists for the archive.
    public func hasRememberedPassword(for archive: URL) -> Bool {
        guard let identity = ArchiveIdentity(archive) else { return false }
        return state.withLock { $0.remembered[identity] != nil }
    }

    /// Forgets a remembered password (a wrong remembered password).
    public func forget(_ archive: URL) {
        let identity = ArchiveIdentity(archive)
        let path = archive.standardizedFileURL.path
        state.withLock { state in
            if let identity { state.remembered[identity] = nil }
            state.pending[path] = nil
        }
    }

    /// Clears every password (on quit).
    public func clear() {
        state.withLock { $0 = State() }
    }
}
