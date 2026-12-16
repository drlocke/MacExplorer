import Foundation

/// The decision for one name conflict during a copy, move, restore or extract (OPS-059…OPS-063).
public enum ConflictResolution: String, Hashable, Codable, Sendable, CaseIterable {
    /// Replace the item in the destination (the replaced original goes to the Trash, OPS-G007).
    case replace
    /// Keep the existing item and skip the incoming one.
    case skip
    /// Keep both; the incoming item gets " (2)" before its extension (OPS-061).
    case keepBoth
    /// Merge two folders (never packages, OPS-062, OPS-119).
    case merge
    /// Stop the job; completed items stay.
    case cancel

    /// What collides.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        /// File onto file (packages count as files, OPS-119).
        case fileOntoFile
        /// Folder onto folder: merged.
        case folderOntoFolder
        /// File onto folder or folder onto file (OPS-063).
        case typeMismatch
    }

    /// The choices of the first dialog level: Replace or Skip for files (no Keep Both, OPS-059),
    /// Yes (merge) / Skip / Cancel for folders (OPS-062), Skip / Keep Both / Cancel for type
    /// mismatches (OPS-063; Replace across types only in the detailed dialog).
    public static func choices(for kind: Kind) -> [ConflictResolution] {
        switch kind {
        case .fileOntoFile: [.replace, .skip]
        case .folderOntoFolder: [.merge, .skip, .cancel]
        case .typeMismatch: [.skip, .keepBoth, .cancel]
        }
    }

    /// The decision of one row of the "File Conflicts" dialog (OPS-060, D-41): only the incoming
    /// box = replace; only the existing box = keep the existing file (skip); both = keep both;
    /// neither = skip.
    public static func fromDetailedDialog(keepIncoming: Bool, keepExisting: Bool) -> ConflictResolution {
        switch (keepIncoming, keepExisting) {
        case (true, false): .replace
        case (true, true): .keepBoth
        case (false, _): .skip
        }
    }
}

/// The standing answers of one job ("Do this for all current items", Let me decide, folder merge
/// setting) and the comparison rules of the conflict dialogs.
public struct ConflictPolicy: Hashable, Codable, Sendable {
    /// A standing answer for one conflict kind.
    public enum Standing: Hashable, Codable, Sendable {
        /// Ask the user (the default).
        case ask
        /// Apply this resolution to every further conflict of the kind.
        case always(ConflictResolution)
    }

    /// The standing answer for file conflicts.
    public var fileConflicts: Standing
    /// The standing answer for folder merges.
    public var folderMerges: Standing
    /// The standing answer for file/folder type mismatches.
    public var typeMismatches: Standing
    /// "Skip %lld files with the same date and size" (OPS-060).
    public var skipIdenticalFiles: Bool

    /// A policy.
    public init(fileConflicts: Standing = .ask, folderMerges: Standing = .ask, typeMismatches: Standing = .ask, skipIdenticalFiles: Bool = false) {
        self.fileConflicts = fileConflicts
        self.folderMerges = folderMerges
        self.typeMismatches = typeMismatches
        self.skipIdenticalFiles = skipIdenticalFiles
    }

    /// The policy a job starts with: folders merge silently while `view.hideFolderMergeConflicts`
    /// is on (default, OPS-062); file conflicts and type mismatches always ask.
    public init(settings: AppSettings) {
        self.init(folderMerges: settings.view.hideFolderMergeConflicts ? .always(.merge) : .ask)
    }

    /// The resolution for a conflict without asking, or `nil` when the user must decide.
    public func automaticResolution(for kind: ConflictResolution.Kind, identicalDateAndSize: Bool = false) -> ConflictResolution? {
        switch kind {
        case .fileOntoFile:
            if skipIdenticalFiles, identicalDateAndSize { return .skip }
            if case .always(let resolution) = fileConflicts { return resolution }
            return nil
        case .folderOntoFolder:
            if case .always(let resolution) = folderMerges { return resolution }
            return nil
        case .typeMismatch:
            if case .always(let resolution) = typeMismatches { return resolution }
            return nil
        }
    }

    /// Stores an answer given with "Do this for all current items" (or a first-level Replace /
    /// Skip for all remaining files). Resolutions that the kind does not offer are ignored.
    public mutating func applyToAll(_ resolution: ConflictResolution, for kind: ConflictResolution.Kind) {
        let allowed = ConflictResolution.choices(for: kind) + (kind == .fileOntoFile ? [.keepBoth] : [])
        guard allowed.contains(resolution), resolution != .cancel else { return }
        switch kind {
        case .fileOntoFile: fileConflicts = .always(resolution)
        case .folderOntoFolder: folderMerges = .always(resolution)
        case .typeMismatch: typeMismatches = .always(resolution)
        }
    }

    /// Whether two files have the same size and modification date within 1 s (2 s on FAT
    /// volumes, whose timestamps have a 2 s resolution), OPS-060.
    public static func haveSameDateAndSize(
        incomingSize: Int64?,
        existingSize: Int64?,
        incomingDate: Date?,
        existingDate: Date?,
        onFATVolume: Bool
    ) -> Bool {
        guard let incomingSize, let existingSize, incomingSize == existingSize,
              let incomingDate, let existingDate else { return false }
        return abs(incomingDate.timeIntervalSince(existingDate)) <= (onFATVolume ? 2 : 1)
    }

    /// The comparison shown in the detailed dialog: the newer date and the larger size are bold
    /// and announced as "newer" / "larger" (A11Y-G014).
    public struct Comparison: Hashable, Sendable {
        /// The incoming item has the newer modification date.
        public var incomingIsNewer: Bool
        /// The existing item has the newer modification date.
        public var existingIsNewer: Bool
        /// The incoming item is larger.
        public var incomingIsLarger: Bool
        /// The existing item is larger.
        public var existingIsLarger: Bool

        /// Compares the incoming and the existing item.
        public init(incomingSize: Int64?, existingSize: Int64?, incomingDate: Date?, existingDate: Date?) {
            if let incomingDate, let existingDate {
                incomingIsNewer = incomingDate > existingDate
                existingIsNewer = existingDate > incomingDate
            } else {
                incomingIsNewer = false
                existingIsNewer = false
            }
            if let incomingSize, let existingSize {
                incomingIsLarger = incomingSize > existingSize
                existingIsLarger = existingSize > incomingSize
            } else {
                incomingIsLarger = false
                existingIsLarger = false
            }
        }
    }

    /// The outcome counts of the detailed dialog's live summary.
    public struct Summary: Hashable, Sendable {
        /// Rows that replace the existing item.
        public var replaced = 0
        /// Rows that are skipped (neither box checked, D-41).
        public var skipped = 0
        /// Rows that keep both items.
        public var keptBoth = 0

        /// Counts the rows' resolutions.
        public init(resolutions: [ConflictResolution]) {
            for resolution in resolutions {
                switch resolution {
                case .replace: replaced += 1
                case .skip, .cancel: skipped += 1
                case .keepBoth: keptBoth += 1
                case .merge: break
                }
            }
        }
    }
}
