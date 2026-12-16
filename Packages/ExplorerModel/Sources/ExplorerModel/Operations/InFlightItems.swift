import ExplorerCore
import ExplorerOperations
import Foundation
import Observation

/// The items running transfers are writing (OPS-G005): the engine fills a hidden temp and
/// publishes it under its final name only when it is complete, so the destination's listing
/// does not show the item while it is copied. Destination views show a dimmed synthetic row
/// with the final name and a progress ring for every top-level item in flight instead; it is
/// replaced by the real item once that is published (the same identity) and goes when the job
/// ends.
///
/// Rows come from copies, cross-volume moves and transfers with explicit names; a move within a
/// volume is an instant rename and gets none. `FolderContents` merges the rows of its folder.
@Observable
public final class InFlightItems {
    /// One item in flight.
    public struct Entry: Hashable, Sendable {
        /// The synthetic item under its final name.
        public var item: FileItem
        /// The job that writes it.
        public var jobID: UUID
    }

    /// The rows by folder (canonical path).
    public private(set) var entries: [String: [ItemID: Entry]] = [:]
    /// The progress of each job with rows (0…1; `nil` while unknown).
    public private(set) var fractions: [UUID: Double] = [:]

    @ObservationIgnored private unowned let app: AppModel
    /// A change of a folder's rows: rows came or went (the folder arranges again), or only their
    /// progress moved (the rows are drawn again).
    public struct Change: Sendable {
        /// The canonical folder path.
        public var folder: String
        /// Rows came or went.
        public var rowsChanged: Bool
        /// The rows of the folder now.
        public var ids: [ItemID]
    }

    @ObservationIgnored private let observers = ObserverList<Change>()
    @ObservationIgnored private var foldersByJob: [UUID: Set<String>] = [:]

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Reading

    /// The synthetic rows of a folder.
    public func items(in folder: URL) -> [FileItem] {
        guard let rows = entries[Self.key(folder)] else { return [] }
        return rows.values.map(\.item)
    }

    /// Whether an item is a synthetic row of an item in flight (dimmed, with a progress ring).
    public func isInFlight(_ id: ItemID) -> Bool { job(of: id) != nil }

    /// The progress ring of a synthetic row: the job's fraction (0 while unknown); `nil` for
    /// items that are not in flight.
    public func progress(of id: ItemID) -> Double? {
        guard let job = job(of: id) else { return nil }
        return fractions[job] ?? 0
    }

    /// Observes changes of the rows.
    public func addObserver(_ handler: @escaping (Change) -> Void) -> ObserverToken {
        observers.add(handler)
    }

    private func send(_ folder: String, rowsChanged: Bool) {
        observers.send(Change(folder: folder, rowsChanged: rowsChanged, ids: entries[folder].map { Array($0.keys) } ?? []))
    }

    /// The canonical key of a folder.
    nonisolated static func key(_ folder: URL) -> String { Location.canonicalPath(folder.modelPath) }

    private func job(of id: ItemID) -> UUID? {
        let folder = Self.key(URL(filePath: id.rawValue).deletingLastPathComponent())
        return entries[folder]?[id]?.jobID
    }

    // MARK: Jobs

