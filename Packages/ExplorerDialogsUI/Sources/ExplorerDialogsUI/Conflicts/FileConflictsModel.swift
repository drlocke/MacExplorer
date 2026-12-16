import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation
import Observation

/// The state of the "File Conflicts" dialog (OPS-060, A11Y-G014, D-41).
///
/// Windows semantics: no row is preselected; only the incoming box = replace, only the existing
/// box = keep the existing file, both = keep both (the incoming copy gets " (2)"), neither =
/// skip. Continue is always enabled. "Skip N files with the same date and size" skips pairs
/// whose sizes are equal and whose dates differ by at most 1 s (2 s on FAT).
@Observable
public final class FileConflictsModel {
    /// One conflict row.
    public struct Row: Hashable, Sendable, Identifiable {
        /// The row's position in the batch.
        public var id: Int
        /// The conflict.
        public var conflict: FileConflict
        /// The incoming ("Files from …") box.
        public var keepsIncoming = false
        /// The existing ("Files already in …") box.
        public var keepsExisting = false
        /// Same size and date (OPS-060 footer check box).
        public var isIdentical: Bool
        /// Which side is newer or larger (bold values, "newer"/"larger" in labels).
        public var comparison: ConflictPolicy.Comparison
    }

    /// Which side of a row.
    public nonisolated enum Side: String, Hashable, Sendable {
        /// The incoming file.
        case incoming
        /// The file already in the destination.
        case existing
    }

    /// The rows in batch order.
    public private(set) var rows: [Row]
    /// "Skip N files with the same date and size".
    public var skipsIdenticalFiles = false
    /// The folder the incoming files come from.
    public let sourceFolderName: String
    /// The destination folder.
    public let destinationFolderName: String

    /// A model for `conflicts` of `job`.
    public init(conflicts: [FileConflict], job: OperationProgress) {
        rows = conflicts.enumerated().map { index, conflict in
            Row(id: index, conflict: conflict, isIdentical: conflict.hasSameDateAndSize,
                comparison: ConflictPolicy.Comparison(incomingSize: conflict.sourceSize, existingSize: conflict.destinationSize,
                                                      incomingDate: conflict.sourceDateModified, existingDate: conflict.destinationDateModified))
        }
        sourceFolderName = ConflictTexts.sourceFolderName(of: conflicts, job: job)
        destinationFolderName = ConflictTexts.destinationFolderName(of: conflicts, job: job)
    }

    // MARK: Editing

    /// Checks or unchecks one box.
    public func set(_ side: Side, of row: Int, to on: Bool) {
        guard rows.indices.contains(row) else { return }
        switch side {
        case .incoming: rows[row].keepsIncoming = on
        case .existing: rows[row].keepsExisting = on
        }
    }

    /// Toggles one box.
    public func toggle(_ side: Side, of row: Int) {
        guard rows.indices.contains(row), isEditable(row) else { return }
        set(side, of: row, to: !isChecked(side, of: row))
    }

    /// Whether a box is checked.
    public func isChecked(_ side: Side, of row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        return side == .incoming ? rows[row].keepsIncoming : rows[row].keepsExisting
    }

    /// Whether a row can be changed (identical rows are skipped while the footer box is on).
    public func isEditable(_ row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        return !(skipsIdenticalFiles && rows[row].isIdentical)
    }

    /// The column header box ("Files from …"): checks the whole column unless it is fully
    /// checked, which unchecks it.
    public func toggleColumn(_ side: Side) {
        let checkAll = headerState(side) != .on
        for index in rows.indices where isEditable(index) {
            set(side, of: index, to: checkAll)
        }
    }

    /// The tri-state of a column header box (mixed when partially checked).
    public func headerState(_ side: Side) -> NSControl.StateValue {
        let editable = rows.indices.filter(isEditable)
        guard !editable.isEmpty else { return .off }
        let checked = editable.count { isChecked(side, of: $0) }
        if checked == 0 { return .off }
        return checked == editable.count ? .on : .mixed
    }

    // MARK: Results

    /// The number of rows with the same size and date.
    public var identicalCount: Int { rows.count { $0.isIdentical } }

    /// The resolution of one row.
    public func resolution(of row: Int) -> ConflictResolution {
        guard rows.indices.contains(row), isEditable(row) else { return .skip }
        return ConflictResolution.fromDetailedDialog(keepIncoming: rows[row].keepsIncoming, keepExisting: rows[row].keepsExisting)
    }

