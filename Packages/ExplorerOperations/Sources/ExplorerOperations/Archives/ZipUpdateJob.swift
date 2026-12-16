import Darwin
import ExplorerCore
import Foundation

/// Changes a ZIP that is browsed as a folder (DEV-082): add items (drop or paste), delete entries
/// (permanently, after the confirmation), rename an entry and create a folder entry.
///
/// The archive is rewritten into a hidden temporary file next to it: kept entries are copied with
/// their compressed bytes unchanged (local header, data, descriptor), renamed entries get new
/// headers, new entries are deflated at level 6, and the central directory is written anew; then
/// `FileManager.replaceItemAt` swaps the files atomically (extended attributes, quarantine and
/// the creation date of the archive are kept). In an encrypted archive new entries use the
/// archive's password (asked through the recovery flow, see ``ArchivePasswordStore``). Conflicts
/// inside the archive use the conflict dialog (OPS-059). Add and New Folder are undoable (the
/// added entries are removed); deletion is permanent.
public struct ZipUpdateJob: OperationJob {
    /// One change of the archive.
    public enum Change: Hashable, Sendable {
        /// Adds items into `innerFolder` ("" = the archive root).
        case add(items: [URL], innerFolder: String)
        /// Deletes entries; folders with their contents.
        case delete(entries: [String])
        /// Renames an entry (a folder moves its contents along).
        case rename(entry: String, newName: String)
        /// Creates a folder entry in `innerFolder`: `name`, or "New folder" with the unique-name rule.
        case newFolder(innerFolder: String, name: String?)
    }

    /// The undo value key: the entries an undo removes again (Add, New Folder).
    public static let removeEntriesUndoKey = "archive.removeEntries"

    public let archive: URL
    public let change: Change
    public let namingStyle: NameGenerator.Style
    /// The Deflate level of new entries (DEV-082: 6).
    public let level: Int
    private let passwords: ArchivePasswordStore
    private let now: @Sendable () -> Date

    public init(
        archive: URL, change: Change, namingStyle: NameGenerator.Style = .windows, level: Int = 6,
        passwords: ArchivePasswordStore, now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.archive = archive
        self.change = change
        self.namingStyle = namingStyle
        self.level = level
        self.passwords = passwords
        self.now = now
    }

    public var kind: FileOperationKind {
        switch change {
        case .add, .newFolder: .addToArchive
        case .delete: .deletePermanently
        case .rename: .rename
        }
    }

    public var initialProgress: OperationProgress {
        var itemCount = 1
        if case .add(let items, _) = change { itemCount = items.count }
        if case .delete(let entries) = change { itemCount = entries.count }
        return OperationProgress(kind: kind, phase: .discovering, sourceName: nil, destinationName: FileNameCodec.displayName(of: archive),
                                 totalItems: itemCount, startedAt: now())
    }

    /// "Updating “Archive.zip”…" (DEV-082).
    public var statusText: String { loc("archive.update.status \(FileNameCodec.displayName(of: archive))") }

    /// The delete confirmation: "Are you sure you want to permanently delete “X” from the archive?"
    public static func deleteConfirmation(entryName: String) -> String {
        loc("archive.delete.confirm \(entryName)")
    }

    /// The delete confirmation for several entries.
    public static func deleteConfirmation(count: Int) -> String {
        loc("archive.delete.confirmMany \(count)")
    }

    public var involvedVolumeURLs: [URL] {
        if case .add(let items, _) = change { return items + [archive] }
        return [archive]
    }

    // MARK: Run

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let session = ZipUpdateSession(job: self, context: context, progress: progress, passwords: passwords)
        do {
            let outcome = try await session.run()
            progress.finish(cancelled: outcome.wasCancelled)
            return outcome
        } catch {
            progress.setPhase(.failed)
            throw error
        }
    }
}

/// The state of one running ``ZipUpdateJob``.
final class ZipUpdateSession {
    /// One entry of the new archive.
    private enum Planned {
        /// An existing entry copied with its stored bytes, under its old or a new path.
        case existing(ZipFormat.CentralDirectoryEntry, newPath: String?)
        /// A new entry from an item on disk.
        case added(ArchiveSourceEntry)
        /// A new folder entry.
        case folder(path: String)
    }

