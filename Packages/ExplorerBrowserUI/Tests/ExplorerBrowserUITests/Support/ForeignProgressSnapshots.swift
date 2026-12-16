import Foundation
@testable import ExplorerFileSystem

/// Other apps' progress snapshots for tests (MAC-G051). `ForeignProgressMonitor.Snapshot` has
/// only an internal memberwise initializer, so this file imports ExplorerFileSystem with
/// `@testable`; it calls no `loc`, which would be ambiguous next to ExplorerFileSystem's own.
enum ForeignProgressSnapshots {
    /// A browser download (`NSProgressFileOperationKindDownloading`) or another app writing a file.
    static func snapshot(id: UUID = UUID(), file: URL, fraction: Double, isIndeterminate: Bool = false, description: String? = nil,
                         isCancellable: Bool = true, isPausable: Bool = false, downloading: Bool = true,
                         isFinished: Bool = false) -> ForeignProgressMonitor.Snapshot {
        ForeignProgressMonitor.Snapshot(
            id: id, fileURL: file, fraction: fraction, isIndeterminate: isIndeterminate, additionalDescription: description,
            isCancellable: isCancellable, isPausable: isPausable, kind: ProgressKind.file.rawValue,
            fileOperationKind: downloading ? Progress.FileOperationKind.downloading.rawValue : Progress.FileOperationKind.copying.rawValue,
            isOld: false, isFinished: isFinished
        )
    }
}
