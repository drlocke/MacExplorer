import Darwin
import ExplorerCore
import Foundation

/// The original that a Replace moved out of the way (OPS-G007).
struct ReplacedOriginal {
    /// Where the original was (the final path).
    var originalURL: URL
    /// Its place in the Trash, `nil` when the volume has no Trash and it was deleted, or when it
    /// was kept beside the new item.
    var trashedURL: URL?
    /// Its state before the replace (for the undo record).
    var state: UndoRecord.ItemState
    /// The name it was kept under when it could not go to the Trash.
    var keptAs: String?
}

/// Atomic publishing and loss-free replacing (OPS-G005, OPS-G006, OPS-G007).
struct Publisher {
    let runtime: JobRuntime
    var posix: EnginePOSIX { runtime.posix }

    /// Publishes `tempName` as `finalName` in `directory` without ever replacing an existing
    /// item: `RENAME_EXCL` where the volume advertises it, otherwise the placeholder method
    /// (claim the name with an own 0-byte file or empty folder, journal it, then rename the temp
    /// over the own placeholder). Throws `EEXIST` when the name is taken.
    func publish(directory: Int32, folder: String, tempName: String, finalName: String, isDirectory: Bool, capability: VolumeCapability) throws {
        try publish(from: directory, name: tempName, to: directory, folder: folder, finalName: finalName, isDirectory: isDirectory, capability: capability)
    }

    /// Renames `name` in `from` to `finalName` in `to` (same volume) without replacing anything
    /// (OPS-053, OPS-G006).
    func publish(from source: Int32, name: String, to directory: Int32, folder: String, finalName: String, isDirectory: Bool, capability: VolumeCapability) throws {
        if capability.supportsExclusiveRenaming {
            try posix.renameExclusive(source, name, directory, finalName)
            return
        }
        if isDirectory {
            try posix.makeDirectory(directory, finalName, mode: 0o700)
        } else {
            let placeholder = try posix.open(directory, finalName, flags: O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, mode: 0o600, call: .create)
            placeholder.close()
        }
        if let info = try posix.status(directory, finalName) {
            var entry = JournalEntry(.placeholder)
            entry.folder = folder
            entry.name = finalName
            entry.devIno = info.identity
            runtime.journal?.append(entry)
        }
        do {
            try posix.rename(source, name, directory, finalName)
        } catch {
            // Never leave the own placeholder behind (a crash leaves it for the recovery).
            if simulatedCrash(in: error) == nil {
                if isDirectory { _ = unlinkat(directory, finalName, AT_REMOVEDIR) } else { _ = unlinkat(directory, finalName, 0) }
            }
            throw error
        }
    }

    /// Replaces the item `finalName` with the complete temp `tempName` so that at every instant
    /// either the original or the complete new item exists; the original then goes to the Trash
    /// (OPS-G007). APFS: `RENAME_SWAP`; other volumes: the backup method.
    func replace(
        directory: Int32, folder: String, tempName: String, finalName: String, tempIsDirectory: Bool,
        capability: VolumeCapability, originalState: UndoRecord.ItemState
    ) throws -> ReplacedOriginal {
        let originalURL = URL(fileURLWithPath: (folder as NSString).appendingPathComponent(finalName)) // posix-name: POSIX name
        let holderName: String
        if capability.supportsSwapRenaming {
            try posix.renameSwap(directory, tempName, finalName, capability: capability)
            var entry = JournalEntry(.swap)
            entry.folder = folder
            entry.name = finalName
            entry.tempName = tempName
            runtime.journal?.append(entry)
            runtime.journal?.barrier()
            holderName = tempName
        } else {
            var backupName = runtime.temporaryNames.next(backup: true)
            while try posix.status(directory, backupName) != nil { backupName = runtime.temporaryNames.next(backup: true) }
            try posix.rename(directory, finalName, directory, backupName)
            var entry = JournalEntry(.backup)
            entry.folder = folder
            entry.name = finalName
            entry.backupName = backupName
            entry.tempName = tempName
            runtime.journal?.append(entry)
            runtime.journal?.barrier()
            do {
                try publish(directory: directory, folder: folder, tempName: tempName, finalName: finalName, isDirectory: tempIsDirectory, capability: capability)
            } catch {
                // Put the original back; the new item stays under its temp name for the caller.
                if simulatedCrash(in: error) == nil { Self.renameBack(directory, backupName, finalName) }
                throw error
            }
            holderName = backupName
        }
        return try disposeOfReplaced(directory: directory, folder: folder, currentName: holderName, originalName: finalName,
                                     originalURL: originalURL, originalState: originalState)
    }