    private let job: ZipUpdateJob
    private let context: any OperationContext
    private let progress: WriterProgress
    private let passwords: ArchivePasswordStore
    private let io = WriterIOQueue(label: "zipUpdate")
    private let names: WriterTemporaryNames
    private var failures: [OperationFailure] = []
    private var skipped: [URL] = []
    private var addedPaths: [String] = []

    init(job: ZipUpdateJob, context: any OperationContext, progress: WriterProgress, passwords: ArchivePasswordStore) {
        self.job = job
        self.context = context
        self.progress = progress
        self.passwords = passwords
        names = WriterTemporaryNames(jobID: context.jobID)
    }

    private var archive: URL { job.archive }

    func run() async throws -> OperationOutcome {
        let archive = archive
        let file: ZipArchiveFile
        do {
            file = try await io.run { try ZipArchiveFile(url: archive) }
        } catch {
            throw ArchiveFailureText.error(error, archive: archive, entry: nil)
        }
        var plan: [Planned] = file.entries.map { .existing($0, newPath: nil) }
        switch job.change {
        case .delete(let entries):
            let targets = entries.map(Self.normalized)
            plan.removeAll { item in
                guard case .existing(let entry, _) = item else { return false }
                let path = Self.path(of: entry)
                return targets.contains { path == $0 || path.hasPrefix($0 + "/") }
            }
        case .rename(let entry, let newName):
            plan = try rename(Self.normalized(entry), to: newName, in: plan, file: file)
        case .newFolder(let innerFolder, let name):
            let folder = Self.normalized(innerFolder)
            let existing = Self.paths(in: plan)
            let base = name ?? NameGenerator.newFolderBaseName
            let generator = NameGenerator(style: job.namingStyle)
            var chosen = base
            for candidate in generator.candidates(for: base, isFolder: true, strategy: .numbered).prefix(10_000) {
                let path = Self.join(folder, FileNameCodec.posix(fromDisplay: candidate))
                if !existing.contains(path.lowercased()) {
                    chosen = path
                    break
                }
            }
            plan.append(.folder(path: chosen))
            addedPaths.append(chosen)
        case .add(let items, let innerFolder):
            guard let added = try await add(items, into: Self.normalized(innerFolder), plan: plan) else {
                return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
            }
            plan = added
        }
        let totalBytes = plan.reduce(Int64(0)) { total, item in
            switch item {
            case .existing(let entry, _): total + Int64(clamping: entry.compressedSize)
            case .added(let entry): total + entry.size
            case .folder: total
            }
        }
        progress.setTotals(items: plan.count, bytes: totalBytes)
        guard let encryption = try await encryption(for: file) else {
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
        let temporary = names.url(in: archive.deletingLastPathComponent())
        do {
            try await write(plan, from: file, to: temporary, encryption: encryption)
        } catch {
            WriterPOSIX.removeTree(temporary)
            if error is CancellationError || ExplorerError(error).kind == .cancelled {
                return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
            }
            throw ArchiveFailureText.error(error, archive: archive, entry: nil)
        }
        do {
            try await context.checkpoint()
        } catch {
            WriterPOSIX.removeTree(temporary)
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
        let before = WriterItemState.capture(archive)
        let rememberPassword = passwords.hasRememberedPassword(for: archive)
        let replaced = try await WriterRecovery.perform(context: context, item: archive) {
            try await io.run { try WriterPublishing.replace(archive, with: temporary) }
        }
        switch replaced {
        case .done:
            // The rewritten archive has a new identity; a remembered password follows it.
            if let password = encryption.password { passwords.confirm(password, for: archive, remember: rememberPassword) }
            var undo: UndoRecord?
            if !addedPaths.isEmpty {
                let after = WriterItemState.capture(archive)
                let action: UndoRecord.Action = if case .newFolder = job.change { .newFolder } else { .addToArchive }
                undo = UndoRecord(action: action, kind: .addToArchive, items: [UndoRecord.Item(
                    before: .path(before), after: .path(after),
                    metadataBefore: [ZipUpdateJob.removeEntriesUndoKey: .array(addedPaths.map { .string($0) })]
                )], date: job.nowDate)
            }
            return OperationOutcome(affectedItems: [archive], skippedItems: skipped, failures: failures, undo: undo)
        case .skipped(let failure):
            WriterPOSIX.removeTree(temporary)
            return OperationOutcome(skippedItems: skipped + [archive], failures: failures + [failure])
        case .cancelled:
            WriterPOSIX.removeTree(temporary)
            return OperationOutcome(skippedItems: skipped, failures: failures, wasCancelled: true)
        }
    }

    // MARK: Paths

    static func normalized(_ path: String) -> String {
        path.split(separator: "/").map { String($0).precomposedStringWithCanonicalMapping }.joined(separator: "/")
    }

    static func path(of entry: ZipFormat.CentralDirectoryEntry) -> String {
        normalized(entry.name())
    }

    static func join(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : folder + "/" + name
    }

    /// Every path of the plan, lower-cased, with implied parent folders.
    private static func paths(in plan: [Planned]) -> Set<String> {
        var result = Set<String>()
        for item in plan {
            let path: String = switch item {
            case .existing(let entry, let newPath): newPath ?? Self.path(of: entry)
            case .added(let entry): entry.archivePath
            case .folder(let path): path
            }
            var components = path.lowercased().split(separator: "/").map(String.init)
            while !components.isEmpty {
                result.insert(components.joined(separator: "/"))
                components.removeLast()
            }
        }
        return result
    }

    // MARK: Rename

    private func rename(_ entryPath: String, to newName: String, in plan: [Planned], file: ZipArchiveFile) throws -> [Planned] {
        let posixName = FileNameCodec.posix(fromDisplay: newName)
        guard !posixName.isEmpty, !posixName.contains("/"), posixName != ".", posixName != ".." else {
            throw ExplorerError(.invalidName, itemName: newName)
        }
        let parent = entryPath.split(separator: "/").dropLast().joined(separator: "/")
        let newPath = Self.join(parent, posixName)
        guard newPath != entryPath else { return plan }
        let existing = Self.paths(in: plan)
        // A case-only rename is allowed; another item with the new name is not.
        if newPath.lowercased() != entryPath.lowercased(), existing.contains(newPath.lowercased()) {
            throw ExplorerError(.alreadyExists, url: archive, itemName: newName)
        }
        var found = false
        let renamed: [Planned] = plan.map { item in
            guard case .existing(let entry, _) = item else { return item }
            let path = Self.path(of: entry)
            if path == entryPath {
                found = true
                return .existing(entry, newPath: newPath)
            }
            if path.hasPrefix(entryPath + "/") {
                found = true
                return .existing(entry, newPath: newPath + path.dropFirst(entryPath.count))
            }
            return item
        }
        guard found else { throw ExplorerError(.notFound, url: archive, itemName: entryPath) }
        return renamed
    }

    // MARK: Add

    /// Plans the added items with conflict resolution; `nil` when cancelled.
    private func add(_ items: [URL], into folder: String, plan: [Planned]) async throws -> [Planned]? {
        var plan = plan
        let walker = ArchiveSourceWalker(options: .init(excludesDSStore: true, followsSymbolicLinks: false, excludedPaths: [archive.path]), io: io)
        let rootNames = ArchiveSourceWalker.rootNames(for: items)
        var skippedPrefixes: [String] = []
        var renamedPrefixes: [(String, String)] = []
        do {
            for (item, rootName) in zip(items, rootNames) {
                try await context.checkpoint()
                var discovered: [ArchiveSourceEntry] = []
                try await walker.walk(item, rootName: rootName) { entry in
                    discovered.append(entry)
                } failure: { url, error in
                    let (decision, failure) = await WriterRecovery.decide(error, item: url, context: self.context)
                    switch decision {
                    case .retry: return .retry
                    case .skip:
                        self.failures.append(failure)
                        self.skipped.append(url)
                        return .skip
                    case .cancel: throw CancellationError()
                    }
                }
                for var entry in discovered {
                    var path = Self.join(folder, entry.archivePath)
                    if skippedPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { continue }
                    for (old, new) in renamedPrefixes where path == old || path.hasPrefix(old + "/") {
                        path = new + path.dropFirst(old.count)
                    }
                    entry.archivePath = path
                    let existingIndex = plan.firstIndex { planned in
                        switch planned {
                        case .existing(let existing, let newPath): (newPath ?? Self.path(of: existing)).lowercased() == path.lowercased()
                        case .added(let added): added.archivePath.lowercased() == path.lowercased()
                        case .folder(let folderPath): folderPath.lowercased() == path.lowercased()
                        }
                    }
                    let impliedFolder = existingIndex == nil && Self.paths(in: plan).contains(path.lowercased())
                    guard existingIndex != nil || impliedFolder else {
                        plan.append(.added(entry))
                        addedPaths.append(path)
                        continue
                    }
                    let existingIsFolder: Bool = if let existingIndex {
                        switch plan[existingIndex] {
                        case .existing(let existing, _): existing.isDirectory
                        case .added(let added): added.isDirectory
                        case .folder: true
                        }
                    } else { true }
                    if entry.isDirectory, existingIsFolder {
                        // Folders merge (OPS-062); the conflict policy decides whether to ask.
                        let conflict = FileConflict(kind: .folderOntoFolder, source: entry.url, destination: archive.appending(path: path),
                                                    sourceName: FileNameCodec.display(fromPOSIX: entry.url.lastPathComponent))
                        switch try await context.resolve(conflict) {
                        case .merge, .replace: continue
                        case .skip:
                            skippedPrefixes.append(path)
                            skipped.append(entry.url)
                            continue
                        case .keepBoth:
                            let renamed = uniquePath(for: path, isFolder: true, plan: plan)
                            renamedPrefixes.append((path, renamed))
                            entry.archivePath = renamed
                            plan.append(.added(entry))
                            addedPaths.append(renamed)
                            continue
                        case .cancel: throw CancellationError()
                        }
                    }
                    let existingEntry: ZipFormat.CentralDirectoryEntry? = existingIndex.flatMap {
                        if case .existing(let existing, _) = plan[$0] { return existing }
                        return nil
                    }
                    let conflict = FileConflict(
                        kind: WriterConflicts.kind(incomingIsFolder: entry.isDirectory, existingIsFolder: existingIsFolder),
                        source: entry.url, destination: archive.appending(path: path),
                        sourceName: FileNameCodec.display(fromPOSIX: entry.url.lastPathComponent),
                        sourceSize: entry.isDirectory ? nil : entry.size, sourceDateModified: entry.modificationDate,
                        destinationSize: existingEntry.map { Int64(clamping: $0.uncompressedSize) },
                        destinationDateModified: existingEntry?.modificationDate(),
                        sourceIsFolder: entry.isDirectory, destinationIsFolder: existingIsFolder
                    )
                    switch try await context.resolve(conflict) {
                    case .replace:
                        let lower = path.lowercased()
                        plan.removeAll { planned in
                            let plannedPath: String = switch planned {
                            case .existing(let existing, let newPath): newPath ?? Self.path(of: existing)
                            case .added(let added): added.archivePath
                            case .folder(let folderPath): folderPath
                            }
                            return plannedPath.lowercased() == lower || plannedPath.lowercased().hasPrefix(lower + "/")
                        }
                        plan.append(.added(entry))
                        addedPaths.append(path)
                    case .skip, .merge:
                        if entry.isDirectory { skippedPrefixes.append(path) }
                        skipped.append(entry.url)
                    case .keepBoth:
                        let renamed = uniquePath(for: path, isFolder: entry.isDirectory, plan: plan)
                        if entry.isDirectory { renamedPrefixes.append((path, renamed)) }
                        entry.archivePath = renamed
                        plan.append(.added(entry))
                        addedPaths.append(renamed)
                    case .cancel:
                        throw CancellationError()
                    }
                }
            }
        } catch {
            if error is CancellationError || ExplorerError(error).kind == .cancelled { return nil }
            throw error
        }
        // Only the top-most added paths are needed to undo the addition.
        addedPaths = addedPaths.filter { path in !addedPaths.contains { $0 != path && path.hasPrefix($0 + "/") } }
        return plan
    }

    private func uniquePath(for path: String, isFolder: Bool, plan: [Planned]) -> String {
        let existing = Self.paths(in: plan)
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        let name = FileNameCodec.display(fromPOSIX: String(path.split(separator: "/").last ?? ""))
        for candidate in NameGenerator(style: job.namingStyle).candidates(for: name, isFolder: isFolder, strategy: .numbered).dropFirst().prefix(10_000) {
            let candidatePath = Self.join(parent, FileNameCodec.posix(fromDisplay: candidate))
            if !existing.contains(candidatePath.lowercased()) { return candidatePath }
        }
        return path
    }

    // MARK: Encryption

    private struct Encryption {
        var password: ArchivePassword?
        var method: ZipEncryptionMethod
    }

    /// The password and method of new entries: none for unencrypted archives, the archive's own
    /// otherwise (asked and verified against an existing entry). `nil` when the user cancelled.
    private func encryption(for file: ZipArchiveFile) async throws -> Encryption? {
        let hasNewData = job.change.addsEntries
        guard hasNewData, let sample = file.entries.first(where: { $0.isEncrypted && !$0.isDirectory }) else {
            return Encryption(password: nil, method: .aes256)
        }
        let method: ZipEncryptionMethod = sample.aes != nil ? .aes256 : .zipCrypto
        var password = passwords.password(for: archive)
        while true {
            if let candidate = password {
                let valid = try await io.run { try ZipPasswordVerifier.verify(candidate, entry: sample, in: file) }
                if valid { return Encryption(password: candidate, method: method) }
            }
            passwords.forget(archive)
            let error = ExplorerError(.archiveError(.wrongPassword), url: archive, itemName: FileNameCodec.displayName(of: archive))
            let (decision, failure) = await WriterRecovery.decide(error, item: archive, context: context)
            switch decision {
            case .retry:
                password = passwords.password(for: archive)
            case .skip, .cancel:
                failures.append(failure)
                return nil
            }
        }
    }

    // MARK: Writing

    private func write(_ plan: [Planned], from file: ZipArchiveFile, to temporary: URL, encryption: Encryption) async throws {
        let writer = try await io.run { try ZipStreamWriter(creating: temporary) }
        WriterPublishing.hide(temporary)
        let level = job.level
        do {
            for item in plan {
                try await context.checkpoint()
                switch item {
                case .existing(let entry, let newPath):
                    let rawName = newPath.map { ZipFormat.encodeName($0, isDirectory: entry.isDirectory) }
                    try await io.run { try writer.beginRawCopy(entry, from: file, newRawName: rawName) }
                    while true {
                        let copied = try await io.run { try writer.copyRawChunk() }
                        if copied == 0 { break }
                        progress.advance(bytes: Int64(copied))
                        try await context.checkpoint()
                    }
                    progress.advance(items: 1)
                case .folder(let path):
                    try await io.run {
                        try writer.begin(ZipEntrySpec(path: path, kind: .directory, modificationDate: Date(), permissions: 0o755))
                        try writer.finishEntry()
                    }
                    progress.advance(items: 1)
                case .added(let entry):
                    try await addNew(entry, to: writer, level: level, encryption: encryption)
                }
            }
            try await io.run { try writer.finish() }
        } catch {
            _ = try? await io.run { writer.discard() }
            throw error
        }
    }

    private func addNew(_ entry: ArchiveSourceEntry, to writer: ZipStreamWriter, level: Int, encryption: Encryption) async throws {
        var options = ArchiveCreationOptions(format: .zip, method: .deflate, level: level, password: encryption.password, encryption: encryption.method)
        options.retainsSymbolicLinks = true
        var zip64 = false
        while true {
            var copied: Int64 = 0
            let builder = ZipEntryAppender(writer: writer, options: options)
            do {
                switch entry.kind {
                case .directory:
                    try await io.run { try builder.addDirectory(entry) }
                case .symbolicLink(let target):
                    try await io.run { try builder.addSymbolicLink(entry, target: target) }
                case .file:
                    let reserve = zip64
                    try await io.run { try builder.beginFile(entry, zip64: reserve) }
                    while true {
                        try await context.checkpoint()
                        let count = try await io.run { try builder.copyChunk(url: entry.url) }
                        if count == 0 { break }
                        copied += Int64(count)
                        progress.advance(bytes: Int64(count))
                    }
                    try await io.run { try builder.finishFile() }
                }
                progress.advance(items: 1)
                return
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
                case .retry: continue
                case .skip:
                    failures.append(failure)
                    skipped.append(entry.url)
                    addedPaths.removeAll { $0 == entry.archivePath }
                    progress.advance(items: 1, bytes: entry.size)
                    return
                case .cancel: throw CancellationError()
                }
            }
        }
    }
}

private extension ZipUpdateJob.Change {
    var addsEntries: Bool {
        switch self {
        case .add, .newFolder: true
        case .delete, .rename: false
        }
    }
}

extension ZipUpdateJob {
    var nowDate: Date { now() }
}

/// Adds entries from disk to an open ``ZipStreamWriter`` (the update job's counterpart of
/// ``ZipArchiveBuilder``). Used only on the job's I/O queue.
final class ZipEntryAppender: @unchecked Sendable {
    private let writer: ZipStreamWriter
    private let options: ArchiveCreationOptions
    private var source: Int32 = -1
    private var buffer = [UInt8](repeating: 0, count: 1 << 20)