    /// The resolutions of every row, in batch order.
    public var resolutions: [ConflictResolution] { rows.indices.map(resolution(of:)) }

    /// The live counts.
    public var summary: ConflictPolicy.Summary { ConflictPolicy.Summary(resolutions: resolutions) }

    /// "3 of 12 files will be replaced, 2 kept, 7 skipped" (also the help of Continue).
    public var summaryText: String {
        let summary = summary
        return loc("ops.conflicts.summary \(summary.replaced) \(rows.count) \(summary.keptBoth) \(summary.skipped)")
    }

    /// The answer of Continue.
    public var answer: ConflictAnswer {
        ConflictAnswer(resolutions: resolutions, standing: [:], skipsIdenticalFiles: skipsIdenticalFiles)
    }

    // MARK: Texts

    /// "12 File Conflicts" / „12 Dateikonflikte“.
    public var title: String { loc("ops.conflicts.title \(rows.count)") }

    /// "Files from Documents".
    public var incomingHeader: String { loc("ops.conflicts.column.incoming \(sourceFolderName)") }

    /// "Files already in Downloads".
    public var existingHeader: String { loc("ops.conflicts.column.existing \(destinationFolderName)") }

    /// "Skip 2 files with the same date and size".
    public var skipIdenticalTitle: String { loc("ops.conflicts.skipIdentical \(identicalCount)") }

    /// The visible date of a side with "(newer)" appended when `marksComparisons` (Differentiate
    /// Without Colour or Increase Contrast, A11Y-G014).
    public func dateText(_ side: Side, of row: Int, formatter: DialogFormatter, marksComparisons: Bool) -> String {
        let item = rows[row]
        guard let date = side == .incoming ? item.conflict.sourceDateModified : item.conflict.destinationDateModified else { return "" }
        let text = formatter.date(date)
        let newer = side == .incoming ? item.comparison.incomingIsNewer : item.comparison.existingIsNewer
        return newer && marksComparisons ? loc("ops.conflicts.value.newer \(text)") : text
    }

    /// The visible size of a side with "(larger)" appended when `marksComparisons`.
    public func sizeText(_ side: Side, of row: Int, formatter: DialogFormatter, marksComparisons: Bool) -> String {
        let item = rows[row]
        guard let size = side == .incoming ? item.conflict.sourceSize : item.conflict.destinationSize else { return "" }
        let text = formatter.size(size)
        let larger = side == .incoming ? item.comparison.incomingIsLarger : item.comparison.existingIsLarger
        return larger && marksComparisons ? loc("ops.conflicts.value.larger \(text)") : text
    }

    /// Whether a side's date is the newer one (drawn bold).
    public func isNewer(_ side: Side, of row: Int) -> Bool {
        side == .incoming ? rows[row].comparison.incomingIsNewer : rows[row].comparison.existingIsNewer
    }

    /// Whether a side's size is the larger one (drawn bold).
    public func isLarger(_ side: Side, of row: Int) -> Bool {
        side == .incoming ? rows[row].comparison.incomingIsLarger : rows[row].comparison.existingIsLarger
    }

    /// The self-contained check-box label (A11Y-G014): "Keep report.docx from “Documents”,
    /// 14 kilobytes, modified …, newer".
    public func accessibilityLabel(_ side: Side, of row: Int, formatter: DialogFormatter) -> String {
        let item = rows[row]
        let conflict = item.conflict
        let isIncoming = side == .incoming
        let folder = isIncoming ? sourceFolderName : destinationFolderName
        var parts = [isIncoming ? loc("ops.conflicts.keep.incoming \(conflict.sourceName) \(folder)")
                                : loc("ops.conflicts.keep.existing \(conflict.sourceName) \(folder)")]
        if let size = isIncoming ? conflict.sourceSize : conflict.destinationSize { parts.append(formatter.spokenSize(size)) }
        if let date = isIncoming ? conflict.sourceDateModified : conflict.destinationDateModified {
            parts.append(loc("ops.conflict.detail.modified \(formatter.spokenDate(date))"))
        }
        if isNewer(side, of: row) { parts.append(loc("accessibility.conflicts.newer")) }
        if isLarger(side, of: row) { parts.append(loc("accessibility.conflicts.larger")) }
        return parts.joined(separator: ", ")
    }

    /// The URL shown on a side (tooltip with the full path, double-click opens it).
    public func url(_ side: Side, of row: Int) -> URL {
        side == .incoming ? rows[row].conflict.source : rows[row].conflict.destination
    }
}
