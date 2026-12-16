import Darwin
import ExplorerCore
import Foundation

/// Creates a new file from bytes under the first free name, through a hidden temp that is
/// published exclusively (OPS-G005). Shared by new documents, pasted files, aliases and
/// internet shortcuts.
struct NewFileWriter {
    let runtime: JobRuntime

    /// Writes `data` as a new file in `folder` named after `candidates` (display names; the
    /// first free one is used). Returns the created URL.
    func create(in folder: URL, candidates: some Sequence<String>, data: Data, configure: ((Int32) throws -> Void)? = nil) throws -> URL {
        let posix = runtime.posix
        let capability = try runtime.services.volumes.capability(for: folder)
        let directory = try posix.openDirectory(path: folder.path, call: .create)
        let tempName = runtime.temporaryNames.next()
        let temp = try posix.open(directory.fd, tempName, flags: O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, mode: 0o666, call: .create)
        runtime.services.temporaryNames.register(tempName, inFolder: folder.path)
        var published = false
        defer {
            if !published { _ = unlinkat(directory.fd, tempName, 0) }
            runtime.services.temporaryNames.unregister(tempName, inFolder: folder.path)
        }
        do {
            var begin = JournalEntry(.begin)
            begin.folder = folder.path
            begin.tempName = tempName
            begin.devIno = try posix.status(temp.fd, path: tempName).identity
            runtime.journal?.append(begin)
            _ = fchflags(temp.fd, UInt32(UF_HIDDEN))
            try runtime.services.hooks?.check(.write, path: tempName)
            try data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let written = write(temp.fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw EngineIOError.posix(errno, call: .write, path: tempName)
                    }
                    offset += written
                }
            }
            try configure?(temp.fd)
            try posix.barrierFlush(temp.fd, path: tempName)
            let publisher = Publisher(runtime: runtime)
            var tried = 0
            for candidate in candidates {
                tried += 1
                let name = FileNameCodec.posix(fromDisplay: candidate)
                do {
                    try publisher.publish(directory: directory.fd, folder: folder.path, tempName: tempName, finalName: name, isDirectory: false, capability: capability)
                    _ = fchflags(temp.fd, 0)  // The process umask already applied to the mode.
                    published = true
                    return folder.appending(component: name) // posix-name: codec output
                } catch {
                    guard TransferWorker.isNameTaken(error), tried < 10_000 else { throw error }
                }
            }
            throw EngineIOError.posix(EEXIST, call: .create, path: folder.path)
        } catch {
            // A crash point leaves the temp for the recovery, as a killed process would.
            if simulatedCrash(in: error) != nil { published = true }
            throw error
        }
    }
}

/// A job that creates items and registers "move to the Trash" as its undo (OPS-109).
struct CreationOutcome {
    var created: [URL] = []
    var skipped: [URL] = []
    var failures: [OperationFailure] = []
    var notes: [OperationNote] = []

    func outcome(kind: FileOperationKind, services: OperationServices, cancelled: Bool, container: URL? = nil) -> OperationOutcome {
        var outcome = OperationOutcome(createdItems: created, skippedItems: skipped, failures: failures, wasCancelled: cancelled, notes: notes)
        let items = created.map { UndoRecord.Item(before: .absent, after: .path(ItemStates.capture($0, services: services))) }
        if !items.isEmpty, !notes.contains(.administratorRightsUsed) {
            outcome.undo = UndoRecord(kind: kind, items: items, date: services.now())
        }
        return outcome
    }
}

/// New Folder (OPS-095): "New folder" / „Neuer Ordner“, then "New folder (2)" … (lowest free
/// n ≥ 2). The caller selects it and starts rename. Undo moves it to the Trash.
public struct NewFolderJob: OperationJob {
    public var folder: URL
    /// The base name; `nil` uses "New folder".
    public var baseName: String?
    public let services: OperationServices
    private let id = UUID()

