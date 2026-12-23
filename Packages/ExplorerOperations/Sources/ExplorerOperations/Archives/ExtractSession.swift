import Darwin
import ExplorerCore
import Foundation

/// The state of one running ``ExtractJob`` (one task, used sequentially).
final class ExtractSession {
    private let job: ExtractJob
    private let context: any OperationContext
    private let progress: WriterProgress
    private let io = WriterIOQueue(label: "extract")
    private let names: WriterTemporaryNames
    private var password: ArchivePassword?
    private var failures: [OperationFailure] = []
    private var skipped: [URL] = []
    /// Items the job created whose parent existed before (undo and outcome).
    private var createdRoots: [URL] = []
    private var createdDirectories = Set<String>()
    /// Replaced originals: (new item, original state, state in the Trash).
    private var replaced: [(URL, UndoRecord.ItemState, UndoRecord.ItemState)] = []
    /// Relative folder paths the user skipped (their entries are skipped too).
    private var skippedPrefixes: [String] = []
    /// Relative folder paths renamed by Keep Both (old prefix → new prefix).
    private var renamedPrefixes: [(String, String)] = []
    /// Folders whose dates and permissions are applied at the end (deepest first).
    private var finishedDirectories: [(URL, Date?, UInt16?)] = []
    private var extracted: [String: URL] = [:]
    private var guardState = ArchivePathSanitizer.ExtractionGuard()
    private var quarantine: Data?

    init(job: ExtractJob, context: any OperationContext, progress: WriterProgress) {
        self.job = job
        self.context = context
        self.progress = progress
        names = WriterTemporaryNames(jobID: context.jobID)
    }

    private var archive: URL { job.archive }
    private var archiveName: String { FileNameCodec.displayName(of: job.archive) }

    // MARK: Run

    func run() async throws -> OperationOutcome {
        password = job.sessionPasswords.password(for: archive)
        guard let contents = try await listContents() else { return cancelledOutcome() }
        if contents.hasEncryptedNames {
            throw ExplorerError(.archiveError(.encryptionUnsupported), url: archive, itemName: archiveName)
        }
        let selected = job.select(contents.entries)
        let items = selected.filter { !AppleDouble.isMetadataEntry($0.path) || contents.format != .zip }
        let metadata = contents.format == .zip ? selected.filter { AppleDouble.isMetadataEntry($0.path) } : []
        let totalBytes = items.reduce(Int64(0)) { $0 + ($1.isDirectory ? 0 : max($1.size ?? 0, 0)) }
        progress.setTotals(items: items.count, bytes: totalBytes)

        // Zip-bomb check (DEV-090).
        if !job.expansionConfirmed, let assessment = job.assess(items, contents: contents) {
            let error = ExplorerError(.archiveError(.tooLarge), url: archive, itemName: archiveName, code: Int(clamping: assessment.uncompressedTotal))
            let (decision, failure) = await WriterRecovery.decide(error, item: archive, context: context)
            guard decision == .retry else {
                failures.append(failure)
                return outcome(cancelled: decision == .cancel)
            }
        }
        quarantine = try? await io.run { [archive] in try WriterXattr.get("com.apple.quarantine", of: archive) }

        guard let target = try await prepareTarget() else { return cancelledOutcome() }
        let targetReal = (try? await io.run { try WriterPOSIX.realPath(target) }) ?? target.path
        do {
            if contents.format == .zip {
                try await extractEntries(items, into: target, targetReal: targetReal)
                await mergeMetadata(metadata, into: target)
            } else {
                try await extractStaged(items, into: target)
            }
            await finishDirectories()
        } catch is CancellationError {
            await finishDirectories()
            return outcome(cancelled: true)
        } catch let error as ExplorerError where error.kind == .cancelled {
            await finishDirectories()
            return outcome(cancelled: true)
        }
        return outcome(cancelled: false)
    }

    private func cancelledOutcome() -> OperationOutcome { outcome(cancelled: true) }

