import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import Foundation
import Observation

/// One comparison of two folders or two files (CMP-001 … CMP-010).
///
/// The view calls ``activate()`` when it shows the comparison; nothing is read before. A folder
/// comparison first shows the pairs by size and date and then compares the contents
/// (``progress``). The comparison follows MacExplorer's own operations; changes of other programs
/// show after Refresh.
@Observable
public final class ComparisonModel {
    /// The progress of the running work.
    public enum Progress: Hashable, Sendable {
        /// Both folders are being read.
        case listing(itemCount: Int)
        /// File contents are being compared.
        case comparing(completed: Int, total: Int)
        /// Two files are being read.
        case reading
    }

    /// A row the view brings into view; `serial` tells two requests for the same row apart.
    public struct RevealRequest: Hashable, Sendable {
        /// The row index.
        public var row: Int
        /// The number of the request.
        public var serial: Int
    }

    /// What is compared.
    public let request: ComparisonRequest
    /// What the page shows.
    public private(set) var content = ComparisonContent.loading
    /// The running work, `nil` when the comparison is complete.
    public private(set) var progress: Progress?
    /// The user stopped the content comparison: some pairs are compared by size and date only.
    public private(set) var wasCancelled = false

    // Folders.

    /// The pairs of two folders.
    public private(set) var tree = ComparisonTree()
    /// The visible rows as indices into ``tree``.
    public private(set) var rows: [Int] = []
    /// The items per filter, for the filter bar.
    public private(set) var filterCounts: [ComparisonFilter: Int] = [:]
    /// The number of compared items.
    public private(set) var pairCount = 0
    /// The number of items that differ.
    private var folderDifferenceCount = 0
    /// The files whose contents were not compared.
    private var unverifiedCount = 0
    /// The active filters; empty shows everything.
    public private(set) var filters: Set<ComparisonFilter> = []
    /// The open folders by relative path.
    public private(set) var expanded: Set<String> = []
    /// The selected pairs by relative path.
    public private(set) var selection: Set<String> = []

    // Files.

    /// The facts of the left file.
    public private(set) var leftInfo: ComparisonSideInfo?
    /// The facts of the right file.
    public private(set) var rightInfo: ComparisonSideInfo?
    /// The two files have the same bytes.
    public private(set) var isByteEqual = false
    /// The difference the user jumped to (text and byte comparisons).
    public private(set) var currentDifference: Int?
    /// The row to bring into view.
    public private(set) var revealRequest: RevealRequest?

    @ObservationIgnored weak var tab: TabModel?
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var indexByPath: [String: Int] = [:]
    @ObservationIgnored private var userToggledFolders = false
    /// The user opened the comparison (not a restored session): its first start may download.
    @ObservationIgnored private var isOpenedByUser = false
    /// Whether the last start could download cloud-only files (DEV-067).
    @ObservationIgnored private(set) var usedPolicy = DatalessIOPolicy.doNotMaterialize
    @ObservationIgnored private var usedOptions = TextComparisonOptions()
    @ObservationIgnored private var usedHiddenItems = true

    init(request: ComparisonRequest, tab: TabModel) {
        self.request = request
        self.tab = tab
        app = tab.app
    }

    deinit { task?.cancel() }

    // MARK: Running

    /// Whether files are being read.
    public var isWorking: Bool { progress != nil }
    /// Whether two folders are compared.
    public var comparesFolders: Bool { if case .folders = content { true } else { false } }
    /// The text comparison, if two texts are shown.
    public var text: TextComparison? { if case .text(let text) = content { text } else { nil } }
    /// The byte comparison, if two other files are shown.
    public var bytes: ByteComparison? { if case .bytes(let bytes) = content { bytes } else { nil } }

    /// The facts of a side.
    public func info(_ side: ComparisonSide) -> ComparisonSideInfo? { side == .left ? leftInfo : rightInfo }

    /// The page is shown: starts the comparison, or repeats it when something changed meanwhile.
    /// Only a comparison that the user opened downloads cloud-only files; a restored or repeated
    /// one says that a file is only in the cloud, and Try Again or ⌘R downloads it (DEV-067).
    public func activate() {
        guard !hasStarted || needsRefresh else { return }
        start(policy: isOpenedByUser && !hasStarted ? .materialize : .doNotMaterialize)
    }

    /// Compares again (⌘R, Try Again). The shown result stays until the new one is there.
    public func refresh() { start(policy: .materialize) }

