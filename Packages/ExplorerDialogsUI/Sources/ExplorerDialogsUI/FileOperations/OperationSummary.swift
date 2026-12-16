import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The end-of-operation summary of a job with skipped, failed or noteworthy items (OPS-G034):
/// "2 items couldn't be copied" and a table Name · Folder · Reason.
public nonisolated struct OperationSummary: Hashable, Sendable {
    /// One row of the table.
    public struct Entry: Hashable, Sendable {
        /// The item's display name.
        public var name: String
        /// The folder the item is in (display name).
        public var folder: String
        /// The full path, when known.
        public var path: String?
        /// Why the item was not processed.
        public var reason: String
        /// The POSIX error number, when known (report).
        public var errorCode: Int32?
        /// A read, write or device error (the summary offers Open Disk Utility).
        public var isMediaError: Bool
    }

    /// The job.
    public var jobID: UUID
    /// "2 items couldn't be copied", `nil` when only notes are shown.
    public var title: String?
    /// The skipped and failed items.
    public var entries: [Entry]
    /// Further lines (may be incomplete, renamed by the provider, administrator rights used …).
    public var notes: [String]
    /// The volume of a media error ("Select “IMG” and click First Aid.").
    public var mediaVolumeName: String?
    /// The items that could not be uploaded after the job (OPS-G025): the table lists them
    /// behind [Show List], with the provider's message as the reason.
    public var uploadFailureCount = 0

    /// Whether the summary has anything to show.
    public var isEmpty: Bool { entries.isEmpty && notes.isEmpty }

    /// Whether Open Disk Utility is offered.
    public var offersDiskUtility: Bool { entries.contains(where: \.isMediaError) }

    /// The URLs of the entries that have a path ("Show in MacExplorer").
    public var itemURLs: [URL] { entries.compactMap { $0.path.map { URL(filePath: $0) } } }

    /// The summary of a finished job, `nil` when it ended cleanly.
    public init?(state: OperationJobState) {
        guard state.isFinished else { return nil }
        jobID = state.id
        var entries: [Entry] = []
        var covered: Set<String> = []
        var media: String?
        var failures = state.outcome?.failures ?? []
        if let failure = state.failure, failure.error.kind != .cancelled { failures.append(failure) }
        for failure in failures {
            let url = failure.item ?? failure.error.url
            let path = url?.path(percentEncoded: false)
            if let path { covered.insert(path) }
            let isMedia = Self.isMediaError(failure.error.kind)
            if isMedia, media == nil { media = failure.context?.volumeName }
            entries.append(Entry(
                name: url.map { FileNameCodec.displayName(of: $0) } ?? failure.error.displayItemName ?? "",
                folder: url.map { FileNameCodec.displayName(of: $0.deletingLastPathComponent()) } ?? "",
                path: path, reason: failure.error.message, errorCode: failure.error.posixCode, isMediaError: isMedia
            ))
        }
        for url in state.outcome?.skippedItems ?? [] {
            let path = url.path(percentEncoded: false)
            guard !covered.contains(path) else { continue }
            covered.insert(path)
            entries.append(Entry(name: FileNameCodec.displayName(of: url), folder: FileNameCodec.displayName(of: url.deletingLastPathComponent()),
                                 path: path, reason: loc("ops.summary.skipped"), errorCode: nil, isMediaError: false))
        }
        let jobEntries = entries.count
        // Items the provider could not upload after the job (OPS-G025), each with its message.
        for failure in state.uploadFailures {
            let path = failure.url.path(percentEncoded: false)
            guard covered.insert(path).inserted else { continue }
            entries.append(Entry(name: FileNameCodec.displayName(of: failure.url),
                                 folder: FileNameCodec.displayName(of: failure.url.deletingLastPathComponent()),
                                 path: path, reason: failure.message, errorCode: nil, isMediaError: false))
        }
        uploadFailureCount = entries.count - jobEntries
        self.entries = entries
        notes = state.summaryLines
        mediaVolumeName = media
        if jobEntries > 0 {
            title = Self.title(count: jobEntries, kind: state.progress.kind)
            if uploadFailureCount > 0 { notes.insert(CloudUploadMonitor.failureSummary(count: uploadFailureCount), at: 0) }
        } else if uploadFailureCount > 0 {
            title = CloudUploadMonitor.failureSummary(count: uploadFailureCount)
        } else {
            title = nil
        }
        if self.entries.isEmpty, notes.isEmpty { return nil }
    }

    /// Whether the table starts hidden behind [Show List]: the summary reports only items that
    /// could not be uploaded after an otherwise finished job (OPS-G025).
    public var listsUploadFailuresOnly: Bool { uploadFailureCount > 0 && uploadFailureCount == entries.count }

    /// The summary of a journaled operation (OPS-G034: after a crash the summary is rebuilt
    /// from the journal's skipped records), `nil` when nothing was skipped.
    public init?(journalHeader header: JournalHeader, entries records: [JournalEntry]) {
        let skipped = records.filter { $0.type == .skipped }
        var entries: [Entry] = []
        var covered: Set<String> = []
        for record in skipped {
            guard let path = record.item, covered.insert(path).inserted else { continue }
            let url = URL(filePath: path)
            let reason = record.reason.flatMap { $0.isEmpty ? nil : $0 } ?? loc("ops.summary.skipped")
            entries.append(Entry(name: FileNameCodec.displayName(of: url), folder: FileNameCodec.displayName(of: url.deletingLastPathComponent()),
                                 path: path, reason: reason, errorCode: nil, isMediaError: false))
        }
        guard !entries.isEmpty else { return nil }
        jobID = header.operationID
        self.entries = entries
        notes = []
        mediaVolumeName = nil
        title = Self.title(count: entries.count, kind: header.kind)
    }

    /// The summary of a journal read back at launch.
    public init?(journal: ParsedJournal) {
        self.init(journalHeader: journal.header, entries: journal.entries)
    }

    /// "%lld items couldn't be copied" with the verb of the job kind.
    public static func title(count: Int, kind: FileOperationKind) -> String {
        switch OperationAnnouncements.Verb(kind) {
        case .copy: loc("ops.summary.notCopied \(count)")
        case .move: loc("ops.summary.notMoved \(count)")
        case .trash: loc("ops.summary.notTrashed \(count)")
        case .delete: loc("ops.summary.notDeleted \(count)")
        case .compress, .extract, .restore, .other: loc("ops.summary.notProcessed \(count)")
        }
    }

    static func isMediaError(_ kind: ExplorerError.Kind) -> Bool {
        switch kind {
        case .readFailed, .corrupt, .writeFailed, .deviceError: true
        default: false
        }
    }

    // MARK: Copy List and Save Report…

    /// The rows as tab-separated text (Copy List; `rows` limits it to the selected rows).
    public func listText(rows: IndexSet? = nil) -> String {
        let selected = rows.map { indexes in entries.enumerated().filter { indexes.contains($0.offset) }.map(\.element) } ?? entries
        var lines = [[loc("ops.summary.column.name"), loc("ops.summary.column.folder"),
                      loc("ops.summary.column.reason")].joined(separator: "\t")]
        lines += selected.map { [$0.name, $0.folder, $0.reason].joined(separator: "\t") }
        lines += notes
        return lines.joined(separator: "\n")
    }

    /// A report file's contents (Save Report…): CSV with paths, reasons, error numbers and the
    /// operation id, or plain text.
    public func report(asCSV: Bool) -> String {
        if asCSV {
            var lines = ["name,path,reason,errno,operation"]
            for entry in entries {
                let fields = [entry.name, entry.path ?? "", entry.reason, entry.errorCode.map { String($0) } ?? "", jobID.uuidString]
                lines.append(fields.map(Self.csvField).joined(separator: ","))
            }
            for note in notes {
                lines.append(["", "", note, "", jobID.uuidString].map(Self.csvField).joined(separator: ","))
            }
            return lines.joined(separator: "\r\n") + "\r\n"
        }
        var lines: [String] = []
        if let title { lines.append(title) }
        for entry in entries {
            var line = "\(entry.path ?? entry.name)\t\(entry.reason)"
            if let code = entry.errorCode { line += "\t\(code)" }
            lines.append(line)
        }
        lines += notes
        lines.append(loc("ops.summary.operationID \(jobID.uuidString)"))
        return lines.joined(separator: "\n") + "\n"
    }

    /// A CSV field quoted per RFC 4180.
    static func csvField(_ text: String) -> String {
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
