import Darwin
import ExplorerCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An item of a source that is not a mounted file system: a camera or phone through
/// ImageCaptureCore (OPS-121, DEV-028, DEV-031).
public struct VirtualSourceItem: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var size: Int64?
    public var dateCreated: Date?
    /// EXIF date taken, when the device reports it.
    public var dateTaken: Date?

    public init(id: String, name: String, size: Int64? = nil, dateCreated: Date? = nil, dateTaken: Date? = nil) {
        self.id = id
        self.name = name
        self.size = size
        self.dateCreated = dateCreated
        self.dateTaken = dateTaken
    }
}

/// A stream-based source (OPS-121): the engine writes its items into real files with temp
/// publishing, conflicts and progress.
public protocol VirtualFileSource: Sendable {
    /// The display name of the source ("iPhone").
    var name: String { get }
    /// The items to import.
    func items() async throws -> [VirtualSourceItem]
    /// The item's bytes.
    func contents(of item: VirtualSourceItem) -> AsyncThrowingStream<Data, any Error>
    /// Deletes an item from the device ("Delete from device after importing").
    func delete(_ item: VirtualSourceItem) async throws
}

/// Import Pictures and Videos (DEV-031): copies the photos and videos of a card or device into a
/// destination (default `~/Pictures`) with subfolders per year, month or day; items imported
/// before (same name, size and date) are skipped; optionally deletes them from the device.
public struct ImportJob: OperationJob {
    /// Where the items come from.
    public enum Source: Sendable {
        /// Folders or files on a mounted card; folders are searched for pictures and videos.
        case files([URL])
        /// A camera or phone.
        case device(any VirtualFileSource)
    }

    /// The subfolder naming.
    public enum Subfolders: String, Hashable, Sendable, CaseIterable {
        case none
        case year
        /// "Year-Month" (the default, "Group by month").
        case yearMonth
        /// One folder per day taken.
        case dateTaken

        /// The folder name for a date, `nil` for `.none`.
        public func folderName(for date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String? {
            let components = calendar.dateComponents(in: calendar.timeZone, from: date)
            let year = String(format: "%04d", components.year ?? 0)
            let month = String(format: "%02d", components.month ?? 0)
            let day = String(format: "%02d", components.day ?? 0)
            switch self {
            case .none: return nil
            case .year: return year
            case .yearMonth: return "\(year)-\(month)"
            case .dateTaken: return "\(year)-\(month)-\(day)"
            }
        }
    }

    public var source: Source
    public var destination: URL
    public var subfolders: Subfolders
    public var deletesAfterImport: Bool
    public let services: OperationServices
    private let id = UUID()

    public init(source: Source, destination: URL, subfolders: Subfolders = .yearMonth, deletesAfterImport: Bool = false, services: OperationServices) {
        self.source = source
        self.destination = destination
        self.subfolders = subfolders
        self.deletesAfterImport = deletesAfterImport
        self.services = services
    }

    public var kind: FileOperationKind { .copy }

    public var initialProgress: OperationProgress {
        let sourceName: String? = switch source {
        case .files(let urls): urls.first.map { FileNameCodec.displayName(of: $0.deletingLastPathComponent()) }
        case .device(let device): device.name
        }
        return OperationProgress(id: id, kind: kind, phase: .discovering, sourceName: sourceName, destinationName: FileNameCodec.displayName(of: destination), startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [destination] }

    /// Whether a file is a picture or a video.
    public static func isMedia(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie) || type.conforms(to: .audiovisualContent)
    }