    /// The user opened this comparison, or went back to it.
    func openedByUser() { isOpenedByUser = true }

    /// Stops the content comparison and keeps the result by size and date (⎋, ⌘.).
    public func cancel() {
        guard isWorking else { return }
        generation += 1
        task?.cancel()
        task = nil
        progress = nil
        wasCancelled = true
        if case .loading = content { content = .failed(loc("comparison.failed.stopped")) }
        announce(loc("comparison.announce.stopped"), priority: .medium)
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        progress = nil
        needsRefresh = hasStarted
    }

    /// Returns when the running work is complete (tests).
    public func waitUntilComplete() async { await task?.value }

    private func start(policy: DatalessIOPolicy = .doNotMaterialize) {
        generation += 1
        let generation = generation
        task?.cancel()
        hasStarted = true
        needsRefresh = false
        wasCancelled = false
        usedPolicy = policy
        usedOptions = Self.textOptions(app.settings)
        usedHiddenItems = app.settings.ui.comparisonIncludesHiddenItems
        progress = .reading
        task = Task { [weak self] in await self?.run(generation) }
    }

    private func run(_ generation: Int) async {
        let left = request.url(.left)
        let right = request.url(.right)
        let leftIsFolder = await FileContents.isFolder(left)
        let rightIsFolder = await FileContents.isFolder(right)
        guard generation == self.generation else { return }
        guard let leftIsFolder, let rightIsFolder else {
            let missing = leftIsFolder == nil ? left : right
            return finish(failure: loc("comparison.failed.missing \(FileNameCodec.displayName(of: missing))"))
        }
        guard leftIsFolder == rightIsFolder else { return finish(failure: loc("comparison.failed.mismatch")) }
        do {
            if leftIsFolder {
                try await runFolders(left: left, right: right, generation: generation)
            } else {
                let pair = try await ComparisonLoading.files(left: left, right: right, options: usedOptions, policy: usedPolicy)
                guard generation == self.generation else { return }
                leftInfo = pair.left
                rightInfo = pair.right
                isByteEqual = pair.isEqual
                content = pair.content
                currentDifference = nil
                finish()
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == self.generation else { return }
            finish(failure: (error as? ExplorerError)?.message ?? error.localizedDescription)
        }
    }

    private func runFolders(left: URL, right: URL, generation: Int) async throws {
        let options = FolderComparisonOptions(includesHiddenItems: usedHiddenItems)
        var total = 0
        for try await event in app.services.folderComparer.compare(left: left, right: right, options: options) {
            guard generation == self.generation else { return }
            switch event {
            case .listing(let count):
                progress = .listing(itemCount: count)
            case .tree(let tree, let count):
                total = count
                content = .folders
                self.tree = tree
                indexByPath = Dictionary(tree.pairs.enumerated().map { ($0.element.relativePath, $0.offset) }, uniquingKeysWith: { first, _ in first })
                treeChanged()
                progress = .comparing(completed: 0, total: total)
            case .verdicts(let verdicts, let completed):
                tree.apply(verdicts)
                treeChanged()
                progress = .comparing(completed: completed, total: total)
            }
        }
        guard generation == self.generation else { return }
        finish()
    }

    private func finish(failure: String? = nil) {
        progress = nil
        task = nil
        if let failure {
            content = .failed(failure)
            tree = ComparisonTree()
            treeChanged()
            announce(failure, priority: .high)
        } else {
            announce(statusText, priority: .medium)
        }
    }

    private func announce(_ text: String, priority: AnnouncementPriority) {
        guard let tab, let window = tab.window, !text.isEmpty else { return }
        app.announcements.announce(Announcement(category: .search, key: "comparison." + tab.id.uuidString, text: text, priority: priority,
                                                scope: .tab(windowID: window.id, tabID: tab.id)))
    }

    // MARK: Options

    static func textOptions(_ settings: AppSettings) -> TextComparisonOptions {
        TextComparisonOptions(ignoresWhitespace: settings.ui.comparisonIgnoresWhitespace, ignoresCase: settings.ui.comparisonIgnoresCase,
                              ignoresLineEndings: settings.ui.comparisonIgnoresLineEndings)
    }

    /// The options changed (Options ▾): a text is aligned again without reading the files.
    func settingsChanged() {
        guard hasStarted else { return }
        let options = Self.textOptions(app.settings)
        if comparesFolders, usedHiddenItems != app.settings.ui.comparisonIncludesHiddenItems {
            if isShown { start() } else { needsRefresh = true }
        } else if let text, options != usedOptions {
            usedOptions = options
            generation += 1
            let generation = generation
            progress = .reading
            task = Task { [weak self] in
                let result = await ComparisonLoading.compare(text, options: options)
                guard let self, generation == self.generation else { return }
                self.content = .text(result)
                self.currentDifference = nil
                self.finish()
            }
        }
    }

    private var isShown: Bool { tab?.comparison === self && tab?.activityTier == .foreground }

    /// An own operation finished: compares again when it changed something in one of the two items.
    func operationFinished(_ outcome: OperationOutcome) {
        guard hasStarted else { return }
        let roots = ComparisonSide.allCases.map { Location.canonicalPath(request.url($0).path(percentEncoded: false)) }
        let changed = outcome.createdItems + outcome.affectedItems + (outcome.undo?.items.flatMap { [$0.before.state, $0.after.state].compactMap { $0?.path }.map { URL(filePath: $0) } } ?? [])
        let concerns = changed.contains { url in
            let path = Location.canonicalPath(url.path(percentEncoded: false))
            return roots.contains { Location.path(path, isInside: $0) || Location.path($0, isInside: path) }
        }
        guard concerns else { return }
        if isShown { start() } else { needsRefresh = true }
    }

    // MARK: Rows, filters and selection

    private func treeChanged() {
        if !userToggledFolders {
            // Until the user opens or closes a folder, every folder with a difference is open.
            expanded = tree.foldersWithDifferences
        }
        let counts = tree.counts
        pairCount = counts.values.reduce(0, +)
        folderDifferenceCount = counts.reduce(0) { $0 + ($1.key.isDifference ? $1.value : 0) }
        unverifiedCount = tree.pairs.indices.reduce(0) { $0 + (tree.unverified[$1] && !tree.pairs[$1].isContainer ? 1 : 0) }
        filterCounts = Dictionary(uniqueKeysWithValues: ComparisonFilter.allCases.map { filter in
            (filter, filter.states.reduce(0) { $0 + (counts[$1] ?? 0) })
        })
        updateRows()
    }

    private func updateRows() {
        rows = tree.visibleRows(filter: ComparisonFilter.states(of: filters), expanded: expanded)
        let visible = Set(rows.map { tree.pairs[$0].relativePath })
        let kept = selection.intersection(visible)
        if kept != selection { selection = kept }
    }

    /// The index of the pair with a relative path.
    private func index(of path: String) -> Int? { indexByPath[path] }

    /// The pair of a visible row.
    public func pair(atRow row: Int) -> ComparisonPair? { rows.indices.contains(row) ? tree.pairs[rows[row]] : nil }
    /// The state of a visible row.
    public func state(atRow row: Int) -> ComparisonState { rows.indices.contains(row) ? tree.states[rows[row]] : .same }
    /// Whether the state of a visible row rests on size and date only.
    public func isUnverified(atRow row: Int) -> Bool { rows.indices.contains(row) && tree.unverified[rows[row]] }

    /// Turns a filter on or off; `nil` shows everything again.
    public func toggle(_ filter: ComparisonFilter?) {
        if let filter { filters.formSymmetricDifference([filter]) } else { filters = [] }
        updateRows()
    }

    /// Opens or closes a folder.
    public func setExpanded(_ path: String, _ isExpanded: Bool) {
        userToggledFolders = true
        if isExpanded { expanded.insert(path) } else { expanded.remove(path) }
        updateRows()
    }

    /// Opens or closes every folder.
    public func setAllExpanded(_ isExpanded: Bool) {
        userToggledFolders = true
        expanded = isExpanded ? Set(tree.pairs.filter(\.isContainer).map(\.relativePath)) : []
        updateRows()
    }

    /// The user changed the selection.
    public func select(_ paths: Set<String>) {
        if paths != selection { selection = paths }
    }

    /// Selects every visible pair (⌘A).
    public func selectAll() { select(Set(rows.map { tree.pairs[$0].relativePath })) }

    /// What a double-click or ↩ on a row does.
    public enum OpenAction: Hashable, Sendable {
        /// Open or close a folder.
        case toggle(path: String)
        /// Compare the two files in this tab.
        case compare(ComparisonRequest)
        /// Open the item that exists on one side only.
        case open(URL)
    }

    /// The action of a visible row.
    public func openAction(atRow row: Int) -> OpenAction? {
        guard let pair = pair(atRow: row) else { return nil }
        if pair.isContainer { return .toggle(path: pair.relativePath) }
        guard let left = url(atRow: row, .left), let right = url(atRow: row, .right) else {
            return (url(atRow: row, .left) ?? url(atRow: row, .right)).map { .open($0) }
        }
        // Names that differ in case or Unicode form have no common inner path.
        guard pair.rightRelativePath == nil else { return .compare(ComparisonRequest(left: left, right: right)) }
        return .compare(request.inner(pair.relativePath))
    }

    /// The file of a visible row on one side, `nil` where it is missing.
    public func url(atRow row: Int, _ side: ComparisonSide) -> URL? {
        guard let pair = pair(atRow: row), pair.entry(side) != nil else { return nil }
        return request.url(side).appending(path: pair.path(side), directoryHint: pair.isContainer ? .isDirectory : .notDirectory)
    }

    // MARK: Differences

    /// The number of differences the user can step through.
    public var differenceCount: Int {
        switch content {
        case .folders: folderDifferenceCount
        case .text(let text): text.differences.count
        case .bytes(let bytes): bytes.rows.count
        case .images(let isEqual): isEqual ? 0 : 1
        case .loading, .failed: 0
        }
    }

    /// Whether there is a next or previous difference.
    public func canStep(forward: Bool) -> Bool {
        switch content {
        case .folders: folderStep(forward: forward) != nil
        case .text, .bytes: fileStep(forward: forward) != nil
        case .loading, .images, .failed: false
        }
    }

    /// Goes to the next or previous difference (⌥⌘↓, ⌥⌘↑).
    @discardableResult
    public func step(forward: Bool) -> Bool {
        if comparesFolders {
            guard let index = folderStep(forward: forward) else { return false }
            var parent = tree.pairs[index].parent
            var opened = false
            while let current = parent {
                opened = expanded.insert(tree.pairs[current].relativePath).inserted || opened
                parent = tree.pairs[current].parent
            }
            if opened {
                userToggledFolders = true
                updateRows()
            }
            selection = [tree.pairs[index].relativePath]
            if let row = rows.firstIndex(of: index) { reveal(row) }
            return true
        }
        guard let index = fileStep(forward: forward) else { return false }
        currentDifference = index
        if let text {
            reveal(text.differences[index].lowerBound)
            announce(differenceText ?? "", priority: .high)
        } else {
            reveal(index)
        }
        return true
    }

    private func folderStep(forward: Bool) -> Int? {
        let selected = selection.compactMap { index(of: $0) }
        return tree.difference(after: forward ? selected.max() : selected.min(), forward: forward, filter: ComparisonFilter.states(of: filters))
    }

    private func fileStep(forward: Bool) -> Int? {
        let count = text?.differences.count ?? bytes?.rows.count ?? 0
        let next = currentDifference.map { forward ? $0 + 1 : $0 - 1 } ?? (forward ? 0 : count - 1)
        return (0 ..< count).contains(next) ? next : nil
    }

    private func reveal(_ row: Int) { revealRequest = RevealRequest(row: row, serial: (revealRequest?.serial ?? 0) + 1) }

    // MARK: Copying (CMP-008)

    /// What copying to `side` would change: the selected pairs of a folder comparison, or the
    /// compared file.
    public func copyPlan(to side: ComparisonSide) -> ComparisonCopyPlan {
        if comparesFolders {
            return ComparisonCopyPlan(tree: tree, selection: selection.compactMap { index(of: $0) }, to: side, filter: ComparisonFilter.states(of: filters))
        }
        guard let leftInfo, let rightInfo, !isByteEqual else { return ComparisonCopyPlan(tree: ComparisonTree(), selection: [], to: side) }
        let entry = { (side: ComparisonSide, info: ComparisonSideInfo) in
            ComparisonEntry(name: self.request.url(side).lastPathComponent, kind: .file, size: info.size, modified: info.modified)
        }
        let pair = ComparisonPair(relativePath: "", left: entry(.left, leftInfo), right: entry(.right, rightInfo), subtreeEnd: 1, verdict: .different)
        return ComparisonCopyPlan(tree: ComparisonTree(pairs: [pair]), selection: [0], to: side)
    }

    /// The intent that carries out a plan. The preview's replacements are approved with the state
    /// the user saw; a file that changed since then is asked about.
    public func copyIntent(for plan: ComparisonCopyPlan) -> FileOperationIntent {
        let source = request.url(plan.target.other)
        let target = request.url(plan.target)
        func url(_ root: URL, _ path: String) -> URL { path.isEmpty ? root : root.appending(path: path) }
        var replacements: [String: TransferJob.ApprovedReplacement] = [:]
        let items = plan.items.map { item -> TransferItem in
            let destination = url(target, item.targetPath)
            if let replaced = item.replaced {
                let isLink = if case .link = replaced.kind { true } else { false }
                replacements[destination.standardizedFileURL.path] = TransferJob.ApprovedReplacement(size: isLink ? nil : replaced.size, modified: replaced.modified)
            }
            return TransferItem(source: url(source, item.sourcePath), destinationFolder: destination.deletingLastPathComponent(),
                                destinationName: FileNameCodec.display(fromPOSIX: destination.lastPathComponent))
        }
        return .comparisonCopy(items: items, replacements: replacements)
    }

    // MARK: Texts

    /// "Difference 1 of 3"; `nil` before the first jump and in folder comparisons.
    public var differenceText: String? {
        guard !comparesFolders, let currentDifference else { return nil }
        return loc("comparison.difference.position \(Int64(currentDifference + 1)) \(Int64(differenceCount))")
    }

    /// The running work as text ("Comparing contents: 84 of 119").
    public var progressText: String? {
        switch progress {
        case .listing(let count): loc("comparison.progress.listing \(Int64(count))")
        case .comparing(let completed, let total): loc("comparison.progress.contents \(Int64(completed)) \(Int64(total))")
        case .reading: loc("comparison.progress.reading")
        case nil: nil
        }
    }

    /// The finished fraction of the running work, `nil` while the end is not known.
    public var progressFraction: Double? {
        guard case .comparing(let completed, let total) = progress, total > 0 else { return nil }
        return Double(completed) / Double(total)
    }

    /// The result in one line for the status bar and VoiceOver.
    public var statusText: String {
        switch content {
        case .loading: ""
        case .failed(let message): message
        case .folders: folderStatus
        case .text(let text): textStatus(text)
        case .images(let isEqual): isEqual ? loc("comparison.result.images.equal") : loc("comparison.result.images.different")
        case .bytes(let bytes): bytesStatus(bytes)
        }
    }

    private var folderStatus: String {
        let differences = folderDifferenceCount
        var parts = [loc("comparison.status.pairs \(Int64(pairCount))"),
                     differences == 0 ? loc("comparison.status.noDifferences") : loc("comparison.status.differences \(Int64(differences))")]
        if !selection.isEmpty { parts.append(loc("comparison.status.selected \(Int64(selection.count))")) }
        if progress == nil {
            if unverifiedCount > 0 { parts.append(loc("comparison.status.unverified \(Int64(unverifiedCount))")) }
        }
        return parts.joined(separator: ", ")
    }

    private func textStatus(_ text: TextComparison) -> String {
        guard !text.differences.isEmpty else {
            return isByteEqual ? loc("comparison.result.files.equal") : loc("comparison.result.text.equalWithOptions")
        }
        var changed = 0, left = 0, right = 0
        for range in text.differences {
            let kinds = Set(text.rows[range].map(\.kind))
            if kinds == [.onlyLeft] { left += 1 } else if kinds == [.onlyRight] { right += 1 } else { changed += 1 }
        }
        var parts: [String] = []
        if changed > 0 { parts.append(loc("comparison.status.changed \(Int64(changed))")) }
        if left > 0 { parts.append(loc("comparison.status.onlyLeft \(Int64(left))")) }
        if right > 0 { parts.append(loc("comparison.status.onlyRight \(Int64(right))")) }
        let total = loc("comparison.status.differences \(Int64(text.differences.count))")
        return loc("comparison.status.summary \(total) \(parts.joined(separator: ", "))")
    }

    private func bytesStatus(_ bytes: ByteComparison) -> String {
        guard let first = bytes.firstDifference else { return loc("comparison.result.files.equal") }
        var parts = [loc("comparison.result.bytes.first \(first)")]
        if bytes.differingBytes > 0 { parts.append(loc("comparison.result.bytes.count \(bytes.differingBytes)")) }
        if bytes.additionalBytes > 0 {
            parts.append(bytes.leftSize > bytes.rightSize ? loc("comparison.result.bytes.leftLonger \(bytes.additionalBytes)")
                : loc("comparison.result.bytes.rightLonger \(bytes.additionalBytes)"))
        }
        return parts.joined(separator: ", ")
    }
}
