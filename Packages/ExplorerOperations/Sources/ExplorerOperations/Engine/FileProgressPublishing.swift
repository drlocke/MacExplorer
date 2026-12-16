import ExplorerCore
import Foundation

/// A published progress of one arriving item.
public protocol PublishedFileProgress: Sendable {
    /// Updates the completed byte count.
    func update(completedBytes: Int64)
    /// Ends the publication.
    func unpublish()
}

/// Publishes file progress so that Finder and other apps show a progress bar with a cancel
/// button on items MacExplorer is copying or moving (OPS-051).
public protocol FileProgressPublishing: Sendable {
    /// Publishes a progress for the top-level destination item `fileURL`. `cancel` runs when
    /// another app cancels it.
    func publish(fileURL: URL, totalBytes: Int64, isMove: Bool, cancel: @escaping @Sendable () -> Void) -> any PublishedFileProgress
}

/// Foundation `Progress` with `kind = .file`, `fileOperationKind` `.copying`/`.moving` and the
/// destination as `fileURL`, published with `publish()`.
public struct SystemFileProgressPublisher: FileProgressPublishing {
    /// The file operation kind of moves (Foundation names only copying, duplicating, uploading,
    /// downloading, receiving and decompressing).
    public static let movingKind = Progress.FileOperationKind(rawValue: "NSProgressFileOperationKindMoving")

    public init() {}

    public func publish(fileURL: URL, totalBytes: Int64, isMove: Bool, cancel: @escaping @Sendable () -> Void) -> any PublishedFileProgress {
        let progress = Progress(parent: nil, userInfo: [.fileURLKey: fileURL])
        progress.kind = .file
        progress.fileOperationKind = isMove ? Self.movingKind : .copying
        progress.totalUnitCount = max(totalBytes, 1)
        progress.isCancellable = true
        progress.isPausable = false
        progress.cancellationHandler = cancel
        progress.publish()
        return SystemPublishedFileProgress(progress: progress)
    }
}

final class SystemPublishedFileProgress: PublishedFileProgress {
    private let progress: Progress

    init(progress: Progress) {
        self.progress = progress
    }

    func update(completedBytes: Int64) {
        progress.completedUnitCount = min(completedBytes, progress.totalUnitCount)
    }

    func unpublish() {
        progress.unpublish()
    }
}

/// Publishes nothing (background jobs, tests that do not look at it).
public struct NoFileProgressPublisher: FileProgressPublishing {
    public init() {}

    public func publish(fileURL: URL, totalBytes: Int64, isMove: Bool, cancel: @escaping @Sendable () -> Void) -> any PublishedFileProgress {
        NoPublishedFileProgress()
    }
}

struct NoPublishedFileProgress: PublishedFileProgress {
    func update(completedBytes: Int64) {}
    func unpublish() {}
}