    /// The date an item was taken: EXIF `DateTimeOriginal`, else the creation or modification date.
    public static func dateTaken(of url: URL) -> Date? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let date = formatter.date(from: text) { return date }
        }
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        switch source {
        case .files(let urls):
            return try await importFiles(urls, context: context)
        case .device(let device):
            return try await importDevice(device, context: context)
        }
    }

    // MARK: Files

    private func importFiles(_ urls: [URL], context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        let (items, alreadyImported) = await JobQueue(label: "import-scan.\(context.jobID.uuidString)").run { () -> ([TransferItem], [URL]) in
            var items: [TransferItem] = []
            var skipped: [URL] = []
            for file in Self.mediaFiles(in: urls) {
                let date = Self.dateTaken(of: file) ?? job.services.now()
                let folder = job.subfolders.folderName(for: date).map { job.destination.appending(component: $0, directoryHint: .isDirectory) } ?? job.destination // posix-name: generated date folder
                if Self.isImported(file, into: folder) {
                    skipped.append(file)
                    continue
                }
                items.append(TransferItem(source: file, destinationFolder: folder))
            }
            return (items, skipped)
        }
        guard !items.isEmpty else { return OperationOutcome(skippedItems: alreadyImported) }
        let options = TransferJob.Options(skipsWarnings: true, createsMissingFolders: true, kind: .copy)
        let transfer = TransferJob(mode: deletesAfterImport ? .move : .copy, items: items, services: services, options: options)
        var outcome = try await transfer.run(in: context)
        outcome.skippedItems += alreadyImported
        return outcome
    }

    /// The pictures and videos in the given files and folders (folders searched recursively).
    static func mediaFiles(in urls: [URL]) -> [URL] {
        var result: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if !isDirectory.boolValue {
                if isMedia(url) { result.append(url) }
                continue
            }
            guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles], errorHandler: { _, _ in true }) else { continue }
            for case let file as URL in enumerator where isMedia(file) {
                if (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { result.append(file) }
            }
        }
        return result.sorted { $0.path < $1.path }
    }

    /// Whether an item was imported before (DEV-031): a file of the same name and size exists
    /// in the destination folder, with the same modification date where the source has one
    /// (FAT keeps dates in 2 s steps, so dates within 2 s count as equal).
    static func isImported(_ file: URL, into folder: URL, size: Int64? = nil, date: Date? = nil) -> Bool {
        let existing = folder.appending(component: file.lastPathComponent) // posix-name: source file name
        var info = stat()
        guard lstat(existing.path, &info) == 0, !info.isDirectory else { return false }
        let values = size == nil || date == nil ? try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) : nil
        guard let expected = size ?? values?.fileSize.map(Int64.init), Int64(info.st_size) == expected else { return false }
        guard let sourceDate = date ?? values?.contentModificationDate else { return true }
        return abs(info.modificationDate.timeIntervalSince(sourceDate)) <= 2
    }

    // MARK: Devices

    private func importDevice(_ device: any VirtualFileSource, context: any OperationContext) async throws -> OperationOutcome {
        let items = try await device.items()
        var created: [URL] = []
        var skipped: [URL] = []
        var imported: [VirtualSourceItem] = []
        var failures: [OperationFailure] = []
        let total = items.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        var progress = initialProgress
        progress.id = context.jobID
        progress.totalItems = items.count
        progress.totalBytes = total
        progress.phase = .running
        context.report(progress)
        let names = TemporaryNames(operationID: context.jobID)
        let queue = JobQueue(label: "import-write.\(context.jobID.uuidString)")
        let journal = await queue.run { () -> OperationJournal? in
            try? services.journals.create(JournalHeader(
                operationID: context.jobID, kind: .copy, createdAt: services.now(),
                destination: JournalLocation(path: destination.path), sources: [], sourceName: device.name,
                destinationName: FileNameCodec.displayName(of: destination), itemCount: items.count
            ))
        }
        var cancelled = false
        do {
            for item in items {
                try await context.checkpoint()
                let date = item.dateTaken ?? item.dateCreated ?? services.now()
                let folder = subfolders.folderName(for: date).map { destination.appending(component: $0, directoryHint: .isDirectory) } ?? destination // posix-name: generated date folder
                if Self.isImported(URL(fileURLWithPath: item.name), into: folder, size: item.size, date: item.dateTaken ?? item.dateCreated) {
                    skipped.append(folder.appending(component: item.name)) // posix-name: device file name
                    progress.completedItems += 1
                    progress.completedBytes += item.size ?? 0
                    context.report(progress)
                    continue
                }
                do {
                    try await queue.run { () throws in
                        do {
                            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        } catch {
                            throw ExplorerError(error, url: folder)
                        }
                    }
                    let url = try await write(item, from: device, into: folder, names: names, queue: queue, journal: journal,
                                              context: context, progress: &progress)
                    created.append(url)
                    imported.append(item)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let failure = ErrorClassifier.makeFailure(error: ExplorerError(error, url: folder.appending(component: item.name)), // posix-name: device file name
                                                              url: folder.appending(component: item.name), // posix-name: device file name
                                                              context: FailureContext(phase: .sourceDataRead, role: .source, operation: .copy))
                    let decision = try await context.decideRecovery(for: failure)
                    if decision.recovery == .cancel { throw CancellationError() }
                    failures.append(failure)
                    skipped.append(folder.appending(component: item.name)) // posix-name: device file name
                }
                progress.completedItems += 1
                context.report(progress)
            }
            if deletesAfterImport {
                for item in imported {
                    try await context.checkpoint()
                    do {
                        try await device.delete(item)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        failures.append(OperationFailure(error: ExplorerError(error), isRetryable: false,
                                                         context: FailureContext(phase: .delete, role: .source, operation: .copy)))
                    }
                }
            }
            journal?.finish(.completed)
        } catch is CancellationError {
            cancelled = true
            journal?.finish(.cancelled)
        }
        var outcome = OperationOutcome(createdItems: created, skippedItems: skipped, failures: failures, wasCancelled: cancelled)
        let undo = created.map { UndoRecord.Item(before: .absent, after: .path(ItemStates.capture($0, services: services))) }
        if !undo.isEmpty { outcome.undo = UndoRecord(kind: .copy, items: undo, date: services.now()) }
        return outcome
    }

    /// Streams an item into a hidden temp, then publishes it under the first free name (keep
    /// both, OPS-061); an item that was not received completely is never published.
    private func write(_ item: VirtualSourceItem, from device: any VirtualFileSource, into folder: URL, names: TemporaryNames, queue: JobQueue,
                       journal: OperationJournal?, context: any OperationContext, progress: inout OperationProgress) async throws -> URL {
        let tempName = names.next()
        let temp = folder.appending(component: tempName) // posix-name: generated temp name
        let registry = services.temporaryNames
        let fd = try await queue.run { () throws -> Int32 in
            let fd = open(temp.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0o666)
            guard fd >= 0 else { throw ExplorerError.posix(errno, url: temp) }
            _ = fchflags(fd, UInt32(UF_HIDDEN))
            registry.register(tempName, inFolder: folder.path)
            var info = stat()
            var begin = JournalEntry(.begin)
            begin.folder = folder.path
            begin.tempName = tempName
            if fstat(fd, &info) == 0 { begin.devIno = info.identity }
            journal?.append(begin)
            return fd
        }
        var success = false
        defer {
            close(fd)
            if !success { unlink(temp.path) }
            registry.unregister(tempName, inFolder: folder.path)
        }
        let base = progress.completedBytes
        var written: Int64 = 0
        for try await chunk in device.contents(of: item) {
            try await context.checkpoint()
            try await queue.run { () throws in
                try chunk.withUnsafeBytes { buffer in
                    var offset = 0
                    while offset < buffer.count {
                        let result = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                        if result < 0 {
                            if errno == EINTR { continue }
                            throw ExplorerError.posix(errno, url: temp)
                        }
                        offset += result
                    }
                }
            }
            written += Int64(chunk.count)
            progress.completedBytes = base + written
            context.report(progress)
        }
        // A cancelled task ends the stream without an error (INSIGHTS.md).
        try await context.checkpoint()
        if Task.isCancelled || context.isCancellationRequested { throw CancellationError() }
        if let size = item.size, size != written {
            throw ExplorerError(.readFailed, url: folder.appending(component: item.name), // posix-name: device file name
                                underlyingDescription: "received \(written) of \(size) bytes")
        }
        let style: NameGenerator.Style = context.settings.files.copyNaming == .finder ? .finder : .windows
        let candidates = NewDocumentJob.candidates(for: item.name, style: style)
        let date = item.dateTaken ?? item.dateCreated
        let final = try await queue.run { () throws -> URL in
            _ = fsync(fd)
            if let date {
                var times = [date.timespecValue, date.timespecValue]
                _ = futimens(fd, &times)
            }
            _ = fchflags(fd, 0)
            for candidate in candidates {
                let destination = folder.appending(component: FileNameCodec.posix(fromDisplay: candidate))
                if renameatx_np(AT_FDCWD, temp.path, AT_FDCWD, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
                let code = errno
                if code == EEXIST { continue }
                if code == ENOTSUP {
                    // Volumes without exclusive renames: claim the name with a placeholder first.
                    let placeholder = open(destination.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
                    guard placeholder >= 0 else { if errno == EEXIST { continue } else { throw ExplorerError.posix(errno, url: destination) } }
                    close(placeholder)
                    guard rename(temp.path, destination.path) == 0 else { throw ExplorerError.posix(errno, url: destination) }
                    return destination
                }
                throw ExplorerError.posix(code, url: destination)
            }
            throw ExplorerError(.alreadyExists, url: folder)
        }
        var info = stat()
        if lstat(final.path, &info) == 0 {
            var committed = JournalEntry(.committed)
            committed.folder = folder.path
            committed.name = final.lastPathComponent
            committed.devIno = info.identity
            committed.size = Int64(info.st_size)
            committed.mtimeNs = info.modificationNanoseconds
            journal?.append(committed)
        }
        success = true
        return final
    }
}
