import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// Moves items to the Trash of their volume and lists the user's Trash folders (DEV-094,
/// DEV-095, OPS-075, OPS-078). Blocking; the engine calls it on a job's private queue.
///
/// Production uses ``SystemTrash`` (`FileManager.trashItem`, boot volume `~/.Trash`, other
/// volumes `.Trashes/<uid>`); tests use ``FolderTrash`` with an injected folder so they never
/// touch the user's real Trash.
public protocol TrashProviding: Sendable {
    /// Moves `url` to the Trash of its volume and returns its location there. Throws
    /// `ExplorerError` of kind `.trashUnavailable` when the volume has no Trash (OPS-078).
    func moveToTrash(_ url: URL) throws -> URL
    /// The current user's Trash folders on the mounted volumes, or only on the volume of
    /// `volume` (Empty Trash, DEV-100; per volume, DEVICES-G7).
    func trashFolders(onVolumeOf volume: URL?) -> [URL]
}

/// The system Trash (`FileManager.trashItem(at:resultingItemURL:)`).
public struct SystemTrash: TrashProviding {
    public init() {}

    public func moveToTrash(_ url: URL) throws -> URL {
        var resulting: NSURL?
        do {
            try FileManager().trashItem(at: url, resultingItemURL: &resulting)
        } catch {
            throw Self.map(error, url: url)
        }
        return (resulting as URL?) ?? url
    }

    public func trashFolders(onVolumeOf volume: URL?) -> [URL] {
        let manager = FileManager()
        var volumes: [URL]
        if let volume {
            volumes = [volume]
        } else {
            volumes = manager.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsLocalKey], options: [.skipHiddenVolumes]) ?? []
            if !volumes.contains(where: { $0.path == "/" }) { volumes.insert(URL(fileURLWithPath: "/"), at: 0) }
        }
        var folders: [URL] = []
        for volume in volumes {
            // Error 3328 (`ENOENT`) means the volume has no Trash yet: nothing to empty. Never
            // create one from a scan (DEV-094).
            guard let folder = try? manager.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: volume, create: false) else {
                continue
            }
            let standardized = folder.standardizedFileURL
            if !folders.contains(standardized) { folders.append(standardized) }
        }
        return folders
    }

    /// `NSFeatureUnsupportedError`, `ENOTSUP` and `EPERM` on a writable folder mean the volume
    /// has no Trash (OPS-078).
    static func map(_ error: any Error, url: URL) -> ExplorerError {
        let nsError = error as NSError
        let posix = (nsError.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? Int32($0.code) : nil }
            ?? (nsError.domain == NSPOSIXErrorDomain ? Int32(nsError.code) : nil)
        let unsupported = (nsError.domain == NSCocoaErrorDomain && nsError.code == NSFeatureUnsupportedError)
            || posix == ENOTSUP || posix == EOPNOTSUPP
        let permission = (nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteNoPermissionError) || posix == EPERM
        if unsupported || (permission && access(url.deletingLastPathComponent().path, W_OK) == 0) {
            return ExplorerError(.trashUnavailable, url: url, domain: nsError.domain, code: nsError.code, posixCode: posix,
                                 underlyingDescription: nsError.localizedDescription)
        }
        return ExplorerError(error, url: url)
    }
}

/// A Trash inside an injected folder (tests, CHECK OPS-075 "the (fake) Trash"). Items are
/// renamed into `folder` with Finder-style unique names (`a 2.txt`), items of other volumes are
/// moved there by copying; `unavailable` simulates volumes without a Trash (OPS-078).
public final class FolderTrash: TrashProviding {
    /// The folder that receives trashed items.
    public let folder: URL
    private let unavailable: @Sendable (URL) -> Bool

    public init(folder: URL, unavailable: @escaping @Sendable (URL) -> Bool = { _ in false }) {
        self.folder = folder.standardizedFileURL
        self.unavailable = unavailable
    }

    public func moveToTrash(_ url: URL) throws -> URL {
        if unavailable(url) { throw ExplorerError(.trashUnavailable, url: url) }
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw ExplorerError.posix(errno, url: url) }
        if info.isUserImmutable { throw ExplorerError.posix(EPERM, url: url) }
        let generator = NameGenerator(style: .finder)
        for candidate in generator.candidates(for: url.lastPathComponent, isFolder: info.isDirectory, strategy: .numbered).prefix(10_000) {
            let destination = folder.appending(component: candidate) // posix-name: numbered POSIX name
            if renameatx_np(AT_FDCWD, url.path, AT_FDCWD, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            let code = errno
            if code == EEXIST { continue }
            if code == EXDEV {
                // An item on another volume: moved by copying (the fake has one folder for all volumes).
                if FileManager.default.fileExists(atPath: destination.path) { continue }
                do {
                    try FileManager.default.moveItem(at: url, to: destination)
                } catch {
                    throw ExplorerError(error, url: url)
                }
                return destination
            }
            throw ExplorerError.posix(code, url: url)
        }
        throw ExplorerError(.alreadyExists, url: folder)
    }

    public func trashFolders(onVolumeOf volume: URL?) -> [URL] {
        [folder]
    }
}
