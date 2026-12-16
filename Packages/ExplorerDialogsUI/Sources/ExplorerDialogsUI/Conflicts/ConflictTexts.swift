import ExplorerCore
import ExplorerOperations
import Foundation

/// Texts shared by the conflict dialogs (OPS-059, OPS-060, OPS-062, OPS-063, A11Y-G013,
/// A11Y-G014).
public nonisolated enum ConflictTexts {
    /// The display name of the folder the incoming items come from.
    public static func sourceFolderName(of conflicts: [FileConflict], job: OperationProgress) -> String {
        if let first = conflicts.first { return FileNameCodec.displayName(of: first.source.deletingLastPathComponent()) }
        return job.sourceName ?? ""
    }

    /// The display name of the destination folder.
    public static func destinationFolderName(of conflicts: [FileConflict], job: OperationProgress) -> String {
        if let first = conflicts.first { return FileNameCodec.displayName(of: first.destination.deletingLastPathComponent()) }
        return job.destinationName ?? ""
    }

    /// "14.0 KB, modified 03.03.2026 10:02, from “Documents”" (visible secondary line).
    public static func detail(size: Int64?, date: Date?, folder: String, isIncoming: Bool, formatter: DialogFormatter) -> String {
        var parts: [String] = []
        if let size { parts.append(formatter.size(size)) }
        if let date { parts.append(loc("ops.conflict.detail.modified \(formatter.date(date))")) }
        parts.append(isIncoming ? loc("ops.conflict.detail.from \(folder)") : loc("ops.conflict.detail.in \(folder)"))
        return parts.joined(separator: ", ")
    }

    /// "report.docx, 14 kilobytes, modified March 3, 2026 at 10:02 AM, from “Documents”"
    /// (VoiceOver help, A11Y-G013).
    public static func spokenDetail(name: String, size: Int64?, date: Date?, folder: String, isIncoming: Bool, formatter: DialogFormatter) -> String {
        var parts = [name]
        if let size { parts.append(formatter.spokenSize(size)) }
        if let date { parts.append(loc("ops.conflict.detail.modified \(formatter.spokenDate(date))")) }
        parts.append(isIncoming ? loc("ops.conflict.detail.from \(folder)") : loc("ops.conflict.detail.in \(folder)"))
        return parts.joined(separator: ", ")
    }

    /// The ranges of the quoted folder names in a job headline, for folder links: the first
    /// occurrence of `source` and the last of `destination`.
    public static func linkRanges(in headline: String, source: String?, destination: String?) -> (source: NSRange?, destination: NSRange?) {
        let text = headline as NSString
        var sourceRange: NSRange?
        var destinationRange: NSRange?
        if let source, !source.isEmpty {
            let range = text.range(of: source)
            if range.location != NSNotFound { sourceRange = range }
        }
        if let destination, !destination.isEmpty {
            let range = text.range(of: destination, options: .backwards)
            if range.location != NSNotFound, range != sourceRange { destinationRange = range }
        }
        return (sourceRange, destinationRange)
    }
}
