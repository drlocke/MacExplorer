import Darwin
import ExplorerCore
import Foundation

/// Extracts an archive or some of its entries (DEV-081, DEV-083, DEV-084, DEV-085, DEV-090,
/// DEV-091, DEV-093) through the `ArchiveReading` service (ExplorerFileSystem's `ArchiveReader`,
/// injected; ExplorerOperations never imports ExplorerFileSystem).
///
/// - ZIP entries are streamed one by one into the destination with per-entry conflict
///   resolution (Replace moves the existing item to the Trash, OPS-G007), pause and cancel
///   between chunks, the zip-slip guard of `ArchivePathSanitizer` plus a `realpath` check of
///   every parent, a size guard per entry, the archive's quarantine on every item, and the
///   `__MACOSX/._name` AppleDouble entries merged back into the extracted items.
/// - Other formats are extracted by the reader into a hidden staging folder on the destination
///   volume and then moved into place with the same conflict handling.
///
/// Encrypted entries ask for the password through the recovery flow (see
/// ``ArchivePasswordStore``); encrypted 7z and RAR archives fail with "encrypted with a method
/// MacExplorer can't open". An archive that is only in the cloud is downloaded first (DEV-067).
/// Cancel removes partially written files. Undo moves the extracted
/// items to the Trash and puts replaced items back.
public struct ExtractJob: OperationJob {
    /// Where the entries go.
    public enum Destination: Hashable, Sendable {
        /// Extract All into this folder, created when missing (DEV-083).
        case folder(URL)
        /// Extract Here: directly into this folder (DEV-084).
        case here(URL)
        /// Extract to “Name”: a new folder named after the archive inside this folder, with the
        /// unique-name rule ("Name (2)", DEV-084).
        case newFolderNamedAfterArchive(in: URL)

        /// The folder that contains the extracted items or their new folder.
        public var folder: URL {
            switch self {
            case .folder(let url), .here(let url), .newFolderNamedAfterArchive(let url): url
            }
        }
    }

    public let archive: URL
    public let destination: Destination
    /// The entries to extract (paths inside the archive; folders include their contents), `nil`
    /// for everything (copy out of an archive, DEV-081).
    public let entries: [String]?
    /// The folder inside the archive the entries are relative to ("docs" when copying from
    /// `Archive.zip/docs`); its prefix is removed from the extracted paths.
    public let innerFolder: String
    /// "Show extracted files when complete" (DEV-083): the model opens ``folderToShow(after:)``
    /// in a new tab after the job.
    public let showsExtractedFilesWhenComplete: Bool
    /// The user already confirmed "“X” would expand to … Extract anyway?" (DEV-090).
    public let expansionConfirmed: Bool
    public let namingStyle: NameGenerator.Style
    private let reader: any ArchiveReading
    private let passwords: ArchivePasswordStore
    private let trash: any ReplacedItemTrash
    private let ubiquity: (any UbiquityInfoProviding)?
    private let capacity: @Sendable (URL) -> Int64?
    private let now: @Sendable () -> Date

    public init(
        archive: URL,
        destination: Destination,
        entries: [String]? = nil,
        innerFolder: String = "",
        showsExtractedFilesWhenComplete: Bool = false,
        expansionConfirmed: Bool = false,
        namingStyle: NameGenerator.Style = .windows,
        reader: any ArchiveReading,
        passwords: ArchivePasswordStore,
        trash: any ReplacedItemTrash,
        ubiquity: (any UbiquityInfoProviding)? = nil,
        capacity: @escaping @Sendable (URL) -> Int64? = ExtractJob.availableCapacity,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.archive = archive
        self.destination = destination
        self.entries = entries
        self.innerFolder = innerFolder.split(separator: "/").joined(separator: "/")
        self.showsExtractedFilesWhenComplete = showsExtractedFilesWhenComplete
        self.expansionConfirmed = expansionConfirmed
        self.namingStyle = namingStyle
        self.reader = reader
        self.passwords = passwords
        self.trash = trash
        self.ubiquity = ubiquity
        self.capacity = capacity
        self.now = now
    }

    /// The folder Extract All proposes: `<parent>/<archive name without extension>`, both
    /// extensions stripped for `.tar.gz` & co. (DEV-083).
    public static func defaultDestination(for archive: URL) -> URL {
        let name = NameGenerator.archiveBaseName(FileNameCodec.displayName(of: archive))
        return FileNameCodec.appending(displayName: name, to: archive.deletingLastPathComponent(), isDirectory: true)
    }