    /// A job was submitted: the top-level items it will write get their rows.
    func jobSubmitted(_ id: UUID, intent: FileOperationIntent, sourceItems: (URL) -> FileItem?) {
        var targets: [(source: URL, folder: URL, name: String)] = []
        switch intent {
        case .copy(let sources, let destination):
            targets = sources.map { ($0, destination, $0.lastPathComponent) }
        case .move(let sources, let destination):
            targets = sources.filter { !isSameVolume($0, destination) }.map { ($0, destination, $0.lastPathComponent) }
        case .transfer(let mode, let items):
            targets = items.compactMap { item in
                if mode == .move, isSameVolume(item.source, item.destinationFolder) { return nil }
                // A copy into the source's own folder gets a copy name only the engine knows.
                guard item.destinationName != nil || item.source.deletingLastPathComponent().modelPath != item.destinationFolder.modelPath else { return nil }
                return (item.source, item.destinationFolder, item.destinationName.map { FileNameCodec.posix(fromDisplay: $0) } ?? item.source.lastPathComponent)
            }
        default:
            return
        }
        // A copy into its own folder (Duplicate) is named by the engine ("Name - Copy").
        targets.removeAll { $0.source.deletingLastPathComponent().modelPath == $0.folder.modelPath && $0.name == $0.source.lastPathComponent }
        guard !targets.isEmpty else { return }
        var changed = Set<String>()
        var unknown: [(source: URL, folder: URL, name: String)] = []
        for target in targets {
            let known = sourceItems(target.source)
            if known == nil { unknown.append(target) }
            let item = Self.syntheticItem(source: target.source, folder: target.folder, name: target.name, known: known)
            let key = Self.key(target.folder)
            entries[key, default: [:]][item.id] = Entry(item: item, jobID: id)
            foldersByJob[id, default: []].insert(key)
            changed.insert(key)
        }
        for key in changed { send(key, rowsChanged: true) }
        if !unknown.isEmpty { fillFacts(of: unknown, job: id) }
    }

    /// Reads the facts of sources no shown folder knows (kind, type, size) off the main actor, so
    /// the rows show them like the real items will.
    private func fillFacts(of targets: [(source: URL, folder: URL, name: String)], job: UUID) {
        let fileSystem = app.services.fileSystem
        Task { [weak self] in
            var changed = Set<String>()
            for target in targets {
                guard let known = try? await fileSystem.item(at: target.source), let self else { continue }
                let key = Self.key(target.folder)
                let previous = Self.syntheticItem(source: target.source, folder: target.folder, name: target.name, known: nil)
                // The job may have ended or published the item meanwhile.
                guard self.entries[key]?[previous.id]?.jobID == job else { continue }
                let item = Self.syntheticItem(source: target.source, folder: target.folder, name: target.name, known: known)
                self.entries[key]?[previous.id] = nil
                self.entries[key, default: [:]][item.id] = Entry(item: item, jobID: job)
                changed.insert(key)
            }
            for key in changed { self?.send(key, rowsChanged: true) }
        }
    }

    /// A job reported progress.
    func jobProgressed(_ id: UUID, progress: OperationProgress) {
        guard let folders = foldersByJob[id] else { return }
        // The ring moves in whole percent steps (no redraw for every engine report).
        let fraction = progress.fractionCompleted.map { (min(1, max(0, $0)) * 100).rounded() / 100 }
        guard fractions[id] != fraction else { return }
        fractions[id] = fraction
        for key in folders { send(key, rowsChanged: false) }
    }

    /// A job ended (finished, cancelled or failed): its rows go.
    func jobFinished(_ id: UUID) {
        fractions[id] = nil
        guard let folders = foldersByJob.removeValue(forKey: id) else { return }
        for key in folders {
            entries[key] = entries[key]?.filter { $0.value.jobID != id }
            if entries[key]?.isEmpty == true { entries[key] = nil }
            send(key, rowsChanged: true)
        }
    }

    // MARK: Building

    /// The row of an item in flight: the source's facts under the final name.
    nonisolated static func syntheticItem(source: URL, folder: URL, name: String, known: FileItem?) -> FileItem {
        let isFolder = known?.isFolderLike ?? source.hasDirectoryPath
        let url = folder.appending(component: name, directoryHint: isFolder ? .isDirectory : .notDirectory) // posix-name: the final name
        return FileItem(url: url, name: name, displayName: FileNameCodec.display(name), kind: known?.kind ?? (isFolder ? .folder : .file),
                        contentType: known?.contentType, typeDescription: known?.typeDescription ?? "", size: known?.size,
                        dateModified: known?.dateModified, flags: known.map { $0.flags.subtracting([.locked]) } ?? [], tags: known?.tags ?? [])
    }

    private func isSameVolume(_ source: URL, _ destination: URL) -> Bool {
        app.dragPasteboard.volumeKey(for: source) == app.dragPasteboard.volumeKey(for: destination)
    }
}
