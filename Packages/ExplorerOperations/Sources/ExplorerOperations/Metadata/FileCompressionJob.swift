import Darwin
import ExplorerCore
import Foundation

/// "Compress contents to save disk space" (DEV-166, PANE-116): transparent APFS/HFS+ file
/// compression.
///
/// Compressing archives the file with `ditto -c` into a hidden staging folder next to it and
/// extracts it again with `ditto -x --hfsCompression` (a plain `ditto --hfsCompression` copy
/// clones on APFS and stays uncompressed); the result is verified (`UF_COMPRESSED`, same size,
/// same bytes) and atomically replaces the original, keeping its metadata. Files that the system
/// does not compress (already compressed data) stay as they are. Decompressing writes a plain
/// copy of the contents and replaces the original the same way. Folders apply to the files
/// inside. Volumes without compression support refuse with `unsupported`.
public struct FileCompressionJob: OperationJob {
    public let targets: [URL]
    /// `true` compresses, `false` decompresses.
    public let compress: Bool
    private let processRunner: any ProcessRunning
    private let now: @Sendable () -> Date

    public init(targets: [URL], compress: Bool, processRunner: any ProcessRunning = ProcessRunner(), now: @escaping @Sendable () -> Date = Date.init) {
        self.targets = targets
        self.compress = compress
        self.processRunner = processRunner
        self.now = now
    }

    /// Whether the volume of `url` supports file-system compression (`volumeSupportsCompressionKey`).
    public static func isSupported(on url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeSupportsCompressionKey]).volumeSupportsCompression) == true
    }

    /// Whether a file is stored compressed (`UF_COMPRESSED`).
    public static func isCompressed(_ url: URL) -> Bool {
        ((try? WriterPOSIX.linkStatus(url).st_flags) ?? 0) & UInt32(UF_COMPRESSED) != 0
    }

    /// "Files are decompressed when an app rewrites them." (PANE-116).
    public static var rewriteNote: String { loc("attributes.compress.note") }

    public var kind: FileOperationKind { .setAttributes }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .setAttributes, phase: .discovering, sourceName: targets.first.map(FileNameCodec.displayName(of:)), startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { targets }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "compression")
        let names = WriterTemporaryNames(jobID: context.jobID)
        let targets = targets
        let files = try await io.run { () -> [(URL, Int64)] in
            var files: [(URL, Int64)] = []
            for target in targets {
                guard let info = try? WriterPOSIX.linkStatus(target) else { continue }
                if WriterPOSIX.isRegularFile(info) {
                    files.append((target, Int64(info.st_size)))
                } else if WriterPOSIX.isDirectory(info) {
                    for item in AttributeJob.enclosedItems(of: target) {
                        if let child = try? WriterPOSIX.linkStatus(item), WriterPOSIX.isRegularFile(child) { files.append((item, Int64(child.st_size))) }
                    }
                }
            }
            return files
        }
        progress.setTotals(items: files.count, bytes: files.reduce(0) { $0 + $1.1 })
        var affected: [URL] = []
        var failures: [OperationFailure] = []
        var skipped: [URL] = []
        for (file, size) in files {
            do {
                try await context.checkpoint()
            } catch {
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: true)
            }
            progress.advance(current: FileNameCodec.displayName(of: file))
            if Self.isCompressed(file) == compress {
                progress.advance(items: 1, bytes: size)
                continue
            }
            let result = try await WriterRecovery.perform(context: context, item: file) {
                try await convert(file, io: io, names: names)
            }
            switch result {
            case .done(let changed): if changed { affected.append(file) }
            case .skipped(let failure):
                failures.append(failure)
                skipped.append(file)
            case .cancelled:
                progress.finish(cancelled: true)
                return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, wasCancelled: true)
            }
            progress.advance(items: 1, bytes: size)
        }
        progress.finish(cancelled: false)
        var undo: UndoRecord?
        if !affected.isEmpty {
            undo = UndoRecord(action: .changeAttributes, kind: .setAttributes, items: affected.map { url in
                UndoRecord.Item(before: .path(WriterItemState.capture(url)), after: .path(WriterItemState.capture(url)),
                                metadataBefore: [FileCompressionJob.undoKey: .bool(!compress)], metadataAfter: [FileCompressionJob.undoKey: .bool(compress)])
            }, date: now())
        }
        return OperationOutcome(affectedItems: affected, skippedItems: skipped, failures: failures, undo: undo)
    }

    /// The undo value key of the compressed state.
    public static let undoKey = "attributes.compressed"

    private func convert(_ file: URL, io: WriterIOQueue, names: WriterTemporaryNames) async throws -> Bool {
        guard Self.isSupported(on: file) else { throw ExplorerError(.unsupported, url: file) }
        let folder = file.deletingLastPathComponent()
        let staging = names.url(in: folder)
        let temporary = names.url(in: folder)
        defer {
            WriterPOSIX.removeTree(staging)
            WriterPOSIX.removeTree(temporary)
        }
        if compress {
            try await io.run {
                _ = try WriterPOSIX.makeDirectory(staging, mode: 0o700)
                WriterPublishing.hide(staging)
            }
            let archive = staging.appending(component: "contents.cpio")
            let extracted = staging.appending(component: "out", directoryHint: .isDirectory)
            try await runDitto(["-c", file.path, archive.path], for: file)
            try await runDitto(["-x", "--hfsCompression", archive.path, extracted.path], for: file)
            let result = extracted.appending(component: file.lastPathComponent) // posix-name: POSIX name
            let compressed = try await io.runCancellable { flag in
                guard Self.isCompressed(result) else { return false }
                try Self.verifySameContents(file, result, flag: flag)
                guard try WriterPOSIX.renameExclusive(result, to: temporary) else { throw ExplorerError(.alreadyExists, url: temporary) }
                return true
            }
            // Data the system does not compress (for example JPEG) stays as it is.
            guard compressed else { return false }
        } else {
            try await io.runCancellable { flag in
                // Reading a compressed file returns its decompressed contents; no clone.
                guard copyfile(file.path, temporary.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0 else {
                    throw ExplorerError.posix(errno, url: file)
                }
                try Self.verifySameContents(file, temporary, flag: flag)
            }
        }
        let compress = compress
        try await io.run {
            try WriterPublishing.replace(file, with: temporary)
            guard Self.isCompressed(file) == compress else {
                throw ExplorerError(.writeFailed, url: file, underlyingDescription: "compression state not applied")
            }
        }
        return true
    }

    private func runDitto(_ arguments: [String], for file: URL) async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/ditto"), arguments: arguments, timeout: nil)
        let result = try await processRunner.run(request)
        if Task.isCancelled { throw CancellationError() }
        guard result.succeeded else {
            throw ExplorerError(.processFailed(exitStatus: result.exitStatus), url: file, itemName: "ditto", underlyingDescription: result.standardErrorText)
        }
    }

    /// Compares two files byte by byte in 1 MiB chunks.
    static func verifySameContents(_ lhs: URL, _ rhs: URL, flag: WriterCancellationFlag) throws {
        guard let left = FileHandle(forReadingAtPath: lhs.path), let right = FileHandle(forReadingAtPath: rhs.path) else {
            throw ExplorerError(.readFailed, url: lhs)
        }
        defer {
            try? left.close()
            try? right.close()
        }
        while true {
            try flag.check()
            let a = try left.read(upToCount: 1 << 20) ?? Data()
            let b = try right.read(upToCount: 1 << 20) ?? Data()
            guard a == b else { throw ExplorerError(.writeFailed, url: lhs, underlyingDescription: "contents differ after conversion") }
            if a.isEmpty { return }
        }
    }
}
