import Darwin
import ExplorerCore
import Foundation

/// Creates an archive from items (`ArchiveWriter`, DEV-086, DEV-087, DEV-088, DEV-091, DEV-093):
/// Compress to ZIP / 7z / TAR and Create Archive with options.
///
/// - ZIP is written by MacExplorer's own writer (system zlib, CommonCrypto, D-53): UTF-8 names,
///   extended timestamps, Unix modes, symbolic links as links, ZIP64, AES-256 or ZipCrypto
///   passwords (never a process argument), AppleDouble `__MACOSX/` entries when macOS metadata
///   is included. It pauses and cancels between 1 MiB chunks.
/// - 7z and tar use `/usr/bin/tar` (bsdtar) through `ProcessRunning` with an explicit entry list.
///
/// The archive is written under a hidden temporary name in the destination folder and published
/// under the first free name ("Report.zip", "Report (2).zip") without replacing anything
/// (OPS-G005). Empty folders and hidden files are included; `.DS_Store` is excluded by default;
/// unreadable items ask Try Again / Skip / Cancel. Undo moves the new archive to the Trash.
public struct CompressJob: OperationJob {
    /// The items to archive.
    public let items: [URL]
    /// The folder that receives the archive.
    public let destinationFolder: URL
    /// The archive's name without extension (the clicked item's name, DEV-086).
    public let baseName: String
    public let options: ArchiveCreationOptions
    /// The duplicate naming style (`files.copyNaming`) for "Name (2).zip".
    public let namingStyle: NameGenerator.Style
    private let processRunner: any ProcessRunning
    private let tools: ArchiveToolLocator
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - items: the selection (at least one item).
    ///   - clickedItem: the clicked (focused) item that names the archive; defaults to the first item.
    ///   - destinationFolder: defaults to the folder of the clicked item.
    public init(
        items: [URL],
        clickedItem: URL? = nil,
        destinationFolder: URL? = nil,
        baseName: String? = nil,
        options: ArchiveCreationOptions,
        namingStyle: NameGenerator.Style = .windows,
        processRunner: any ProcessRunning = ProcessRunner(),
        tools: ArchiveToolLocator = ArchiveToolLocator(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.items = items
        let clicked = clickedItem ?? items.first ?? URL(fileURLWithPath: "/")
        self.destinationFolder = destinationFolder ?? clicked.deletingLastPathComponent()
        self.baseName = baseName ?? Self.archiveBaseName(for: clicked)
        self.options = options
        self.namingStyle = namingStyle
        self.processRunner = processRunner
        self.tools = tools
        self.now = now
    }

    /// The archive base name of an item: files lose their last extension ("Report.pdf" →
    /// "Report"), folders and packages keep their whole name ("v1.2" → "v1.2").
    public static func archiveBaseName(for item: URL) -> String {
        let name = FileNameCodec.displayName(of: item)
        let isDirectory = (try? WriterPOSIX.linkStatus(item)).map(WriterPOSIX.isDirectory) ?? item.hasDirectoryPath
        return NameGenerator.split(name, isFolder: isDirectory).base
    }

    /// The name the archive gets when nothing is in the way ("Report.zip").
    public var proposedArchiveName: String { baseName + "." + options.fileExtension }

    public var kind: FileOperationKind { .compress }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .compress, phase: .discovering, sourceName: items.first.map(FileNameCodec.displayName(of:)),
                          destinationName: proposedArchiveName, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { items + [destinationFolder] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        do {
            try options.validate(tools: tools)
        } catch {
            progress.setPhase(.failed)
            throw error
        }
        let io = WriterIOQueue(label: "compress")
        let names = WriterTemporaryNames(jobID: context.jobID)
        let temporary = names.url(in: destinationFolder)
        var failures: [OperationFailure] = []
        var skipped: [URL] = []

        // Discovery (OPS-046).
        let discovery = await discover(io: io, context: context, excluding: temporary, failures: &failures, skipped: &skipped)
        guard let entries = discovery else {
            progress.finish(cancelled: true)
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
        progress.setTotals(items: entries.count, bytes: entries.reduce(0) { $0 + $1.size })

        // Writing.
        let written: Bool
        do {
            if options.format == .zip {
                written = try await writeZip(entries, to: temporary, io: io, names: names, context: context, progress: progress,
                                             failures: &failures, skipped: &skipped)
            } else {
                written = try await writeWithBsdtar(entries, to: temporary, io: io, names: names, context: context, progress: progress,
                                                    failures: &failures, skipped: &skipped)
            }
        } catch {
            WriterPOSIX.removeTree(temporary)
            progress.setPhase(.failed)
            throw error
        }
        guard written else {
            WriterPOSIX.removeTree(temporary)
            progress.finish(cancelled: true)
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }

        // Publishing (OPS-G005).
        let folder = destinationFolder
        let base = baseName
        let pathExtension = options.fileExtension
        let style = namingStyle
        let published = try await WriterRecovery.perform(context: context, item: folder) {
            try await io.run {
                try WriterPublishing.publishExclusively(
                    temporary, in: folder, candidates: WriterPublishing.numberedCandidates(base: base, pathExtension: pathExtension, style: style)
                )
            }
        }
        switch published {
        case .done(let archive):
            progress.finish(cancelled: false)
            let undo = UndoRecord(kind: .compress, items: [UndoRecord.Item(before: .absent, after: .path(WriterItemState.capture(archive)))], date: now())
            return OperationOutcome(createdItems: [archive], skippedItems: skipped, failures: failures, undo: undo)
        case .skipped(let failure):
            WriterPOSIX.removeTree(temporary)
            progress.finish(cancelled: false)
            return OperationOutcome(skippedItems: skipped, failures: failures + [failure])
        case .cancelled:
            WriterPOSIX.removeTree(temporary)
            progress.finish(cancelled: true)
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
    }

    // MARK: Discovery

    /// Walks the items; `nil` when the user cancelled.
    private func discover(
        io: WriterIOQueue, context: any OperationContext, excluding temporary: URL,
        failures: inout [OperationFailure], skipped: inout [URL]
    ) async -> [ArchiveSourceEntry]? {
        let walker = ArchiveSourceWalker(
            options: .init(excludesDSStore: options.excludesDSStore, followsSymbolicLinks: !options.retainsSymbolicLinks,
                           excludedPaths: [temporary.path]),
            io: io
        )
        var entries: [ArchiveSourceEntry] = []
        var localFailures: [OperationFailure] = []
        var localSkipped: [URL] = []
        let rootNames = ArchiveSourceWalker.rootNames(for: items)
        do {
            for (item, rootName) in zip(items, rootNames) {
                try await context.checkpoint()
                try await walker.walk(item, rootName: rootName) { entry in
                    entries.append(entry)
                } failure: { url, error in
                    let (decision, failure) = await WriterRecovery.decide(error, item: url, context: context)
                    switch decision {
                    case .retry: return .retry
                    case .skip:
                        localFailures.append(failure)
                        localSkipped.append(url)
                        return .skip
                    case .cancel: throw CancellationError()
                    }
                }
            }
        } catch {
            failures += localFailures
            skipped += localSkipped
            return nil
        }
        failures += localFailures
        skipped += localSkipped
        return entries
    }

    // MARK: ZIP

    /// Writes the ZIP; `false` when the user cancelled.
    private func writeZip(
        _ entries: [ArchiveSourceEntry], to temporary: URL, io: WriterIOQueue, names: WriterTemporaryNames,
        context: any OperationContext, progress: WriterProgress, failures: inout [OperationFailure], skipped: inout [URL]
    ) async throws -> Bool {
        let options = options
        let builder: ZipArchiveBuilder
        do {
            builder = try await io.run { try ZipArchiveBuilder(creating: temporary, options: options, names: names) }
        } catch {
            throw ArchiveFailureText.error(error, archive: temporary, entry: nil)
        }
        WriterPublishing.hide(temporary)
        do {
            for entry in entries {
                try await context.checkpoint()
                let name = FileNameCodec.display(fromPOSIX: entry.url.lastPathComponent)
                progress.advance(current: name)
                var zip64 = false
                entryLoop: while true {
                    var copied: Int64 = 0
                    do {
                        switch entry.kind {
                        case .directory:
                            try await io.run { try builder.addDirectory(entry) }
                        case .symbolicLink(let target):
                            try await io.run { try builder.addSymbolicLink(entry, target: target) }
                        case .file:
                            let reserveZip64 = zip64
                            try await io.run { try builder.beginFile(entry, zip64: reserveZip64) }
                            while true {
                                try await context.checkpoint()
                                let count = try await io.run { try builder.copyChunk(url: entry.url) }
                                if count == 0 { break }
                                copied += Int64(count)
                                progress.advance(bytes: Int64(count))
                            }
                            try await io.run { try builder.finishFile() }
                        }
                        if options.includesMacMetadata {
                            try await io.run { try builder.addMetadata(for: entry) }
                        }
                        progress.advance(items: 1)
                        break entryLoop
                    } catch is ZipNeedsZip64Error {
                        try await io.run { try builder.abandonEntry() }
                        progress.advance(bytes: -copied)
                        zip64 = true
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        try? await io.run { try builder.abandonEntry() }
                        progress.advance(bytes: -copied)
                        let (decision, failure) = await WriterRecovery.decide(ExplorerError(error, url: entry.url), item: entry.url, context: context)
                        switch decision {
                        case .retry:
                            continue entryLoop
                        case .skip:
                            failures.append(failure)
                            skipped.append(entry.url)
                            progress.advance(items: 1, bytes: entry.size)
                            break entryLoop
                        case .cancel:
                            throw CancellationError()
                        }
                    }
                }
            }
            progress.setPhase(.running)
            while true {
                do {
                    try await io.run { try builder.finish() }
                    return true
                } catch {
                    let (decision, failure) = await WriterRecovery.decide(ArchiveFailureText.error(error, archive: temporary, entry: nil),
                                                                          item: destinationFolder, context: context)
                    if decision == .retry { continue }
                    failures.append(failure)
                    await discard(builder, io: io)
                    return false
                }
            }
        } catch {
            await discard(builder, io: io)
            if error is CancellationError || ExplorerError(error).kind == .cancelled { return false }
            throw error
        }
    }

    private func discard(_ builder: ZipArchiveBuilder, io: WriterIOQueue) async {
        _ = try? await io.run { builder.discard() }
    }

    // MARK: 7z and tar

    /// Writes the archive with bsdtar; `false` when the user cancelled or skipped the archive.
    private func writeWithBsdtar(
        _ entries: [ArchiveSourceEntry], to temporary: URL, io: WriterIOQueue, names: WriterTemporaryNames,
        context: any OperationContext, progress: WriterProgress, failures: inout [OperationFailure], skipped: inout [URL]
    ) async throws -> Bool {
        let staging = names.url(in: destinationFolder)
        defer { WriterPOSIX.removeTree(staging) }
        let listed = try await stagedEntries(entries, staging: staging, io: io, context: context, failures: &failures, skipped: &skipped)
        guard let listed else { return false }
        let sizes = Dictionary(entries.map { ($0.archivePath, $0.size) }, uniquingKeysWith: { first, _ in first })
        let listFile = names.url(in: destinationFolder)
        defer { unlink(listFile.path) }
        var list: TarArchiveBuilder.EntryList
        var remaining = listed
        while true {
            do {
                list = try TarArchiveBuilder.entryList(remaining)
                break
            } catch {
                // A name with a line break cannot be listed together with several base folders.
                guard let name = error.itemName, let index = remaining.firstIndex(where: { $0.archivePath == name }) else { throw error }
                let url = remaining[index].baseFolder.appending(path: name)
                failures.append(WriterRecovery.makeFailure(ExplorerError(.invalidName, url: url), item: url, canElevate: false))
                skipped.append(url)
                remaining.remove(at: index)
            }
        }
        let listData = list.data
        try await io.run { try WriterPOSIX.writeNewFile(listFile, data: listData, mode: 0o600) }
        let arguments = try TarArchiveBuilder.arguments(options: options, tools: tools, archive: temporary, list: list, listFile: listFile)
        let request = ProcessRequest(executable: URL(fileURLWithPath: ArchiveToolLocator.bsdtarPath), arguments: arguments,
                                     currentDirectory: destinationFolder, timeout: nil)
        while true {
            try await context.checkpoint()
            progress.set(items: 0, bytes: 0, current: nil)
            var standardError = Data()
            var pending = Data()
            var status: Int32 = 0
            var signalled = false
            var completedItems = 0
            var completedBytes: Int64 = 0
            do {
                for try await output in processRunner.stream(request) {
                    switch output {
                    case .standardOutput:
                        break
                    case .standardError(let data):
                        pending.append(data)
                        while let newline = pending.firstIndex(of: 0x0A) {
                            let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                            pending.removeSubrange(pending.startIndex...newline)
                            if let path = TarArchiveBuilder.addedPath(inVerboseLine: Substring(line)) {
                                completedItems += 1
                                completedBytes += sizes[path] ?? 0
                                progress.set(items: completedItems, bytes: completedBytes,
                                             current: path.split(separator: "/").last.map(String.init))
                            } else {
                                standardError.append(Data((line + "\n").utf8))
                            }
                        }
                        // The pause of a tool-based job takes effect between output lines.
                        try await context.checkpoint()
                    case .exited(let exitStatus, let bySignal):
                        status = exitStatus
                        signalled = bySignal
                    }
                }
            } catch {
                WriterPOSIX.removeTree(temporary)
                if error is CancellationError || ExplorerError(error).kind == .cancelled { return false }
                throw error
            }
            if Task.isCancelled {
                WriterPOSIX.removeTree(temporary)
                return false
            }
            if status == 0, !signalled {
                WriterPublishing.hide(temporary)
                return true
            }
            WriterPOSIX.removeTree(temporary)
            let error = TarArchiveBuilder.error(exitStatus: status, standardError: String(decoding: standardError, as: UTF8.self), archive: temporary)
            let (decision, failure) = await WriterRecovery.decide(error, item: destinationFolder, context: context)
            switch decision {
            case .retry: continue
            case .skip, .cancel:
                failures.append(failure)
                return false
            }
        }
    }

    /// The list entries; entries that bsdtar would store as hard links (when hard links are not
    /// retained) and renamed root items are cloned into `staging` first. `nil` when cancelled.
    private func stagedEntries(
        _ entries: [ArchiveSourceEntry], staging: URL, io: WriterIOQueue, context: any OperationContext,
        failures: inout [OperationFailure], skipped: inout [URL]
    ) async throws -> [TarArchiveBuilder.ListedEntry]? {
        let breaksHardLinks = !options.retainsHardLinks && options.format.isTar
        var seenIdentities = Set<ArchiveSourceEntry.HardLinkIdentity>()
        var listed: [TarArchiveBuilder.ListedEntry] = []
        // Archive paths are unique, so one staging folder holds every cloned entry.
        for entry in entries {
            let rootName = String(entry.archivePath.split(separator: "/").first ?? "")
            let rootURL = entry.baseFolder.appending(component: rootName) // posix-name: archive path component
            let isRenamedRoot = !WriterPOSIX.exists(rootURL) || !Self.isSameItem(rootURL, entry.url, archivePath: entry.archivePath)
            var needsClone = isRenamedRoot
            if breaksHardLinks, let identity = entry.hardLinkIdentity {
                if seenIdentities.contains(identity) { needsClone = true } else { seenIdentities.insert(identity) }
            }
            guard needsClone else {
                listed.append(.init(baseFolder: entry.baseFolder, archivePath: entry.archivePath))
                continue
            }
            let base = staging
            let target = base.appending(path: entry.archivePath)
            while true {
                do {
                    try await io.run {
                        try WriterPOSIX.makeDirectories(target.deletingLastPathComponent())
                        try Self.cloneEntry(entry, to: target)
                    }
                    listed.append(.init(baseFolder: base, archivePath: entry.archivePath))
                    break
                } catch {
                    let (decision, failure) = await WriterRecovery.decide(ExplorerError(error, url: entry.url), item: entry.url, context: context)
                    if decision == .retry { continue }
                    if decision == .cancel { return nil }
                    failures.append(failure)
                    skipped.append(entry.url)
                    break
                }
            }
        }
        return listed
    }

    /// Whether `entry.url` lies at `archivePath` below its base folder (its root was not renamed).
    private static func isSameItem(_ rootURL: URL, _ url: URL, archivePath: String) -> Bool {
        url.path == rootURL.deletingLastPathComponent().appending(path: archivePath).path
    }

    /// Copies one entry (not its children) into the staging folder: files are cloned, folders
    /// created, links recreated; metadata travels with `COPYFILE_ALL`.
    private static func cloneEntry(_ entry: ArchiveSourceEntry, to target: URL) throws {
        switch entry.kind {
        case .directory:
            _ = try WriterPOSIX.makeDirectory(target)
            _ = copyfile(entry.url.path, target.path, nil, copyfile_flags_t(COPYFILE_METADATA))
        case .symbolicLink(let destination):
            guard symlink(destination, target.path) == 0 else { throw ExplorerError.posix(errno, url: target) }
        case .file:
            guard copyfile(entry.url.path, target.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_EXCL)) == 0 else {
                throw ExplorerError.posix(errno, url: entry.url)
            }
        }
    }
}
