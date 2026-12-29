import ExplorerCore
import ExplorerFileSystem
import Foundation
import Observation

/// Which file of a group of duplicates stays.
public nonisolated enum DuplicateKeepRule: String, CaseIterable, Hashable, Sendable {
    /// The file that looks like the original: not in Downloads, no "copy" in its name, the oldest.
    case recommended
    /// The file changed last.
    case newest
    /// The file changed first.
    case oldest

    /// The localized title.
    public var title: String {
        switch self {
        case .recommended: loc("storage.keep.recommended")
        case .newest: loc("storage.keep.newest")
        case .oldest: loc("storage.keep.oldest")
        }
    }
}

/// The search for files with the same contents in one folder (DEV-208), with the files the user
/// wants to remove (DEV-209). The marks are separate from the selection of the list, and one file
/// of every group always stays unmarked.
@Observable
public final class DuplicateSearch {
    /// How far a running search is.
    public enum Phase: Hashable, Sendable {
        /// Files are being collected.
        case collecting(fileCount: Int)
        /// Files of the same size are being compared.
        case comparing(doneBytes: Int64, totalBytes: Int64)
    }

    /// The searched folder.
    public let folder: URL
    /// Where the search stands.
    public private(set) var state: StorageWorkState = .idle
    /// How far the running search is.
    public private(set) var phase: Phase = .collecting(fileCount: 0)
    /// Why the folder could not be searched.
    public private(set) var failure: ExplorerError?
    /// The groups shown: without files that are gone, largest gain first.
    public private(set) var groups: [DuplicateGroup] = []
    /// Groups that were found but are not shown (``groupLimit``).
    public private(set) var hiddenGroupCount = 0
    /// Files that are only in the cloud; they are never downloaded for a comparison.
    public private(set) var cloudOnlyFileCount = 0
    /// Files and folders that could not be read.
    public private(set) var skippedItemCount = 0
    /// The files that go to the Trash with ``StorageCenter/trashMarkedFiles(of:origin:)``.
    public private(set) var marks: Set<ItemID> = []
    /// Which file of each group was kept by the last choice.
    public private(set) var keepRule: DuplicateKeepRule = .recommended

    /// Tells the shown list that the groups or marks changed.
    @ObservationIgnored let changes = ObserverList<Void>()
    /// When the search was last started or shown (the oldest is dropped first).
    @ObservationIgnored var lastUse: TimeInterval = 0
    @ObservationIgnored private var found: [DuplicateGroup] = []
    @ObservationIgnored private var missing: Set<String> = []
    @ObservationIgnored private var positions: [ItemID: (group: Int, file: Int)] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let finder: DuplicateFinder
    @ObservationIgnored private let options: DuplicateSearchOptions

    /// The most groups shown and the most files in them; the largest gains come first.
    static let groupLimit = 1_000
    static let fileLimit = 5_000

    init(folder: URL, finder: DuplicateFinder, options: DuplicateSearchOptions) {
        self.folder = folder
        self.finder = finder
        self.options = options
    }

    /// Whether the search runs.
    public var isRunning: Bool { state == .running }

    // MARK: Running

    /// Searches the folder (again).
    public func start() {
        guard !isRunning else { return }
        state = .running
        phase = .collecting(fileCount: 0)
        failure = nil
        keepRule = .recommended
        apply(DuplicateResult())
        let events = finder.search(folder, options: options)
        task = Task { [weak self] in
            for await event in events {
                guard let self, !Task.isCancelled else { return }
                self.receive(event)
            }
        }
    }

    /// Stops the running search.
    public func stop() {
        guard isRunning else { return }
        task?.cancel()
        task = nil
        state = .stopped
        changes.send(())
    }

    private func receive(_ event: DuplicateSearchEvent) {
        switch event {
        case .collecting(let count):
            phase = .collecting(fileCount: count)
        case .comparing(let done, let total):
            phase = .comparing(doneBytes: done, totalBytes: total)
        case .finished(let result):
            task = nil
            state = .finished(Date())
            apply(result)
        case .failed(let error):
            task = nil
            state = .finished(Date())
            failure = error.asExplorerError
            changes.send(())
        }
    }

    private func apply(_ result: DuplicateResult) {
        var shown: [DuplicateGroup] = []
        var fileCount = 0
        for group in result.groups.prefix(Self.groupLimit) {
            fileCount += group.files.count
            guard shown.isEmpty || fileCount <= Self.fileLimit else { break }
            shown.append(group)
        }
        found = shown
        hiddenGroupCount = result.groups.count - shown.count
        cloudOnlyFileCount = result.cloudOnlyFileCount
        skippedItemCount = result.skippedItemCount
        missing = []
        marks = []
        rebuildGroups()
        keep(.recommended)
    }