    public init(in folder: URL, baseName: String? = nil, services: OperationServices) {
        self.folder = folder
        self.baseName = baseName
        self.services = services
    }

    public var kind: FileOperationKind { .newFolder }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("new-folder", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .newFolder, initial: job.initialProgress)
            var result = CreationOutcome()
            let baseName = job.baseName ?? NameGenerator.newFolderBaseName
            do {
                let planned = job.folder.appending(component: FileNameCodec.posix(fromDisplay: baseName), directoryHint: .isDirectory)
                try runtime.checkProviderRules(.create(in: job.folder), items: [FileProviderRuleItem(url: planned, isFolder: true)])
            } catch is CancellationError {
                return OperationOutcome(wasCancelled: true)
            }
            let created = try Self.createFolder(in: job.folder, baseName: baseName, runtime: runtime, result: &result)
            if let created { result.created.append(created) }
            return result.outcome(kind: .newFolder, services: job.services, cancelled: false)
        }
    }

    /// Creates the first free "base", "base (2)" … folder (`mkdirat` retried on `EEXIST`).
    static func createFolder(in folder: URL, baseName: String, runtime: JobRuntime, result: inout CreationOutcome) throws -> URL? {
        let generator = NameGenerator(style: runtime.settings.files.copyNaming == .finder ? .finder : .windows)
        let posix = runtime.posix
        let attempt = try runtime.attempt(AttemptSubject(destination: folder, isFolder: true, privileged: nil)) { _ -> URL in
            let directory = try posix.openDirectory(path: folder.path, call: .create)
            for candidate in generator.candidates(for: baseName, isFolder: true, strategy: .numbered).prefix(100_000) {
                let name = FileNameCodec.posix(fromDisplay: candidate)
                do {
                    try posix.makeDirectory(directory.fd, name, mode: 0o777)
                    return folder.appending(component: name, directoryHint: .isDirectory) // posix-name: codec output
                } catch {
                    if !TransferWorker.isNameTaken(error) { throw error }
                }
            }
            throw EngineIOError.posix(EEXIST, call: .create, path: folder.path)
        }
        switch attempt {
        case .done(let url):
            runtime.advance(items: 1, current: url.lastPathComponent)
            return url
        case .elevated:
            return nil
        case .skipped(let failure):
            result.skipped.append(folder)
            result.failures.append(failure)
            return nil
        }
    }
}

/// New ▸ documents (OPS-096, OPS-097, OPS-098) and Paste as New File (OPS-008): a file with the
/// given contents, or a copy of a template file or folder, under the first free name
/// ("New Text Document.txt", "New Text Document (2).txt" …). The names and built-in contents
/// come from the `TemplateStore`; this job creates the item.
public struct NewDocumentJob: OperationJob {
    /// What the new item contains.
    public enum Content: Hashable, Sendable {
        /// An empty file.
        case empty
        /// These bytes (built-in templates: BMP, RTF, empty ZIP; pasted text or images).
        case data(Data)
        /// A copy of a template file or folder (user templates, bundled blanks).
        case template(URL)
    }

    public var folder: URL
    /// The display name including the extension ("New Text Document.txt").
    public var name: String
    public var content: Content
    /// `.newDocument` or `.pasteAsNewFile`.
    public var kind: FileOperationKind
    public let services: OperationServices
    private let id = UUID()