    /// Moves a replaced original (now under a hidden temp or backup name) to the Trash under its
    /// original name, so the Trash shows "report.txt" and the ledger records where it came from.
    /// Volumes without a Trash delete it; when trashing is impossible it is kept beside the new
    /// item under a keep-both name (never lost).
    ///
    /// Throws only an injected crash point (tests); every other failure keeps the original.
    /// `keepingIn` is the folder of the new item when the original waits elsewhere (a staging
    /// folder, OPS-G005): a kept original goes back beside the new item.
    func disposeOfReplaced(
        directory: Int32, folder: String, currentName: String, originalName: String, originalURL: URL,
        originalState: UndoRecord.ItemState, keepingIn itemDirectory: Int32? = nil
    ) throws -> ReplacedOriginal {
        let holder = runtime.temporaryNames.next()
        if mkdirat(directory, holder, 0o700) == 0 {
            _ = setHidden(directory, holder)
            // Journaled like a backup, so a crash before it reached the Trash is repaired at
            // relaunch (the original goes to the Trash then, OPS-G007, OPS-G010).
            var entry = JournalEntry(.backup)
            entry.folder = folder
            entry.name = originalName
            entry.backupName = (holder as NSString).appendingPathComponent(originalName) // posix-name: POSIX names
            runtime.journal?.append(entry)
            runtime.journal?.barrier()
            if renameat(directory, currentName, directory, (holder as NSString).appendingPathComponent(originalName)) == 0 { // posix-name: POSIX names
                let inHolder = URL(fileURLWithPath: ((folder as NSString).appendingPathComponent(holder) as NSString).appendingPathComponent(originalName)) // posix-name: POSIX names
                let trash = TrashMover(runtime: runtime)
                do {
                    let trashed = try trash.moveToTrash(inHolder, recordingOriginal: originalURL)
                    _ = unlinkat(directory, holder, AT_REMOVEDIR)
                    return ReplacedOriginal(originalURL: originalURL, trashedURL: trashed, state: originalState)
                } catch {
                    if let crash = simulatedCrash(in: error) { throw crash }
                    let explorerError = ExplorerError(error, url: inHolder)
                    if explorerError.kind == .trashUnavailable {
                        TreeRemover(runtime: runtime).removeQuietly(inHolder)
                        _ = unlinkat(directory, holder, AT_REMOVEDIR)
                        return ReplacedOriginal(originalURL: originalURL, trashedURL: nil, state: originalState)
                    }
                    Log.ops.error("A replaced item could not be moved to the Trash: \(explorerError.kind.classID, privacy: .public)")
                    // Keep it beside the new item under a keep-both name.
                    let kept = keepBeside(directory: directory, from: (holder as NSString).appendingPathComponent(originalName), originalName: originalName, // posix-name: POSIX names
                                          in: itemDirectory ?? directory)
                    _ = unlinkat(directory, holder, AT_REMOVEDIR)
                    return ReplacedOriginal(originalURL: originalURL, trashedURL: nil, state: originalState, keptAs: kept)
                }
            }
            _ = unlinkat(directory, holder, AT_REMOVEDIR)
        }
        let kept = keepBeside(directory: directory, from: currentName, originalName: originalName, in: itemDirectory ?? directory)
        return ReplacedOriginal(originalURL: originalURL, trashedURL: nil, state: originalState, keptAs: kept)
    }

    // MARK: Temps staged outside a cloud folder (OPS-G005)

    /// The folder a temp was written to when it is not the destination folder: the item
    /// replacement directory of a cloud destination, on the same volume.
    struct Staging {
        let descriptor: Int32
        let folder: String
    }

    /// Runs `body` as a coordinated write of `url` (`NSFileCoordinator`, `.forReplacing`): the
    /// cloud provider, a file presenter of its domain, learns about the new item as one change
    /// and never sees a partial file. Blocks while presenters relinquish the item, on the job's
    /// own queue.
    func coordinatedWrite<T>(of url: URL, _ body: () throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { _ in
            result = Result { try body() }
        }
        if let result { return try result.get() }
        let code = coordinationError.flatMap { $0.domain == NSPOSIXErrorDomain ? Int32($0.code) : nil } ?? EIO
        Log.ops.error("A coordinated write was refused: \(coordinationError?.domain ?? "", privacy: .public) \(coordinationError?.code ?? 0, privacy: .public)")
        throw EngineIOError.posix(code, call: .renameExclusive, path: url.lastPathComponent)
    }

    /// Publishes a staged temp as `finalName` in `directory` without replacing anything, as a
    /// coordinated write.
    func publish(staged: Staging, tempName: String, directory: Int32, folder: String, finalName: String, isDirectory: Bool,
                 capability: VolumeCapability) throws {
        let finalURL = URL(fileURLWithPath: folder, isDirectory: true).appending(component: finalName) // posix-name: POSIX name
        try coordinatedWrite(of: finalURL) {
            try publish(from: staged.descriptor, name: tempName, to: directory, folder: folder, finalName: finalName, isDirectory: isDirectory,
                        capability: capability)
        }
    }