    /// The free space of the volume of `url` (`volumeAvailableCapacityForImportantUsageKey`).
    public static let availableCapacity: @Sendable (URL) -> Int64? = { url in
        var probe = url
        for _ in 0..<64 {
            if let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) {
                if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
                if let available = values.volumeAvailableCapacity { return Int64(available) }
            }
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        return nil
    }

    /// The folder to open after the job ("Show extracted files when complete", DEV-083): the new
    /// folder of Extract All and Extract to “Name”, otherwise the destination folder.
    public func folderToShow(after outcome: OperationOutcome) -> URL {
        switch destination {
        case .folder(let url): url
        case .here(let url): url
        case .newFolderNamedAfterArchive(let parent): outcome.createdItems.first ?? parent
        }
    }

    public var kind: FileOperationKind { .extract }

    public var initialProgress: OperationProgress {
        let destinationName: String = switch destination {
        case .folder(let url), .here(let url), .newFolderNamedAfterArchive(let url): FileNameCodec.displayName(of: url)
        }
        return OperationProgress(kind: .extract, phase: .discovering, sourceName: FileNameCodec.displayName(of: archive),
                                 destinationName: destinationName, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [archive, destination.folder] }

    // MARK: Pre-flight

    /// The zip-bomb check of DEV-090 before the job is queued: `nil` when the archive can be
    /// extracted without asking, otherwise the assessment for "“X” would expand to …".
    public func expansionAssessment() async throws -> ArchivePathSanitizer.ExpansionAssessment? {
        let contents = try await reader.contents(of: archive, password: passwords.password(for: archive))
        let selected = select(contents.entries)
        return assess(selected, contents: contents)
    }

    /// The question text of an expansion assessment ("“X” would expand to 2.40 TB. Extract anyway?").
    public func expansionQuestion(_ assessment: ArchivePathSanitizer.ExpansionAssessment, formatter: SizeFormatter = SizeFormatter()) -> String {
        ArchivePathSanitizer.expansionWarning(archiveName: FileNameCodec.displayName(of: archive),
                                              formattedSize: formatter.string(fromByteCount: Int64(clamping: assessment.uncompressedTotal)))
    }

    func assess(_ entries: [ArchiveEntry], contents: ArchiveContents) -> ArchivePathSanitizer.ExpansionAssessment? {
        var total: UInt64 = 0
        for entry in entries where !entry.isDirectory {
            guard let size = entry.size else { return nil }
            total = total.addingReportingOverflow(UInt64(max(size, 0))).overflow ? .max : total + UInt64(max(size, 0))
        }
        let archiveSize = (try? WriterPOSIX.status(archive)).map { UInt64($0.st_size) } ?? 0
        let compressed = contents.compressedSize.map { UInt64(max($0, 0)) } ?? archiveSize
        let assessment = ArchivePathSanitizer.assessExpansion(
            uncompressedTotal: total, compressedTotal: max(compressed, 1),
            availableCapacity: capacity(destination.folder).map { UInt64(max($0, 0)) }
        )
        return assessment.needsConfirmation ? assessment : nil
    }

    /// The entries of the selection (folders with their contents), metadata entries excluded
    /// from the items but kept for the merge.
    func select(_ all: [ArchiveEntry]) -> [ArchiveEntry] {
        guard let entries else { return all }
        let selected = Set(entries.map { $0.split(separator: "/").joined(separator: "/") })
        return all.filter { entry in
            let path = entry.path.split(separator: "/").joined(separator: "/")
            if selected.contains(path) { return true }
            return selected.contains { path.hasPrefix($0 + "/") }
                || AppleDouble.describedPath(of: path).map { described in selected.contains { described == $0 || described.hasPrefix($0 + "/") } } == true
        }
    }

    /// The path of an entry below the destination (the inner folder removed); `nil` for the
    /// inner folder itself and entries outside it.
    func relativePath(of entryPath: String) -> String? {
        let path = entryPath.split(separator: "/").joined(separator: "/")
        guard !innerFolder.isEmpty else { return path.isEmpty ? nil : path }
        guard path.hasPrefix(innerFolder + "/") else { return nil }
        return String(path.dropFirst(innerFolder.count + 1))
    }

    // MARK: Run

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let session = ExtractSession(job: self, context: context, progress: progress)
        do {
            let outcome = try await session.run()
            progress.finish(cancelled: outcome.wasCancelled)
            return outcome
        } catch {
            progress.setPhase(.failed)
            throw error
        }
    }

    // Accessors for the session.
    var sessionReader: any ArchiveReading { reader }
    var sessionUbiquity: (any UbiquityInfoProviding)? { ubiquity }
    var sessionPasswords: ArchivePasswordStore { passwords }
    var sessionTrash: any ReplacedItemTrash { trash }
    var sessionNow: @Sendable () -> Date { now }
}