    public init(in folder: URL, name: String, content: Content, kind: FileOperationKind = .newDocument, services: OperationServices) {
        self.folder = folder
        self.name = name
        self.content = content
        self.kind = kind
        self.services = services
    }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    /// The candidate names: "name.ext", "name (2).ext" … (the extension stays outside the number).
    public static func candidates(for name: String, style: NameGenerator.Style, isFolder: Bool = false) -> [String] {
        let generator = NameGenerator(style: style)
        return Array(generator.candidates(for: name, isFolder: isFolder, strategy: .numbered).prefix(10_000))
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        if case .template(let template) = content {
            return try await copyTemplate(template, context: context)
        }
        let job = self
        return try await runBlockingJob("new-document", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: job.kind, initial: job.initialProgress)
            var result = CreationOutcome()
            let data: Data = if case .data(let bytes) = job.content { bytes } else { Data() }
            let style: NameGenerator.Style = runtime.settings.files.copyNaming == .finder ? .finder : .windows
            do {
                let planned = job.folder.appending(component: FileNameCodec.posix(fromDisplay: job.name))
                try runtime.checkProviderRules(.create(in: job.folder), items: [FileProviderRuleItem(url: planned, isFolder: false)])
            } catch is CancellationError {
                return OperationOutcome(wasCancelled: true)
            }
            let attempt = try runtime.attempt(AttemptSubject(destination: job.folder.appending(component: FileNameCodec.posix(fromDisplay: job.name)))) { _ in
                try NewFileWriter(runtime: runtime).create(in: job.folder, candidates: Self.candidates(for: job.name, style: style), data: data)
            }
            switch attempt {
            case .done(let url):
                result.created.append(url)
                runtime.advance(items: 1, bytes: Int64(data.count), current: url.lastPathComponent)
            case .elevated:
                break
            case .skipped(let failure):
                result.skipped.append(job.folder)
                result.failures.append(failure)
            }
            return result.outcome(kind: job.kind, services: job.services, cancelled: false)
        }
    }

    private func copyTemplate(_ template: URL, context: any OperationContext) async throws -> OperationOutcome {
        let isFolder = (try? template.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            && (try? template.resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
        let style: NameGenerator.Style = context.settings.files.copyNaming == .finder ? .finder : .windows
        let folderPath = folder.path
        let name = Self.candidates(for: name, style: style, isFolder: isFolder).first { candidate in
            !TransferWorker.exists(folderPath, FileNameCodec.posix(fromDisplay: candidate))
        } ?? name
        let options = TransferJob.Options(skipsWarnings: true, kind: kind)
        let transfer = TransferJob(mode: .copy, items: [TransferItem(source: template, destinationFolder: folder, destinationName: name)], services: services, options: options)
        return try await transfer.run(in: context)
    }
}

/// New Folder with Selection (OPS-100): creates "New Folder With Items" (numbered when taken)
/// and moves the items into it, as one undo step that moves them back and trashes the folder
/// when it is empty.
public struct NewFolderWithSelectionJob: OperationJob {
    public var items: [URL]
    public var folder: URL
    public var baseName: String?
    public let services: OperationServices
    private let id = UUID()

    public init(items: [URL], in folder: URL, baseName: String? = nil, services: OperationServices) {
        self.items = items
        self.folder = folder
        self.baseName = baseName
        self.services = services
    }

    public var kind: FileOperationKind { .newFolderWithSelection }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        let created = try await JobQueue(label: "new-folder-selection.\(context.jobID.uuidString)").run { () throws -> URL? in
            let runtime = JobRuntime(context: context, services: job.services, kind: .newFolderWithSelection, initial: job.initialProgress)
            var result = CreationOutcome()
            return try NewFolderJob.createFolder(in: job.folder, baseName: job.baseName ?? NameGenerator.newFolderWithItemsBaseName, runtime: runtime, result: &result)
        }
        guard let created else { return OperationOutcome(skippedItems: items) }
        let options = TransferJob.Options(skipsWarnings: true, kind: .newFolderWithSelection)
        let transfer = TransferJob(mode: .move, sources: items, destination: created, services: services, options: options)
        var outcome = try await transfer.run(in: context)
        outcome.createdItems.insert(created, at: 0)
        let containerState = ItemStates.capture(created, services: services)
        let moved = outcome.undo?.items ?? []
        outcome.undo = UndoRecord(kind: .newFolderWithSelection, items: moved, createdContainer: containerState, date: services.now())
        return outcome
    }
}