    /// The groups without the files that are gone; a group needs two files.
    private func rebuildGroups() {
        groups = found.compactMap { group in
            var group = group
            group.files.removeAll { missing.contains($0.path) }
            return group.files.count > 1 ? group : nil
        }
        positions = [:]
        for (groupIndex, group) in groups.enumerated() {
            for (fileIndex, file) in group.files.enumerated() { positions[ItemID(url: file.url)] = (groupIndex, fileIndex) }
        }
        marks.formIntersection(positions.keys)
        // One file always stays, also when the kept one disappeared.
        for group in groups where group.files.allSatisfy({ marks.contains(ItemID(url: $0.url)) }) {
            if let first = group.files.first { marks.remove(ItemID(url: first.url)) }
        }
        changes.send(())
    }

    // MARK: Following changes

    /// Checks which files of the changed folders are still what the search saw (after Move to
    /// Trash and its undo).
    func foldersDidChange(_ paths: Set<String>) async {
        let files = found.flatMap(\.files).filter { file in paths.contains { $0 == file.url.deletingLastPathComponent().modelPath || Location.path(file.path, isInside: $0) } }
        guard !files.isEmpty else { return }
        let gone = await finder.changedFiles(among: files)
        let updated = missing.subtracting(files.map(\.path)).union(gone)
        guard updated != missing else { return }
        missing = updated
        rebuildGroups()
    }

    // MARK: Marks (DEV-209)

    /// The group and file of a listed item.
    func file(for id: ItemID) -> (group: DuplicateGroup, file: DuplicateFile)? {
        positions[id].map { (groups[$0.group], groups[$0.group].files[$0.file]) }
    }

    /// Whether the file is one of the shown duplicates.
    public func contains(_ id: ItemID) -> Bool { positions[id] != nil }

    /// Whether a file goes to the Trash.
    public func isMarked(_ id: ItemID) -> Bool { marks.contains(id) }

    /// Whether the mark of a file can be changed: the last file of a group stays.
    public func canToggle(_ id: ItemID) -> Bool {
        guard let position = positions[id] else { return false }
        return marks.contains(id) || groups[position.group].files.filter { !marks.contains(ItemID(url: $0.url)) }.count > 1
    }

    /// Marks or unmarks files; marks that would leave no file of a group are refused. Returns
    /// whether every file took the mark.
    @discardableResult
    public func setMarked(_ ids: [ItemID], _ marked: Bool) -> Bool {
        var complete = true
        let before = marks
        for id in ids where positions[id] != nil && marks.contains(id) != marked {
            guard canToggle(id) else {
                complete = false
                continue
            }
            if marked { marks.insert(id) } else { marks.remove(id) }
        }
        if marks != before { changes.send(()) }
        return complete
    }

    /// Unmarks every file.
    public func clearMarks() {
        guard !marks.isEmpty else { return }
        marks = []
        changes.send(())
    }

    /// Marks every file of every group but the one the rule keeps.
    public func keep(_ rule: DuplicateKeepRule) {
        keepRule = rule
        marks = []
        for group in groups {
            let kept: DuplicateFile? = switch rule {
            case .recommended: group.files.first
            case .newest: group.files.max { ($0.dateModified ?? .distantPast) < ($1.dateModified ?? .distantPast) }
            case .oldest: group.files.min { ($0.dateModified ?? .distantFuture) < ($1.dateModified ?? .distantFuture) }
            }
            for file in group.files where file.path != kept?.path { marks.insert(ItemID(url: file.url)) }
        }
        changes.send(())
    }

    /// The space the marked files take: free once the Trash is emptied.
    public var markedSize: Int64 { size(of: marks) }

    /// The space every copy takes together.
    public var reclaimableSize: Int64 { groups.reduce(0) { $0 + $1.reclaimableSize } }

    private func size(of ids: Set<ItemID>) -> Int64 {
        ids.reduce(0) { $0 + (file(for: $1)?.file.freeableSize ?? 0) }
    }

    /// The marked files that can go: only of groups where an unmarked file still has the contents
    /// the search compared, and only files that did not change since. `skipped` counts the rest.
    func filesToTrash() async -> (files: [URL], skipped: Int) {
        let affected = groups.filter { group in group.files.contains { marks.contains(ItemID(url: $0.url)) } }
        // Another name: Swift 6.3 takes `marks` in the closure above for this constant.
        let marked = marks
        let changed = await finder.changedFiles(among: affected.flatMap(\.files))
        var files: [URL] = []
        var skipped = 0
        for group in affected {
            let chosen = group.files.filter { marked.contains(ItemID(url: $0.url)) }
            let keepsOne = group.files.contains { !marked.contains(ItemID(url: $0.url)) && !changed.contains($0.path) }
            let ready = keepsOne ? chosen.filter { !changed.contains($0.path) } : []
            files += ready.map(\.url)
            skipped += chosen.count - ready.count
        }
        return (files, skipped)
    }
}