    init(writer: ZipStreamWriter, options: ArchiveCreationOptions) {
        self.writer = writer
        self.options = options
    }

    deinit {
        if source >= 0 { close(source) }
    }

    private func spec(_ entry: ArchiveSourceEntry, kind: ZipEntrySpec.Kind, expectedSize: UInt64) -> ZipEntrySpec {
        ZipEntrySpec(path: entry.archivePath, kind: kind, modificationDate: entry.modificationDate, accessDate: entry.accessDate,
                     creationDate: entry.creationDate, permissions: entry.permissions,
                     method: options.method == .deflate && options.effectiveLevel > 0 ? .deflated(level: options.effectiveLevel) : .stored,
                     expectedSize: expectedSize,
                     password: kind == .directory ? nil : options.password, encryption: options.encryption)
    }

    func addDirectory(_ entry: ArchiveSourceEntry) throws {
        try writer.begin(spec(entry, kind: .directory, expectedSize: 0))
        try writer.finishEntry()
    }

    func addSymbolicLink(_ entry: ArchiveSourceEntry, target: String) throws {
        var linkSpec = spec(entry, kind: .symbolicLink, expectedSize: UInt64(target.utf8.count))
        linkSpec.method = .stored
        try writer.begin(linkSpec)
        try writer.write(Data(target.utf8))
        try writer.finishEntry()
    }

    func beginFile(_ entry: ArchiveSourceEntry, zip64: Bool) throws {
        let descriptor = open(entry.url.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: entry.url) }
        source = descriptor
        do {
            try writer.begin(spec(entry, kind: .file, expectedSize: zip64 ? UInt64.max : UInt64(max(entry.size, 0))))
        } catch {
            close(descriptor)
            source = -1
            throw error
        }
    }

    func copyChunk(url: URL) throws -> Int {
        let descriptor = source
        let count = buffer.withUnsafeMutableBytes { bytes -> Int in
            while true {
                let result = read(descriptor, bytes.baseAddress, bytes.count)
                if result < 0, errno == EINTR { continue }
                return result
            }
        }
        guard count >= 0 else { throw ExplorerError.posix(errno, url: url) }
        guard count > 0 else { return 0 }
        try buffer.withUnsafeBytes { try writer.write(UnsafeRawBufferPointer(rebasing: $0[0..<count])) }
        return count
    }

    func finishFile() throws {
        if source >= 0 {
            close(source)
            source = -1
        }
        try writer.finishEntry()
    }

    func abandonEntry() throws {
        if source >= 0 {
            close(source)
            source = -1
        }
        try writer.abandonEntry()
    }
}
