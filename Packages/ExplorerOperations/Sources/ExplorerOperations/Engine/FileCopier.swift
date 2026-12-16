import Darwin
import ExplorerCore
import Foundation

/// The options of one data copy (OPS-054, OPS-G033).
struct CopyOptions {
    /// Copy extended attributes (tags, Finder info, resource forks, quarantine). Off only with
    /// `files.avoidAppleDoubleFiles` on a non-Mac destination (OPS-054, OPS-120).
    var copiesExtendedAttributes = true
    /// The creation date of copies (`files.copiesGetNewCreationDate`: the copy time); `nil`
    /// keeps the source's creation date.
    var newCreationDate: Date?
    /// `COPYFILE_STATE_BSIZE`, `nil` for the default.
    var blockSize: Int?
    /// Copy what can be read, zero-filling unreadable blocks (OPS-G033).
    var rescue = false
    /// Flush the temp before it is published (`F_BARRIERFSYNC`, OPS-G008).
    var flushBeforePublish = true
    /// `fsync` the file (cross-volume moves: every file is durable before its batch barrier).
    var fsyncFile = false
}

/// A file copied into a temp (not yet published).
struct TempCopy {
    /// The temp name in the destination folder.
    var tempName: String
    /// The open temp (flags are applied after publishing).
    var descriptor: OwnedDescriptor
    /// The open source: its ACL is applied after publishing (an ACL that denies deleting would
    /// otherwise block the rename that publishes the temp).
    var source: OwnedDescriptor
    /// Extended attributes are copied (not with `files.avoidAppleDoubleFiles` on a non-Mac
    /// volume, OPS-054); the ACL and the quarantine value follow the same rule.
    var copiesExtendedAttributes: Bool
    /// The destination's identity.
    var identity: FileIdentity
    /// The source's status before the copy.
    var sourceBefore: stat
    /// The source changed while it was copied (OPS-G014).
    var sourceChanged: Bool
    /// The bytes that could not be read and were zero-filled (rescue copies).
    var damagedRanges: [Range<Int64>] = []
    /// The destination size.
    var size: Int64
    var modificationNanoseconds: Int64
}

/// Shared state between `fcopyfile` and its C status callback. The callback runs synchronously
/// on the job's queue during `fcopyfile`, so the box is only touched from that thread.
final class CopyfileCallbackBox {
    let context: any OperationContext
    let report: (Int64) -> Void
    /// The temp being written (it gets the Time Machine exclusion after 60 s, OPS-G011).
    let destination: Int32
    /// The engine's monotonic clock (``OperationServices/clock``).
    let clock: @Sendable () -> ContinuousClock.Instant
    let started: ContinuousClock.Instant
    var copied: Int64 = 0
    var wasCancelled = false
    var isExcludedFromBackup = false

    init(context: any OperationContext, destination: Int32, clock: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
         report: @escaping (Int64) -> Void) {
        self.context = context
        self.destination = destination
        self.clock = clock
        started = clock()
        self.report = report
    }

    /// Marks the temp as excluded from Time Machine once it lived for
    /// ``FileCopier/backupExclusionDelay``.
    func excludeFromBackupIfOld() {
        guard !isExcludedFromBackup, clock() - started > FileCopier.backupExclusionDelay else { return }
        isExcludedFromBackup = true
        let value = FileCopier.backupExclusionValue
        _ = value.withUnsafeBytes { fsetxattr(destination, FileCopier.backupExclusionAttribute, $0.baseAddress, value.count, 0, 0) }
    }
}

