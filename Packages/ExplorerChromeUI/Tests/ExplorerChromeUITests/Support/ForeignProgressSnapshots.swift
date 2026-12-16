import ExplorerFileSystem
import Foundation

/// Other apps' progress snapshots for tests (MAC-G051): a browser download
/// (`NSProgressFileOperationKindDownloading`) or another app writing a file. Kept in its own file:
/// ExplorerFileSystem is imported for its snapshot type only.
enum ForeignProgressSnapshots {
    static func snapshot(id: UUID = UUID(), file: URL, fraction: Double, isIndeterminate: Bool = false, description: String? = nil,
                         isCancellable: Bool = true, isPausable: Bool = false, isPaused: Bool = false, downloading: Bool = true,
                         isFinished: Bool = false) -> ForeignProgressMonitor.Snapshot {
        ForeignProgressMonitor.Snapshot(
            id: id, fileURL: file, fraction: fraction, isIndeterminate: isIndeterminate, additionalDescription: description,
            isCancellable: isCancellable, isPausable: isPausable, kind: ProgressKind.file.rawValue,
            fileOperationKind: downloading ? Progress.FileOperationKind.downloading.rawValue : Progress.FileOperationKind.copying.rawValue,
            isOld: false, isFinished: isFinished, isPaused: isPaused
        )
    }
}