    private func outcome(cancelled: Bool) -> OperationOutcome {
        // Created items go to the Trash on undo; replaced originals come back from it (OPS-109).
        var undoItems = createdRoots.map { UndoRecord.Item(before: .absent, after: .path(WriterItemState.capture($0))) }
        for (item, original, trashed) in replaced {
            undoItems.append(UndoRecord.Item(before: .absent, after: .path(WriterItemState.capture(item)),
                                             replacedOriginal: original, replacedOriginalInTrash: trashed))
        }
        let undo = undoItems.isEmpty ? nil : UndoRecord(kind: .extract, items: undoItems, date: job.sessionNow())
        return OperationOutcome(createdItems: createdRoots, affectedItems: replaced.map(\.0), skippedItems: skipped, failures: failures,
                                undo: undo, wasCancelled: cancelled)
    }

    // MARK: Listing and password

    private func listContents() async throws -> ArchiveContents? {
        while true {
            do {
                try await downloadArchive()
                return try await job.sessionReader.contents(of: archive, password: password)
            } catch {
                let mapped = ArchiveFailureText.error(error, archive: archive, entry: nil)
                if mapped.kind == .cancelled { return nil }
                if mapped.kind == .archiveError(.encryptionUnsupported) || mapped.kind == .archiveError(.unsupportedFormat)
                    || mapped.kind == .archiveError(.corrupt) || mapped.kind == .corrupt {
                    throw mapped
                }
                switch await askAfterFailure(mapped) {
                case .retry: continue
                case .skip, .cancel: return nil
                }
            }
        }
    }

    /// Downloads an archive that is only in the cloud: the user asked for its contents, and
    /// listing an archive never downloads it (DEV-067).
    private func downloadArchive() async throws {
        guard let ubiquity = job.sessionUbiquity else { return }
        let archive = archive
        let context = context
        let info = try await io.run { ubiquity.info(for: archive) }
        guard info.isDataless else { return }
        context.setStatusDetail(.downloading(itemCount: 1, providerName: info.providerName ?? loc("ops.provider.defaultName")))
        defer { context.setStatusDetail(nil) }
        try await io.run { try ubiquity.download(archive) { context.isCancellationRequested } }
    }

    /// Asks after a failure; a wrong password makes the next attempt read the password store.
    private func askAfterFailure(_ error: ExplorerError) async -> WriterRecovery.Decision {
        if error.kind == .archiveError(.wrongPassword) { job.sessionPasswords.forget(archive) }
        let (decision, failure) = await WriterRecovery.decide(error, item: archive, context: context)
        if decision == .retry, error.kind == .archiveError(.wrongPassword) {
            password = job.sessionPasswords.password(for: archive) ?? password
        }
        if decision == .skip { failures.append(failure) }
        return decision
    }

    // MARK: Target folder

    /// Creates the destination folder where needed; `nil` when the user cancelled.
    private func prepareTarget() async throws -> URL? {
        switch job.destination {
        case .here(let folder):
            return folder
        case .folder(let folder):
            while true {
                do {
                    let created = try await io.run { () -> Bool in
                        if WriterPOSIX.exists(folder) { return false }
                        try WriterPOSIX.makeDirectories(folder)
                        return true
                    }
                    if created {
                        createdRoots.append(folder)
                        createdDirectories.insert(folder.path)
                    }
                    return folder
                } catch {
                    let mapped = ExplorerError(.writeFailed, url: folder, posixCode: ExplorerError(error).posixCode,
                                               underlyingDescription: ExplorerError(error).underlyingDescription)
                    switch await askAfterFailure(ExplorerError(error).kind == .accessDenied ? ExplorerError(error, url: folder) : mapped) {
                    case .retry: continue
                    case .skip, .cancel: return nil
                    }
                }
            }
        case .newFolderNamedAfterArchive(let parent):
            let base = NameGenerator.archiveBaseName(archiveName)
            let style = job.namingStyle
            while true {
                do {
                    let folder = try await io.run { () -> URL in
                        for candidate in WriterPublishing.numberedCandidates(base: base, pathExtension: nil, style: style).prefix(10_000) {
                            let url = parent.appending(component: FileNameCodec.posix(fromDisplay: candidate), directoryHint: .isDirectory)
                            if try WriterPOSIX.makeDirectory(url) { return url }
                        }
                        throw ExplorerError(.alreadyExists, url: parent)
                    }
                    createdRoots.append(folder)
                    createdDirectories.insert(folder.path)
                    return folder
                } catch {
                    switch await askAfterFailure(ExplorerError(error, url: parent)) {
                    case .retry: continue
                    case .skip, .cancel: return nil
                    }
                }
            }
        }
    }

