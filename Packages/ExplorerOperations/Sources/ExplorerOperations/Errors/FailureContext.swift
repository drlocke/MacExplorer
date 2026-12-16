import ExplorerCore
import Foundation

/// The phase of a file-system call that failed (OPS-G029): the same `errno` means different
/// things when reading source data, reading metadata or writing the destination.
public enum IOPhase: String, Hashable, Codable, Sendable, CaseIterable {
    /// Reading the data of a source file (`read`, the data part of `copyfile`).
    case sourceDataRead
    /// `open`, `fstat`, `readdir`, `getattrlistbulk`, `readlink`, `getxattr` on a source.
    case sourceMetadataRead
    /// Writing data into the destination.
    case destinationWrite
    /// Flushing the destination (`fsync`, `F_FULLFSYNC`).
    case destinationFlush
    /// Writing metadata (times, flags, extended attributes) on the destination.
    case destinationMetadata
    /// Creating an item (temp file, folder, link).
    case create
    /// Renaming or publishing an item.
    case rename
    /// Deleting an item.
    case delete
    /// Moving an item to the Trash.
    case trash
    /// Anything else.
    case other

    /// Whether the phase reads the source (as opposed to writing the destination).
    public var isSourceSide: Bool { self == .sourceDataRead || self == .sourceMetadataRead }
}

/// Where and how an ``OperationFailure`` happened. The dialog texts of `FailurePresentation`
/// (OPS-065 … OPS-074, OPS-G030 … OPS-G033) depend on it.
public struct FailureContext: Hashable, Sendable {
    /// Whether the failing item is the source or the destination of the operation.
    public enum Role: String, Hashable, Codable, Sendable {
        case source
        case destination
    }

    /// Situations that have their own message but no error class of their own.
    public enum Special: String, Hashable, Codable, Sendable {
        /// "The source and destination file names are the same." (OPS-064)
        case sameSourceAndDestination
        /// "The destination folder is a subfolder of the source folder." (OPS-064)
        case destinationInsideSource
        /// An undo failed because the items are in a drop box (NAV-G025).
        case undoInDropBox
        /// macOS App Management refused a change of an app bundle (OPS-066): "MacExplorer was
        /// prevented from modifying apps on your Mac." with [Open Privacy & Security Settings].
        case appManagementDenied
    }

    public var phase: IOPhase
    public var role: Role?
    /// The job kind (verb variants of the unexpected-error text, OPS-074).
    public var operation: FileOperationKind?
    /// The item is a folder (Folder Access Denied, Folder In Use).
    public var isFolder: Bool
    /// The volume involved ("The volume “IMG” is read-only.", "“IMG” was disconnected.").
    public var volumeName: String?
    /// The volume's `statfs` type (`ntfs` adds the NTFS informative text, OPS-071).
    public var fileSystemType: String?
    /// The folder the item was in ("This is no longer located in “%@”.", OPS-070).
    public var containingFolderName: String?
    /// The space needed ("%@ is needed to copy these items.", OPS-069).
    public var requiredBytes: Int64?
    /// The app that holds the file open (OPS-067).
    public var processName: String?
    /// The cloud provider ("OneDrive", "iCloud Drive", OPS-G026).
    public var providerName: String?
    /// Automatic attempts made so far (OPS-G033).
    public var attempts: Int
    /// The byte offset of a read failure (More details, OPS-G030).
    public var failureOffset: Int64?
    public var special: Special?

    public init(
        phase: IOPhase = .other,
        role: Role? = nil,
        operation: FileOperationKind? = nil,
        isFolder: Bool = false,
        volumeName: String? = nil,
        fileSystemType: String? = nil,
        containingFolderName: String? = nil,
        requiredBytes: Int64? = nil,
        processName: String? = nil,
        providerName: String? = nil,
        attempts: Int = 0,
        failureOffset: Int64? = nil,
        special: Special? = nil
    ) {
        self.phase = phase
        self.role = role
        self.operation = operation
        self.isFolder = isFolder
        self.volumeName = volumeName
        self.fileSystemType = fileSystemType
        self.containingFolderName = containingFolderName
        self.requiredBytes = requiredBytes
        self.processName = processName
        self.providerName = providerName
        self.attempts = attempts
        self.failureOffset = failureOffset
        self.special = special
    }
}