/// The `copyfile(3)` status callback (`COPYFILE_STATE_STATUS_CB`): reports progress per written
/// chunk, blocks while the job is paused and returns `COPYFILE_QUIT` on cancel (OPS-044).
/// Built in a nonisolated context, as C callbacks must be (CLAUDE.md).
nonisolated let copyfileStatusCallback: copyfile_callback_t = { what, stage, state, _, _, info in
    guard let info else { return COPYFILE_CONTINUE }
    let box = Unmanaged<CopyfileCallbackBox>.fromOpaque(info).takeUnretainedValue()
    if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS {
        var copied: off_t = 0
        if copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) == 0 {
            box.copied = Int64(copied)
            box.report(Int64(copied))
        }
        box.excludeFromBackupIfOld()
    }
    if stage == COPYFILE_ERR { return COPYFILE_QUIT }
    do {
        try box.context.waitWhilePausedBlocking()
    } catch {
        box.wasCancelled = true
        return COPYFILE_QUIT
    }
    return COPYFILE_CONTINUE
}

/// Copies single files, links and folder metadata descriptor-relative (OPS-053, OPS-054,
/// OPS-056, OPS-G005, OPS-G014, OPS-G033).
struct FileCopier {
    let runtime: JobRuntime
    var posix: EnginePOSIX { runtime.posix }

    /// The cap of zero-filled bytes of a rescue copy (OPS-G033).
    static let rescueZeroFillLimit: Int64 = 64 << 20
    /// The block size of a rescue copy.
    static let rescueBlockSize = 4 * 1024
    /// The extended attribute listing the damaged ranges of a rescue copy.
    static let damagedRangesAttribute = "de.macexplorer.MacExplorer.damaged-ranges"
    /// Time Machine's exclusion attribute for temps older than 60 s (OPS-G011).
    static let backupExclusionAttribute = "com.apple.metadata:com_apple_backup_excludeItem"
    /// How long a temp lives before it is excluded from Time Machine (OPS-G011).
    static let backupExclusionDelay: Duration = .seconds(60)
    /// Its value (the binary property list string `com.apple.backupd`, as `tmutil` writes it).
    static let backupExclusionValue: Data = (try? PropertyListSerialization.data(fromPropertyList: "com.apple.backupd", format: .binary, options: 0)) ?? Data()
    /// Flags the owner can set (`UF_SETTABLE`).
    static let userSettableFlags: UInt32 = 0x0000_FFFF

    // MARK: Regular files

