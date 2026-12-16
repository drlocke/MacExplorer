import Darwin
import ExplorerCore
import Foundation

/// "Remove Properties and Personal Information" (PANE-129, `file.removeProperties`).
///
/// - ``Mode/copyWithAllRemoved``: a copy named with the duplicate style ("photo - Copy.jpg",
///   „photo - Kopie.jpg“) without embedded metadata (EXIF, GPS, XMP, IPTC for images; document
///   information for PDF; tags of audio and Office files) and without the macOS extras (Where
///   from, download date, quarantine, Finder comment, tags). The original stays unchanged.
/// - ``Mode/remove(_:)``: removes the chosen properties from the files themselves; several files
///   form one undo step.
public struct RemovePropertiesJob: OperationJob {
    public enum Mode: Hashable, Sendable {
        case copyWithAllRemoved
        case remove(Set<PropertyField>)
    }

    /// Properties a writer can remove, per format; the macOS extras apply to every file.
    public static let macOSExtras: Set<PropertyField> = [.whereFrom, .dateDownloaded, .quarantine, .finderComment, .tags]

    public let targets: [URL]
    public let mode: Mode
    public let namingStyle: NameGenerator.Style
    private let now: @Sendable () -> Date

    public init(targets: [URL], mode: Mode, namingStyle: NameGenerator.Style = .windows, now: @escaping @Sendable () -> Date = Date.init) {
        self.targets = targets
        self.mode = mode
        self.namingStyle = namingStyle
        self.now = now
    }

    /// The properties of an item that the sheet lists (only what a writer can remove).
    public static func removableFields(for url: URL) -> Set<PropertyField> {
        var fields = macOSExtras
        if let format = PropertyWriter.ContentFormat(url) {
            fields.formUnion(format.fields.subtracting([.orientation]))
        }
        return fields
    }

    /// The change that removes a property.
    static func removal(of field: PropertyField) -> PropertyChange? {
        switch field {
        case .tags: .tags([])
        case .finderComment: .finderComment(nil)
        case .rating: .rating(nil)
        case .quarantine: .quarantine(nil)
        case .whereFrom: .whereFrom(nil)
        case .dateDownloaded: .dateDownloaded(nil)
        case .title: .title(nil)
        case .subject: .subject(nil)
        case .authors: .authors([])
        case .keywords: .keywords([])
        case .categories: .categories([])
        case .dateTaken: .dateTaken(nil)
        case .location: .location(nil)
        case .cameraMaker: .cameraMaker(nil)
        case .cameraModel: .cameraModel(nil)
        case .cameraSerialNumber: .cameraSerialNumber(nil)
        case .artist: .artist([])
        case .album: .album(nil)
        case .albumArtist: .albumArtist(nil)
        case .year: .year(nil)
        case .track: .track(nil)
        case .genre: .genre(nil)
        case .composer: .composer([])
        case .hidden, .locked, .extensionHidden, .stationery, .excludedFromBackup, .pinned, .spotlightIndexing, .dateCreated, .dateModified,
             .orientation:
            nil
        }
    }

    public var kind: FileOperationKind {
        switch mode {
        case .copyWithAllRemoved: .duplicate
        case .remove: .writeProperties
        }
    }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: kind, phase: .running, sourceName: targets.first.map(FileNameCodec.displayName(of:)),
                          totalItems: targets.count, totalBytes: 0, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { targets }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        switch mode {
        case .remove(let fields):
            // One PropertyWriter job: per-file removals of the properties each file has.
            var outcome = OperationOutcome()
            var undoItems: [UndoRecord.Item] = []
            let progress = WriterProgress(initial: initialProgress, context: context, now: now)
            for target in targets {
                let changes = fields.intersection(Self.removableFields(for: target)).sorted { $0.rawValue < $1.rawValue }.compactMap(Self.removal(of:))
                guard !changes.isEmpty else {
                    progress.advance(items: 1)
                    continue
                }
                let job = PropertyWriteJob(targets: [target], changes: changes, now: now)
                let result = try await job.runItems(in: context, progress: progress)
                outcome.affectedItems += result.affectedItems
                outcome.skippedItems += result.skippedItems
                outcome.failures += result.failures
                undoItems += result.undo?.items ?? []
                if result.wasCancelled {
                    outcome.wasCancelled = true
                    break
                }
            }
            if !undoItems.isEmpty { outcome.undo = UndoRecord(kind: .writeProperties, items: undoItems, date: now()) }
            progress.finish(cancelled: outcome.wasCancelled)
            return outcome
        case .copyWithAllRemoved:
            return try await runCopies(in: context)
        }
    }

    private func runCopies(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "removeProperties")
        let names = WriterTemporaryNames(jobID: context.jobID)
        let style = namingStyle
        var created: [URL] = []
        var failures: [OperationFailure] = []
        var skipped: [URL] = []
        for target in targets {
            do {
                try await context.checkpoint()
            } catch {
                progress.finish(cancelled: true)
                return OperationOutcome(createdItems: created, skippedItems: skipped, failures: failures, undo: undo(created), wasCancelled: true)
            }
            progress.advance(current: FileNameCodec.displayName(of: target))
            let folder = target.deletingLastPathComponent()
            let result = try await WriterRecovery.perform(context: context, item: target) { () async throws -> URL in
                let temporary = names.url(in: folder).appendingPathExtension(target.pathExtension)
                do {
                    let stripped = try await PropertyWriter.writeStrippedCopy(of: target, to: temporary, io: io)
                    try await io.run {
                        if !stripped {
                            guard copyfile(target.path, temporary.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_SECURITY | COPYFILE_CLONE)) == 0 else {
                                throw ExplorerError.posix(errno, url: target)
                            }
                        }
                        for attribute in [FinderMetadataWriter.whereFromAttribute, FinderMetadataWriter.downloadedDateAttribute,
                                          FinderMetadataWriter.quarantineAttribute, FinderMetadataWriter.commentAttribute,
                                          "com.apple.metadata:_kMDItemUserTags", FinderMetadataWriter.ratingAttribute] {
                            try? WriterXattr.remove(attribute, from: temporary, followLinks: false)
                        }
                        WriterPublishing.hide(temporary)
                    }
                    let name = FileNameCodec.displayName(of: target)
                    return try await io.run {
                        try WriterPublishing.publishExclusively(temporary, in: folder,
                                                                candidates: NameGenerator(style: style).candidates(for: name, isFolder: false, strategy: .copySuffix))
                    }
                } catch {
                    WriterPOSIX.removeTree(temporary)
                    throw error
                }
            }
            switch result {
            case .done(let copy): created.append(copy)
            case .skipped(let failure):
                failures.append(failure)
                skipped.append(target)
            case .cancelled:
                progress.finish(cancelled: true)
                return OperationOutcome(createdItems: created, skippedItems: skipped, failures: failures, undo: undo(created), wasCancelled: true)
            }
            progress.advance(items: 1)
        }
        progress.finish(cancelled: false)
        return OperationOutcome(createdItems: created, skippedItems: skipped, failures: failures, undo: undo(created))
    }

    private func undo(_ created: [URL]) -> UndoRecord? {
        guard !created.isEmpty else { return nil }
        return UndoRecord(action: .changeProperties, kind: .duplicate,
                          items: created.map { UndoRecord.Item(before: .absent, after: .path(WriterItemState.capture($0))) }, date: now())
    }
}