    // MARK: ZIP: entry by entry

    private func extractEntries(_ entries: [ArchiveEntry], into target: URL, targetReal: String) async throws {
        let inner = job.innerFolder.split(separator: "/").map { String($0).precomposedStringWithCanonicalMapping }
        for var entry in entries {
            try await context.checkpoint()
            progress.advance(current: entry.name)
            // The raw path first: absolute paths, `..`, NUL and drive letters are refused before
            // anything else (DEV-090).
            guard case .success(let raw) = ArchivePathSanitizer.sanitize(entry.path) else {
                reportUnsafe(entry)
                progress.advance(items: 1, bytes: entry.size ?? 0)
                continue
            }
            // Below the inner folder only; links are then checked relative to the destination.
            guard raw.components.count > inner.count, Array(raw.components.prefix(inner.count)) == inner else {
                progress.advance(items: 1, bytes: entry.size ?? 0)
                continue
            }
            let relative = raw.components.dropFirst(inner.count).joined(separator: "/")
            if entry.isSymbolicLink, entry.linkTarget == nil {
                do {
                    entry.linkTarget = try await linkTarget(of: entry)
                } catch {
                    switch await askAfterFailure(ArchiveFailureText.error(error, archive: archive, entry: entry.path)) {
                    case .retry, .skip:
                        progress.advance(items: 1, bytes: entry.size ?? 0)
                        continue
                    case .cancel: throw CancellationError()
                    }
                }
            }
            switch guardState.check(relative, isSymbolicLink: entry.isSymbolicLink, linkTarget: entry.linkTarget) {
            case .failure:
                reportUnsafe(entry)
                progress.advance(items: 1, bytes: entry.size ?? 0)
                continue
            case .success(let sanitized):
                guard let mapped = map(sanitized.components) else {
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    continue
                }
                try await extract(entry, components: mapped, into: target, targetReal: targetReal)
            }
        }
    }

    /// Applies skipped and renamed folders to the components of an entry; `nil` when skipped.
    private func map(_ components: [String]) -> [String]? {
        var path = components.joined(separator: "/")
        for prefix in skippedPrefixes where path == prefix || path.hasPrefix(prefix + "/") { return nil }
        for (old, new) in renamedPrefixes where path == old || path.hasPrefix(old + "/") {
            path = new + path.dropFirst(old.count)
        }
        return path.split(separator: "/").map(String.init)
    }

    private func reportUnsafe(_ entry: ArchiveEntry) {
        let error = ExplorerError(.archiveError(.unsafePath), url: archive, itemName: entry.path)
        failures.append(OperationFailure(error: error, item: archive, isRetryable: false))
        Log.ops.notice("Skipped unsafe archive entry \(entry.path, privacy: .private)")
    }