    /// Copies the source file `name` in `sourceDirectory` into a new hidden temp in
    /// `destinationDirectory`. The temp is flushed and carries the source's metadata except the
    /// locked flag; ``finishPublished(_:sourceFlags:name:)`` applies the flags after publishing.
    /// `finalFolder` is the folder the copy is published in when the temp is written elsewhere
    /// (the staging folder of a cloud destination, OPS-G005).
    func copyToTemp(
        sourceDirectory: Int32, name: String, destinationDirectory: Int32, destinationFolder: String,
        options: CopyOptions, progressBase: Int64, finalFolder: String? = nil
    ) throws -> TempCopy {
        let source = try posix.open(sourceDirectory, name, flags: O_RDONLY | O_NOFOLLOW, call: .openSource)
        let before = try posix.status(source.fd, path: name)
        guard before.isRegularFile else { throw EngineIOError.posix(EINVAL, call: .openSource, path: name) }
        let tempName = runtime.temporaryNames.next()
        let temp = try posix.open(destinationDirectory, tempName, flags: O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, mode: 0o600, call: .create)
        runtime.services.temporaryNames.register(tempName, inFolder: destinationFolder)
        var keepTemp = false
        defer {
            if !keepTemp {
                _ = unlinkat(destinationDirectory, tempName, 0)
                runtime.services.temporaryNames.unregister(tempName, inFolder: destinationFolder)
            }
        }
        do {
            _ = fchflags(temp.fd, UInt32(UF_HIDDEN))
            let tempInfo = try posix.status(temp.fd, path: tempName)
            var begin = JournalEntry(.begin)
            begin.folder = destinationFolder
            begin.tempName = tempName
            begin.devIno = tempInfo.identity
            begin.item = ((finalFolder ?? destinationFolder) as NSString).appendingPathComponent(name) // posix-name: POSIX name
            runtime.journal?.append(begin)

            try runtime.services.hooks?.check(.readSource, path: name)
            try runtime.services.hooks?.check(.write, path: tempName)
            var damaged: [Range<Int64>] = []
            var excludedFromBackup = false
            if options.rescue {
                damaged = try rescueCopy(from: source.fd, to: temp.fd, name: name, size: Int64(before.st_size), progressBase: progressBase)
                try copyMetadata(from: source.fd, to: temp.fd, extendedAttributes: options.copiesExtendedAttributes, includesACL: false, path: tempName)
            } else {
                excludedFromBackup = try copyData(from: source.fd, to: temp.fd, name: name, options: options, progressBase: progressBase)
            }
            if options.copiesExtendedAttributes { copyQuarantineVerbatim(from: source.fd, to: temp.fd) }
            // A temp that lived longer than 60 s carried the exclusion only while it was a temp.
            if excludedFromBackup, posix.extendedAttribute(source.fd, Self.backupExclusionAttribute) == nil {
                posix.removeExtendedAttribute(temp.fd, Self.backupExclusionAttribute)
            }
            if !damaged.isEmpty {
                let text = damaged.map { "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: ";")
                try posix.setExtendedAttribute(temp.fd, Self.damagedRangesAttribute, Data(text.utf8), path: tempName)
            }

            // OPS-G014: size, times and identity must be unchanged, and every byte copied.
            let after = try posix.status(source.fd, path: name)
            let atPath = try posix.status(sourceDirectory, name)
            let destination = try posix.status(temp.fd, path: tempName)
            var changed = after.st_size != before.st_size
                || after.st_mtimespec.tv_sec != before.st_mtimespec.tv_sec || after.st_mtimespec.tv_nsec != before.st_mtimespec.tv_nsec
                || after.st_ctimespec.tv_sec != before.st_ctimespec.tv_sec || after.st_ctimespec.tv_nsec != before.st_ctimespec.tv_nsec
                || atPath?.identity != before.identity
            if !options.rescue, destination.st_size != before.st_size { changed = true }

            // The temp stays unlocked and hidden until it is published.
            let sourceFlags = before.st_flags & Self.userSettableFlags
            try posix.setFlags(temp.fd, (sourceFlags & ~UInt32(UF_IMMUTABLE | UF_APPEND)) | UInt32(UF_HIDDEN), path: tempName)
            let creation = options.newCreationDate?.timespecValue ?? before.st_birthtimespec
            try posix.setCreationDate(temp.fd, creation, path: tempName)
            if options.fsyncFile {
                try posix.flush(temp.fd, path: tempName)
            } else if options.flushBeforePublish {
                try posix.barrierFlush(temp.fd, path: tempName)
            }
            let final = try posix.status(temp.fd, path: tempName)
            keepTemp = true
            return TempCopy(
                tempName: tempName, descriptor: temp, source: source, copiesExtendedAttributes: options.copiesExtendedAttributes,
                identity: final.identity, sourceBefore: before, sourceChanged: changed,
                damagedRanges: damaged, size: Int64(final.st_size), modificationNanoseconds: final.modificationNanoseconds
            )
        } catch {
            // A crash point leaves the temp exactly as a killed process would.
            if simulatedCrash(in: error) != nil { keepTemp = true }
            throw error
        }
    }

    /// Unlinks a temp that will not be published.
    func discard(_ copy: TempCopy, in destinationDirectory: Int32, folder: String) {
        copy.descriptor.close()
        copy.source.close()
        _ = unlinkat(destinationDirectory, copy.tempName, 0)
        runtime.services.temporaryNames.unregister(copy.tempName, inFolder: folder)
    }

    /// Applies the source's ACL and flags to a published copy (hidden as the source, locked
    /// last, OPS-054) and closes it.
    func finishPublished(_ copy: TempCopy, folder: String) {
        if copy.copiesExtendedAttributes { applyACL(from: copy.source.fd, to: copy.descriptor.fd) }
        let flags = copy.sourceBefore.st_flags & Self.userSettableFlags
        if fchflags(copy.descriptor.fd, flags) != 0 {
            Log.ops.error("Flags of a copy could not be set: errno \(errno, privacy: .public)")
        }
        copy.descriptor.close()
        copy.source.close()
        runtime.services.temporaryNames.unregister(copy.tempName, inFolder: folder)
    }

    /// Copies the ACL of a source onto a published item (`COPYFILE_ACL`), keeping the quarantine
    /// value as it was (every `copyfile` call rewrites it).
    func applyACL(from source: Int32, to destination: Int32) {
        if fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ACL)) != 0, errno != ENOTSUP, errno != EOPNOTSUPP {
            Log.ops.error("The ACL of a copy could not be set: errno \(errno, privacy: .public)")
        }
        copyQuarantineVerbatim(from: source, to: destination)
    }

    /// `copyfile` rewrites the quarantine value (new time stamp, no agent name); the engine
    /// keeps it identical (OPS-120: Mark-of-the-Web parity, never stripped or changed).
    func copyQuarantineVerbatim(from source: Int32, to destination: Int32) {
        guard let value = posix.extendedAttribute(source, Self.quarantineAttribute) else { return }
        _ = value.withUnsafeBytes { fsetxattr(destination, Self.quarantineAttribute, $0.baseAddress, value.count, 0, 0) }
    }

    /// The download-origin marker (OPS-120).
    static let quarantineAttribute = "com.apple.quarantine"

    /// `fcopyfile` with `COPYFILE_ALL` (or without extended attributes), sparse data and the
    /// status callback. Returns whether the temp got the Time Machine exclusion meanwhile.
    private func copyData(from source: Int32, to destination: Int32, name: String, options: CopyOptions, progressBase: Int64) throws -> Bool {
        guard let state = copyfile_state_alloc() else { throw EngineIOError.posix(ENOMEM, call: .write, path: name) }
        defer { copyfile_state_free(state) }
        let runtime = runtime
        let box = CopyfileCallbackBox(context: runtime.context, destination: destination, clock: runtime.services.clock) { copied in
            runtime.reportBytes(base: progressBase, inFlight: copied)
        }
        let unmanaged = Unmanaged.passRetained(box)
        defer { unmanaged.release() }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyfileStatusCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), unmanaged.toOpaque())
        if let blockSize = options.blockSize {
            var size = blockSize
            copyfile_state_set(state, UInt32(COPYFILE_STATE_BSIZE), &size)
        }
        runtime.services.hooks?.recordBlockSize(options.blockSize ?? 0)
        // The ACL follows after publishing (``finishPublished(_:folder:)``).
        var flags = COPYFILE_DATA | COPYFILE_STAT | COPYFILE_DATA_SPARSE
        if options.copiesExtendedAttributes { flags |= COPYFILE_XATTR }
        if fcopyfile(source, destination, state, copyfile_flags_t(flags)) != 0 {
            let code = errno
            if box.wasCancelled || runtime.isCancelled { throw CancellationError() }
            throw EngineIOError.posix(code, call: Self.call(forCopyError: code), path: name)
        }
        if box.wasCancelled || runtime.isCancelled { throw CancellationError() }
        return box.isExcludedFromBackup
    }

    /// The side a failed data copy is attributed to (`copyfile` does not say): full or
    /// read-only destinations are write failures, everything else a source read (OPS-G029).
    static func call(forCopyError code: Int32) -> IOCall {
        switch code {
        case ENOSPC, EDQUOT, EFBIG, EROFS, EACCES: .write
        default: .readSource
        }
    }

    /// Copies metadata only (after a rescue copy, and for folders after their contents).
    func copyMetadata(from source: Int32, to destination: Int32, extendedAttributes: Bool, includesACL: Bool = true, path: String) throws {
        var flags = includesACL ? COPYFILE_SECURITY : COPYFILE_STAT
        if extendedAttributes { flags |= COPYFILE_XATTR }
        try runtime.services.hooks?.check(.writeMetadata, path: path)
        if fcopyfile(source, destination, nil, copyfile_flags_t(flags)) != 0 {
            let code = errno
            // File systems without ACL or xattr support reject parts of the metadata; the data is
            // what matters (the AppleDouble question was asked before, OPS-054).
            if code == ENOTSUP || code == EOPNOTSUPP || code == EINVAL { return }
            throw EngineIOError.posix(code, call: .writeMetadata, path: path)
        }
    }

    /// Copy Readable Parts (OPS-G033): 4 KiB blocks with `pread`, unreadable blocks zero-filled
    /// up to 64 MiB. Returns the zero-filled ranges.
    private func rescueCopy(from source: Int32, to destination: Int32, name: String, size: Int64, progressBase: Int64) throws -> [Range<Int64>] {
        var damaged: [Range<Int64>] = []
        var zeroFilled: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: Self.rescueBlockSize)
        var offset: Int64 = 0
        while offset < size {
            try runtime.checkpoint()
            let length = Int(min(Int64(Self.rescueBlockSize), size - offset))
            var read = -1
            var failed = try injectedReadFault("\(name)#\(offset)")
            if !failed {
                read = buffer.withUnsafeMutableBytes { pread(source, $0.baseAddress, length, off_t(offset)) }
                if read < 0 {
                    if errno == EINTR { continue }
                    failed = true
                }
            }
            if failed || read == 0 {
                zeroFilled += Int64(length)
                guard zeroFilled <= Self.rescueZeroFillLimit else { throw EngineIOError.posix(EIO, call: .readSource, path: name) }
                for index in 0..<length { buffer[index] = 0 }
                read = length
                if let last = damaged.last, last.upperBound == offset {
                    damaged[damaged.count - 1] = last.lowerBound..<(offset + Int64(length))
                } else {
                    damaged.append(offset..<(offset + Int64(length)))
                }
            }
            var written = 0
            while written < read {
                let result = buffer.withUnsafeBytes { pwrite(destination, $0.baseAddress! + written, read - written, off_t(offset) + off_t(written)) }
                if result < 0 {
                    if errno == EINTR { continue }
                    throw EngineIOError.posix(errno, call: .write, path: name)
                }
                written += result
            }
            offset += Int64(read)
            runtime.reportBytes(base: progressBase, inFlight: offset)
        }
        return damaged
    }

    /// Whether a read fault was injected for `path` (tests); a crash point stops the job.
    private func injectedReadFault(_ path: String) throws -> Bool {
        guard let hooks = runtime.services.hooks else { return false }
        do {
            try hooks.check(.readSource, path: path)
            return false
        } catch {
            if case .crash(let crash) = error { throw crash }
            return true
        }
    }

    // MARK: Clones (OPS-053, OPS-G005)

    /// Clones the source file into `destinationDirectory` under `name` (one transaction; `EEXIST`
    /// on collision). Clones keep every attribute; `newCreationDate` is applied afterwards.
    func clone(sourceDirectory: Int32, sourceName: String, destinationDirectory: Int32, name: String, newCreationDate: Date?) throws -> (identity: FileIdentity, status: stat) {
        let source = try posix.open(sourceDirectory, sourceName, flags: O_RDONLY | O_NOFOLLOW, call: .openSource)
        try posix.clone(source.fd, into: destinationDirectory, name)
        guard let info = try posix.status(destinationDirectory, name) else { throw EngineIOError.posix(ENOENT, call: .clone, path: name) }
        if let newCreationDate {
            try withUnlocked(destinationDirectory, name, info) { descriptor in
                try posix.setCreationDate(descriptor, newCreationDate.timespecValue, path: name)
            }
        }
        return (info.identity, info)
    }

    /// Runs `body` with a descriptor of `name` whose locked flag is cleared for the duration.
    func withUnlocked(_ directory: Int32, _ name: String, _ info: stat, _ body: (Int32) throws -> Void) throws {
        let descriptor = try posix.open(directory, name, flags: O_RDONLY | O_NOFOLLOW, call: .writeMetadata)
        let locked = info.isUserImmutable
        if locked { try posix.setFlags(descriptor.fd, info.st_flags & ~UInt32(UF_IMMUTABLE), path: name) }
        defer { if locked { _ = fchflags(descriptor.fd, info.st_flags) } }
        try body(descriptor.fd)
    }

    // MARK: Links (OPS-056)

    /// Copies a symbolic link as a link (same target string) into a temp.
    func copySymbolicLinkToTemp(sourceDirectory: Int32, name: String, destinationDirectory: Int32, destinationFolder: String) throws -> (tempName: String, identity: FileIdentity) {
        let target = try posix.linkTarget(sourceDirectory, name)
        let tempName = runtime.temporaryNames.next()
        try posix.makeSymbolicLink(destinationDirectory, tempName, target: target)
        guard let info = try posix.status(destinationDirectory, tempName) else { throw EngineIOError.posix(ENOENT, call: .create, path: tempName) }
        var begin = JournalEntry(.begin)
        begin.folder = destinationFolder
        begin.tempName = tempName
        begin.devIno = info.identity
        runtime.journal?.append(begin)
        return (tempName, info.identity)
    }

    // MARK: Folders (OPS-053: metadata after the contents)

    /// Applies a source folder's metadata to a copied folder after its contents: security and
    /// extended attributes, then times and the creation date, the locked flag last.
    ///
    /// `includesACL` is false for a package root that is still a temp: its ACL follows after
    /// publishing (an ACL that denies deleting would block the rename).
    func finishFolder(source: Int32, sourceStatus: stat, destination: Int32, extendedAttributes: Bool, newCreationDate: Date?, path: String,
                      includesACL: Bool = true) throws {
        try copyMetadata(from: source, to: destination, extendedAttributes: extendedAttributes, includesACL: includesACL, path: path)
        if extendedAttributes { copyQuarantineVerbatim(from: source, to: destination) }
        let flags = sourceStatus.st_flags & Self.userSettableFlags
        if flags & UInt32(UF_IMMUTABLE) != 0 { _ = fchflags(destination, flags & ~UInt32(UF_IMMUTABLE)) }
        clearBusyMarker(destination)
        try posix.setTimes(destination, access: sourceStatus.st_atimespec, modification: sourceStatus.st_mtimespec, path: path)
        try posix.setCreationDate(destination, newCreationDate?.timespecValue ?? sourceStatus.st_birthtimespec, path: path)
        try posix.setFlags(destination, flags, path: path)
    }

    /// Sets Finder's "object is busy" flag on a top-level folder that is being filled
    /// (OPS-G013).
    func setBusyMarker(_ folder: Int32) {
        var info = [UInt8](repeating: 0, count: 32)
        let size = fgetxattr(folder, "com.apple.FinderInfo", &info, 32, 0, 0)
        if size != 32 { info = [UInt8](repeating: 0, count: 32) }
        let flags = (UInt16(info[24]) << 8 | UInt16(info[25])) | FinderInfoFlags.objectIsBusy
        info[24] = UInt8(flags >> 8)
        info[25] = UInt8(flags & 0xFF)
        _ = fsetxattr(folder, "com.apple.FinderInfo", info, 32, 0, 0)
    }

    /// Clears the busy flag again (keeping the rest of the Finder info).
    func clearBusyMarker(_ folder: Int32) {
        var info = [UInt8](repeating: 0, count: 32)
        guard fgetxattr(folder, "com.apple.FinderInfo", &info, 32, 0, 0) == 32 else { return }
        let flags = (UInt16(info[24]) << 8 | UInt16(info[25])) & ~FinderInfoFlags.objectIsBusy
        info[24] = UInt8(flags >> 8)
        info[25] = UInt8(flags & 0xFF)
        if info.allSatisfy({ $0 == 0 }) {
            _ = fremovexattr(folder, "com.apple.FinderInfo", 0)
        } else {
            _ = fsetxattr(folder, "com.apple.FinderInfo", info, 32, 0, 0)
        }
    }
}
