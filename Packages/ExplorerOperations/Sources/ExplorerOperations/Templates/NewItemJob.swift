import Darwin
import ExplorerCore
import Foundation

/// Creates a new item from a New ▸ template in a folder (OPS-096, OPS-097, OPS-098).
///
/// The item is written under a hidden temporary name, flushed and published with `RENAME_EXCL`
/// under the first free name ("New Text Document.txt", "New Text Document (2).txt"; Finder
/// style "New Text Document 2.txt"), so an existing item is never replaced (OPS-G005). User
/// templates are cloned (APFS) or copied with all metadata; folder templates recursively.
/// Undo moves the new item to the Trash (OPS-109).
public struct NewItemJob: OperationJob {
    public let template: NewItemTemplate
    /// The folder that receives the new item.
    public let destination: URL
    public let namingStyle: NameGenerator.Style
    private let now: @Sendable () -> Date

    public init(template: NewItemTemplate, destination: URL, namingStyle: NameGenerator.Style = .windows,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.template = template
        self.destination = destination
        self.namingStyle = namingStyle
        self.now = now
    }

    public var kind: FileOperationKind { .newDocument }

    public var initialProgress: OperationProgress {
        OperationProgress(kind: .newDocument, phase: .running, destinationName: FileNameCodec.displayName(of: destination),
                          totalItems: 1, totalBytes: 0, currentItemName: template.defaultName, startedAt: now())
    }

    public var involvedVolumeURLs: [URL] { [destination] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let progress = WriterProgress(initial: initialProgress, context: context, now: now)
        let io = WriterIOQueue(label: "newItem")
        let names = WriterTemporaryNames(jobID: context.jobID)
        let template = template
        let destination = destination
        let style = namingStyle
        do {
            try await context.checkpoint()
        } catch {
            progress.finish(cancelled: true)
            return OperationOutcome(wasCancelled: true)
        }
        let result = try await WriterRecovery.perform(context: context, item: destination) {
            try await io.run { try Self.create(template, in: destination, style: style, names: names) }
        }
        switch result {
        case .done(let created):
            progress.advance(items: 1, current: FileNameCodec.displayName(of: created))
            progress.finish(cancelled: false)
            let undo = UndoRecord(kind: .newDocument, items: [UndoRecord.Item(before: .absent, after: .path(WriterItemState.capture(created)))], date: now())
            return OperationOutcome(createdItems: [created], undo: undo)
        case .skipped(let failure):
            progress.finish(cancelled: false)
            return OperationOutcome(skippedItems: [destination], failures: [failure])
        case .cancelled:
            progress.finish(cancelled: true)
            return OperationOutcome(wasCancelled: true)
        }
    }

    /// Writes the item under a temporary name and publishes it under the first free name.
    static func create(_ template: NewItemTemplate, in folder: URL, style: NameGenerator.Style, names: WriterTemporaryNames) throws -> URL {
        let temporary = names.url(in: folder)
        switch template.source {
        case .builtIn(let type):
            try type.write(to: temporary)
        case .user(let source):
            try copyTemplate(source, to: temporary, isFolder: template.isFolder)
        }
        WriterPublishing.hide(temporary)
        let (base, pathExtension) = NameGenerator.split(template.defaultName, isFolder: template.isFolder)
        do {
            let candidates = WriterPublishing.numberedCandidates(base: base, pathExtension: pathExtension, style: style)
            let published = try WriterPublishing.publishExclusively(temporary, in: folder, candidates: candidates)
            // A copied template keeps its own dates otherwise; a new item is new.
            let date = Date()
            WriterPOSIX.setTimes(published, modification: date, access: date)
            var values = URLResourceValues()
            values.creationDate = date
            var url = published
            try? url.setResourceValues(values)
            return published
        } catch {
            WriterPOSIX.removeTree(temporary)
            throw error
        }
    }

    /// Clones or copies a template file or folder (`copyfile` with `COPYFILE_ALL`, clone first).
    static func copyTemplate(_ source: URL, to target: URL, isFolder: Bool) throws(ExplorerError) {
        // Symbolic links in the Templates folder stand for their targets.
        let resolved = URL(fileURLWithPath: (try? WriterPOSIX.realPath(source)) ?? source.path)
        var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE | COPYFILE_EXCL | COPYFILE_NOFOLLOW_SRC)
        if isFolder || (try? WriterPOSIX.status(resolved)).map(WriterPOSIX.isDirectory) == true {
            flags |= copyfile_flags_t(COPYFILE_RECURSIVE)
        }
        guard copyfile(resolved.path, target.path, nil, flags) == 0 else {
            let code = errno
            WriterPOSIX.removeTree(target)
            throw ExplorerError.posix(code, url: source)
        }
        // The template's quarantine does not make a new document "downloaded".
        try? WriterXattr.remove("com.apple.quarantine", from: target, followLinks: false)
    }
}