    private func extract(_ entry: ArchiveEntry, components: [String], into target: URL, targetReal: String) async throws {
        var components = components
        while true {
            let destination = components.reduce(target) { $0.appending(component: $1) } // posix-name: archive path components
            let parent = destination.deletingLastPathComponent()
            // Parents: created as needed, then checked against the real destination (DEV-090).
            do {
                try await ensureDirectory(components.dropLast(), in: target)
                let parentReal = try await io.run { try WriterPOSIX.realPath(parent) }
                guard ArchivePathSanitizer.isInside(parentReal, destination: targetReal) else {
                    reportUnsafe(entry)
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    return
                }
            } catch {
                switch await askAfterFailure(ExplorerError(error, url: parent)) {
                case .retry: continue
                case .skip:
                    skipped.append(destination)
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    return
                case .cancel: throw CancellationError()
                }
            }
            // Conflicts (OPS-059, OPS-062, OPS-063).
            var replacing: URL?
            if WriterPOSIX.exists(destination) {
                let existingIsFolder = WriterConflicts.isFolderForConflicts(destination)
                if entry.isDirectory, existingIsFolder, (try? WriterPOSIX.linkStatus(destination)).map(WriterPOSIX.isDirectory) == true {
                    let conflict = WriterConflicts.conflict(incoming: destination, incomingName: entry.name, incomingIsFolder: true,
                                                            incomingSize: nil, incomingDate: entry.dateModified, destination: destination)
                    switch try await context.resolve(conflict) {
                    case .merge, .replace:
                        finishedDirectories.append((destination, nil, nil))
                        progress.advance(items: 1)
                        return
                    case .skip:
                        skippedPrefixes.append(components.joined(separator: "/"))
                        skipped.append(destination)
                        progress.advance(items: 1)
                        return
                    case .keepBoth:
                        let renamed = try await freeName(for: destination, isFolder: true)
                        renamedPrefixes.append((components.joined(separator: "/"), (components.dropLast() + [renamed.lastPathComponent]).joined(separator: "/")))
                        components = Array(components.dropLast()) + [renamed.lastPathComponent]
                        continue
                    case .cancel:
                        throw CancellationError()
                    }
                }
                let conflict = WriterConflicts.conflict(incoming: destination, incomingName: entry.name, incomingIsFolder: entry.isDirectory,
                                                        incomingSize: entry.size, incomingDate: entry.dateModified, destination: destination)
                switch try await context.resolve(conflict) {
                case .replace:
                    replacing = destination
                case .skip, .merge:
                    if entry.isDirectory { skippedPrefixes.append(components.joined(separator: "/")) }
                    skipped.append(destination)
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    return
                case .keepBoth:
                    let renamed = try await freeName(for: destination, isFolder: entry.isDirectory)
                    if entry.isDirectory {
                        renamedPrefixes.append((components.joined(separator: "/"), (components.dropLast() + [renamed.lastPathComponent]).joined(separator: "/")))
                    }
                    components = Array(components.dropLast()) + [renamed.lastPathComponent]
                    continue
                case .cancel:
                    throw CancellationError()
                }
            }
            let written = try await write(entry, to: destination, relativePath: components.joined(separator: "/"), replacing: replacing)
            guard written else { return }
            extracted[components.joined(separator: "/")] = destination
            progress.advance(items: 1)
            return
        }
    }

    /// The first free "Name (2)" next to `url`.
    private func freeName(for url: URL, isFolder: Bool) async throws -> URL {
        let style = job.namingStyle
        return try await io.run {
            let folder = url.deletingLastPathComponent()
            let name = FileNameCodec.displayName(of: url)
            for candidate in NameGenerator(style: style).candidates(for: name, isFolder: isFolder, strategy: .numbered).dropFirst().prefix(10_000) {
                let candidateURL = FileNameCodec.appending(displayName: candidate, to: folder, isDirectory: isFolder)
                if !WriterPOSIX.exists(candidateURL) { return candidateURL }
            }
            throw ExplorerError(.alreadyExists, url: url)
        }
    }

    /// Creates the missing folders of `components` below `target` (recording the ones created).
    private func ensureDirectory(_ components: ArraySlice<String>, in target: URL) async throws {
        var current = target
        for component in components {
            current = current.appending(component: component, directoryHint: .isDirectory) // posix-name: archive path components
            let url = current
            let parentCreated = createdDirectories.contains(url.deletingLastPathComponent().path)
            let created = try await io.run { () -> Bool in
                if let info = try? WriterPOSIX.linkStatus(url) {
                    guard WriterPOSIX.isDirectory(info) else { throw ExplorerError(.alreadyExists, url: url) }
                    return false
                }
                return try WriterPOSIX.makeDirectory(url)
            }
            if created {
                createdDirectories.insert(url.path)
                if !parentCreated { createdRoots.append(url) }
                finishedDirectories.append((url, nil, nil))
            }
        }
    }