    /// Replaces `finalName` in `directory` with a staged temp (OPS-G007), as a coordinated write:
    /// APFS swaps the two across the folders, so the original ends up under the temp's name in
    /// the staging folder and goes to the Trash from there; other volumes first move the temp
    /// into the folder and use the backup method.
    func replace(staged: Staging, tempName: String, directory: Int32, folder: String, finalName: String, tempIsDirectory: Bool,
                 capability: VolumeCapability, originalState: UndoRecord.ItemState) throws -> ReplacedOriginal {
        let originalURL = URL(fileURLWithPath: (folder as NSString).appendingPathComponent(finalName)) // posix-name: POSIX name
        guard capability.supportsSwapRenaming else {
            // Into the destination folder under the temp's own (unique, hidden) name, never
            // replacing anything: RENAME_EXCL or the placeholder method (OPS-G006).
            try publish(from: staged.descriptor, name: tempName, to: directory, folder: folder, finalName: tempName, isDirectory: tempIsDirectory,
                        capability: capability)
            if let info = try posix.status(directory, tempName) {
                // The temp now lives in the destination folder: journaled there for the recovery.
                var entry = JournalEntry(.begin)
                entry.folder = folder
                entry.tempName = tempName
                entry.devIno = info.identity
                entry.item = originalURL.path
                runtime.journal?.append(entry)
            }
            runtime.services.temporaryNames.register(tempName, inFolder: folder)
            defer { runtime.services.temporaryNames.unregister(tempName, inFolder: folder) }
            do {
                return try coordinatedWrite(of: originalURL) {
                    try replace(directory: directory, folder: folder, tempName: tempName, finalName: finalName, tempIsDirectory: tempIsDirectory,
                                capability: capability, originalState: originalState)
                }
            } catch {
                // The new item is still the temp: back to the staging folder, where the caller
                // discards it (a crash leaves it to the recovery, which knows both places).
                if simulatedCrash(in: error) == nil, renameat(directory, tempName, staged.descriptor, tempName) != 0 {
                    TreeRemover(runtime: runtime).removeQuietly(URL(fileURLWithPath: (folder as NSString).appendingPathComponent(tempName))) // posix-name: generated temp name
                }
                throw error
            }
        }
        try coordinatedWrite(of: originalURL) {
            try posix.renameSwap(staged.descriptor, tempName, directory, finalName, capability: capability)
            // After the swap the staging folder holds the original under the temp's name.
            var entry = JournalEntry(.swap)
            entry.folder = staged.folder
            entry.name = finalName
            entry.tempName = tempName
            runtime.journal?.append(entry)
            runtime.journal?.barrier()
        }
        return try disposeOfReplaced(directory: staged.descriptor, folder: staged.folder, currentName: tempName, originalName: finalName,
                                     originalURL: originalURL, originalState: originalState, keepingIn: directory)
    }

    /// Renames `name` in `directory` to the first free keep-both name of the original in
    /// `target` (the same folder, or the new item's folder when the original waits elsewhere).
    private func keepBeside(directory: Int32, from name: String, originalName: String, in target: Int32) -> String? {
        let generator = NameGenerator(style: runtime.settings.files.copyNaming == .finder ? .finder : .windows)
        for candidate in generator.candidates(for: FileNameCodec.display(fromPOSIX: originalName), isFolder: false, strategy: .numbered).dropFirst().prefix(1_000) {
            let posixName = FileNameCodec.posix(fromDisplay: candidate)
            if renameatx_np(directory, name, target, posixName, UInt32(RENAME_EXCL)) == 0 { return posixName }
            if errno == ENOTSUP {
                var info = stat()
                if fstatat(target, posixName, &info, AT_SYMLINK_NOFOLLOW) != 0, renameat(directory, name, target, posixName) == 0 { return posixName }
            }
        }
        return nil
    }

    /// Renames `from` to `to` without replacing anything, also on volumes without exclusive
    /// renames (the name is checked right before).
    static func renameBack(_ directory: Int32, _ from: String, _ to: String) {
        if renameatx_np(directory, from, directory, to, UInt32(RENAME_EXCL)) == 0 { return }
        guard errno == ENOTSUP || errno == EINVAL else { return }
        var info = stat()
        if fstatat(directory, to, &info, AT_SYMLINK_NOFOLLOW) != 0 { _ = renameat(directory, from, directory, to) }
    }

    private func setHidden(_ directory: Int32, _ name: String) -> Bool {
        let fd = openat(directory, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return fchflags(fd, UInt32(UF_HIDDEN)) == 0
    }
}