    /// Writes one entry (file, link or folder); `false` when it was skipped.
    private func write(_ entry: ArchiveEntry, to destination: URL, relativePath: String, replacing: URL?) async throws -> Bool {
        let parent = destination.deletingLastPathComponent()
        let parentCreated = createdDirectories.contains(parent.path)
        let quarantine = quarantine
        if entry.isDirectory {
            while true {
                do {
                    if let replacing { try await moveAsideForReplace(replacing) }
                    _ = try await io.run { try WriterPOSIX.makeDirectory(destination) }
                    break
                } catch {
                    switch await askAfterFailure(ExplorerError(error, url: destination)) {
                    case .retry: continue
                    case .skip:
                        skippedPrefixes.append(relativePath)
                        skipped.append(destination)
                        progress.advance(items: 1)
                        return false
                    case .cancel: throw CancellationError()
                    }
                }
            }
            createdDirectories.insert(destination.path)
            if !parentCreated, replacing == nil { createdRoots.append(destination) }
            if let quarantine { try? await io.run { try WriterXattr.set("com.apple.quarantine", quarantine, on: destination) } }
            finishedDirectories.append((destination, entry.dateModified, entry.posixPermissions))
            return true
        }
        while true {
            let temporary = names.url(in: parent)
            var written: Int64 = 0
            do {
                if entry.isSymbolicLink {
                    let target = try await linkTarget(of: entry)
                    try await io.run {
                        guard symlink(target, temporary.path) == 0 else { throw ExplorerError.posix(errno, url: destination) }
                    }
                } else {
                    written = try await stream(entry, to: temporary)
                    let mode = mode_t((entry.posixPermissions ?? 0o644) & 0o777)
                    let date = entry.dateModified
                    try await io.run {
                        _ = chmod(temporary.path, mode == 0 ? 0o644 : mode)
                        if let quarantine { try? WriterXattr.set("com.apple.quarantine", quarantine, on: temporary) }
                        if let date { WriterPOSIX.setTimes(temporary, modification: date) }
                    }
                }
                if let replacing { try await moveAsideForReplace(replacing) }
                let published = try await io.run { try WriterPOSIX.renameExclusive(temporary, to: destination) }
                guard published else {
                    // Something appeared meanwhile: never overwrite it.
                    WriterPOSIX.removeTree(temporary)
                    throw ExplorerError(.alreadyExists, url: destination)
                }
                if !parentCreated, replacing == nil { createdRoots.append(destination) }
                return true
            } catch {
                WriterPOSIX.removeTree(temporary)
                progress.advance(bytes: -written)
                if error is CancellationError { throw error }
                let mapped = ArchiveFailureText.error(error, archive: archive, entry: entry.path)
                if mapped.kind == .cancelled { throw CancellationError() }
                if mapped.kind == .archiveError(.unsafePath) {
                    reportUnsafe(entry)
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    return false
                }
                switch await askAfterFailure(mapped) {
                case .retry: continue
                case .skip:
                    skipped.append(destination)
                    progress.advance(items: 1, bytes: entry.size ?? 0)
                    return false
                case .cancel: throw CancellationError()
                }
            }
        }
    }

    /// The target of a link entry: listed, or read as the entry's data.
    private func linkTarget(of entry: ArchiveEntry) async throws -> String {
        if let target = entry.linkTarget { return target }
        var data = Data()
        for try await chunk in job.sessionReader.entryData(entry.path, in: archive, password: password, maximumSize: 4_096) {
            data.append(chunk)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Streams an entry's data into a new temporary file; returns the bytes written.
    private func stream(_ entry: ArchiveEntry, to temporary: URL) async throws -> Int64 {
        let file = try await io.run { try ExtractedFile(creating: temporary) }
        var sizeGuard = entry.size.map { ArchivePathSanitizer.EntrySizeGuard(declaredSize: UInt64(max($0, 0))) }
        var written: Int64 = 0
        do {
            let maximum = entry.size.map { max($0, 0) }
            for try await chunk in job.sessionReader.entryData(entry.path, in: archive, password: password, maximumSize: maximum) {
                try await context.checkpoint()
                if var guardValue = sizeGuard {
                    guard guardValue.record(chunk.count) else {
                        throw ExplorerError(.archiveError(.tooLarge), url: archive, itemName: entry.path)
                    }
                    sizeGuard = guardValue
                }
                try await io.run { try file.write(chunk, url: temporary) }
                written += Int64(chunk.count)
                progress.advance(bytes: Int64(chunk.count))
            }
            try await io.run { try file.close(url: temporary) }
        } catch {
            _ = try? await io.run { try file.close(url: temporary) }
            progress.advance(bytes: -written)
            throw error
        }
        return written
    }

    /// Moves an item that a Replace decision overwrites to the Trash (OPS-G007).
    private func moveAsideForReplace(_ url: URL) async throws {
        let before = WriterItemState.capture(url)
        let trashed = try await job.sessionTrash.moveToTrash(url)
        replaced.append((url, before, WriterItemState.capture(trashed)))
    }

    // MARK: macOS metadata (DEV-091)

    /// Applies `__MACOSX/…/._name` and `._name` entries to the extracted items they describe.
    private func mergeMetadata(_ entries: [ArchiveEntry], into target: URL) async {
        for entry in entries where !entry.isDirectory {
            guard let described = AppleDouble.describedPath(of: entry.path), let relative = job.relativePath(of: described),
                  let item = extracted[relative] ?? mapped(relative).flatMap({ extracted[$0] }) else { continue }
            do {
                var data = Data()
                for try await chunk in job.sessionReader.entryData(entry.path, in: archive, password: password, maximumSize: 64 * 1_024 * 1_024) {
                    data.append(chunk)
                }
                let payload = data
                let folder = item.deletingLastPathComponent()
                let names = names
                try await io.run { try AppleDouble.unpack(payload, onto: item, temporaryFolder: folder, names: names) }
            } catch {
                Log.error(ArchiveFailureText.error(error, archive: archive, entry: entry.path), category: .ops, context: "AppleDouble merge failed")
            }
        }
    }

    private func mapped(_ relative: String) -> String? {
        map(relative.split(separator: "/").map(String.init))?.joined(separator: "/")
    }

    /// Applies folder dates and permissions after their contents were written, deepest first.
    private func finishDirectories() async {
        let directories = finishedDirectories.sorted { $0.0.path.count > $1.0.path.count }
        finishedDirectories.removeAll()
        _ = try? await io.run {
            for (url, date, permissions) in directories {
                if let permissions, permissions & 0o700 == 0o700 { _ = chmod(url.path, mode_t(permissions & 0o777)) }
                if let date { WriterPOSIX.setTimes(url, modification: date) }
            }
        }
    }

    // MARK: Other formats: staged

    private func extractStaged(_ entries: [ArchiveEntry], into target: URL) async throws {
        let staging = names.url(in: target)
        defer { WriterPOSIX.removeTree(staging) }
        try await io.run { _ = try WriterPOSIX.makeDirectory(staging, mode: 0o700) }
        WriterPublishing.hide(staging)
        let selection = job.entries == nil ? nil : entries.map(\.path)
        let progress = progress
        while true {
            do {
                let options = ArchiveExtractionOptions(entries: selection, password: password, quarantineValue: quarantine)
                let result = try await job.sessionReader.extract(archive, to: staging, options: options) { @Sendable update in
                    progress.set(items: update.completedEntries, bytes: update.completedBytes, current: update.currentEntry)
                }
                for skippedEntry in result.skippedEntries {
                    let error = ExplorerError(.archiveError(.unsafePath), url: archive, itemName: skippedEntry.path)
                    failures.append(OperationFailure(error: error, item: archive, isRetryable: false))
                }
                break
            } catch {
                let mapped = ArchiveFailureText.error(error, archive: archive, entry: nil)
                if mapped.kind == .cancelled || error is CancellationError { throw CancellationError() }
                if mapped.kind == .archiveError(.encryptionUnsupported) || mapped.kind == .archiveError(.corrupt)
                    || mapped.kind == .archiveError(.unsupportedFormat) {
                    throw mapped
                }
                WriterPOSIX.removeTree(staging)
                try await io.run { _ = try WriterPOSIX.makeDirectory(staging, mode: 0o700) }
                switch await askAfterFailure(mapped) {
                case .retry: continue
                case .skip: return
                case .cancel: throw CancellationError()
                }
            }
        }
        try await context.checkpoint()
        var source = staging
        for component in innerFolderComponents() { source = source.appending(component: component) } // posix-name: archive path components
        try await merge(contentsOf: source, into: target, staging: staging)
    }

    private func innerFolderComponents() -> [String] {
        job.innerFolder.split(separator: "/").map(String.init)
    }

    /// Moves the staged items into `target` with conflict handling (folders merge).
    private func merge(contentsOf source: URL, into target: URL, staging: URL) async throws {
        let children = try await io.run { () -> [String] in
            guard WriterPOSIX.exists(source) else { return [] }
            do {
                return try FileManager().contentsOfDirectory(atPath: source.path).sorted()
            } catch {
                throw ExplorerError(error, url: source)
            }
        }
        let parentCreated = createdDirectories.contains(target.path)
        for name in children {
            try await context.checkpoint()
            let staged = source.appending(component: name) // posix-name: readdir names
            var destination = target.appending(component: name) // posix-name: readdir names
            let stagedIsFolder = (try? WriterPOSIX.linkStatus(staged)).map(WriterPOSIX.isDirectory) ?? false
            var replacing: URL?
            if WriterPOSIX.exists(destination) {
                let size = (try? WriterPOSIX.linkStatus(staged)).map { Int64($0.st_size) }
                let date = (try? WriterPOSIX.linkStatus(staged)).map(WriterPOSIX.modificationDate)
                let conflict = WriterConflicts.conflict(incoming: staged, incomingName: FileNameCodec.display(fromPOSIX: name),
                                                        incomingIsFolder: stagedIsFolder, incomingSize: stagedIsFolder ? nil : size,
                                                        incomingDate: date, destination: destination)
                switch try await context.resolve(conflict) {
                case .merge where conflict.kind == .folderOntoFolder:
                    try await merge(contentsOf: staged, into: destination, staging: staging)
                    continue
                case .replace:
                    replacing = destination
                case .skip, .merge:
                    skipped.append(destination)
                    continue
                case .keepBoth:
                    destination = try await freeName(for: destination, isFolder: stagedIsFolder)
                case .cancel:
                    throw CancellationError()
                }
            }
            while true {
                do {
                    if let replacing { try await moveAsideForReplace(replacing) }
                    let finalURL = destination
                    let moved = try await io.run { try WriterPOSIX.renameExclusive(staged, to: finalURL) }
                    guard moved else { throw ExplorerError(.alreadyExists, url: finalURL) }
                    if !parentCreated, replacing == nil { createdRoots.append(finalURL) }
                    break
                } catch {
                    switch await askAfterFailure(ExplorerError(error, url: destination)) {
                    case .retry: continue
                    case .skip:
                        skipped.append(destination)
                    case .cancel: throw CancellationError()
                    }
                    break
                }
            }
        }
    }
}

/// A file being extracted. Confined to the job's serial I/O queue (created, written and closed
/// there), which is what makes the unchecked conformance sound.
final class ExtractedFile: @unchecked Sendable {
    private var descriptor: Int32

    init(creating url: URL) throws {
        descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw ExplorerError.posix(errno, url: url) }
    }

    deinit {
        if descriptor >= 0 { Darwin.close(descriptor) }
    }

    func write(_ data: Data, url: URL) throws {
        let descriptor = descriptor
        try data.withUnsafeBytes { buffer in
            var written = 0
            while written < buffer.count {
                let result = Darwin.write(descriptor, buffer.baseAddress! + written, buffer.count - written)
                if result < 0 {
                    if errno == EINTR { continue }
                    throw ExplorerError.posix(errno, url: url)
                }
                written += result
            }
        }
    }

    func close(url: URL) throws {
        guard descriptor >= 0 else { return }
        let result = Darwin.close(descriptor)
        descriptor = -1
        guard result == 0 else { throw ExplorerError.posix(errno, url: url) }
    }
}

