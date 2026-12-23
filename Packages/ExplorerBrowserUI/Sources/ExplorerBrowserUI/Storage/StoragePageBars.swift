import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The header, the note and the footer of a disk space page (DEV-206 … DEV-209).
extension PageBarsController {
    private var separator: String { " · " }
    private func size(_ bytes: Int64) -> String { context.storagePage.sizeText(bytes) }

    // MARK: Header

    /// The folder with its totals, the three lists and the button that starts or stops the work.
    func storageHeader(_ view: StorageView) -> PageHeaderContent {
        let isVolume = app.volumes.volume(mountedAt: view.folder) != nil
        let state = storageWorkState(view)
        let tab = self.tab
        let storage = app.storage
        var content = PageHeaderContent(id: "storage.header", symbolName: isVolume ? "internaldrive" : "folder", title: app.displayName(ofFolder: view.folder))
        content.subtitle = view.mode == .duplicates ? duplicatesStatus(storage.duplicates(in: view.folder)) : analysisStatus(storage.analysis(of: view.root), folder: view.folder)
        content.isSubtitleFlexible = true
        let modes = StorageView.Mode.allCases
        content.picker = PageHeaderPicker(titles: [loc("storage.list.folders"), loc("storage.list.largestFiles"), loc("storage.list.duplicates")],
                                          selectedIndex: modes.firstIndex(of: view.mode) ?? 0, accessibilityLabel: loc("storage.list.accessibility")) { index in
            Task { await tab.showStorageList(modes[index]) }
        }
        let action: InfoBarAction = switch state {
        case .running:
            InfoBarAction(title: loc("storage.cancel")) { storage.cancel(view) }
        case .idle:
            InfoBarAction(title: loc("storage.start")) { storage.restart(view) }
        case .finished, .stopped:
            InfoBarAction(title: view.mode == .duplicates ? loc("storage.searchAgain") : loc("storage.analyzeAgain")) { storage.restart(view) }
        }
        content.actions = [action]
        // The progress changes several times a second: VoiceOver reads the name and the state only.
        if state == .running { content.accessibilityLabel = [content.title, loc("storage.running")].joined(separator: ", ") }
        return content
    }

    private func storageWorkState(_ view: StorageView) -> StorageWorkState {
        view.mode == .duplicates ? app.storage.duplicates(in: view.folder).state : app.storage.analysis(of: view.root).state
    }

    private func analysisStatus(_ analysis: StorageAnalysis, folder: URL) -> String {
        switch analysis.state {
        case .idle:
            return loc("storage.status.idle")
        case .running:
            let progress = analysis.progress
            var parts = [loc("storage.running"), loc("storage.items \(progress.fileCount)"), size(progress.allocatedSize)]
            if !progress.currentPath.isEmpty { parts.append(context.valueContext.abbreviatingHome(progress.currentPath)) }
            return parts.joined(separator: separator)
        case .finished(let date):
            var parts = totals(of: analysis, folder: folder)
            parts.append(analysis.isOutdated ? loc("storage.status.outdated") : loc("storage.status.analyzed \(Self.time(date))"))
            return parts.joined(separator: separator)
        case .stopped:
            return (totals(of: analysis, folder: folder) + [loc("storage.status.stopped")]).joined(separator: separator)
        }
    }

    private func totals(of analysis: StorageAnalysis, folder: URL) -> [String] {
        guard let summary = analysis.report(of: folder)?.summary else { return [] }
        return [loc("storage.status.used \(size(summary.allocatedSize))"), loc("storage.items \(summary.fileCount)")]
    }

    private func duplicatesStatus(_ search: DuplicateSearch) -> String {
        switch search.state {
        case .idle:
            return loc("storage.duplicates.status.idle")
        case .running:
            switch search.phase {
            case .collecting(let count): return [loc("storage.duplicates.collecting"), loc("storage.items \(count)")].joined(separator: separator)
            case .comparing(let done, let total): return loc("storage.duplicates.comparing \(size(done)) \(size(total))")
            }
        case .finished(let date):
            guard search.failure == nil, !search.groups.isEmpty else { return loc("storage.duplicates.status.searched \(Self.time(date))") }
            return [loc("storage.duplicates.groups \(search.groups.count)"), loc("storage.duplicates.reclaimable \(size(search.reclaimableSize))"),
                    loc("storage.duplicates.status.searched \(Self.time(date))")].joined(separator: separator)
        case .stopped:
            return loc("storage.duplicates.status.stopped")
        }
    }

    /// "2:32 PM", on another day with the date.
    static func time(_ date: Date, calendar: Calendar = .autoupdatingCurrent, now: Date = Date()) -> String {
        let isToday = calendar.isDate(date, inSameDayAs: now)
        return date.formatted(Date.FormatStyle(date: isToday ? .omitted : .abbreviated, time: .shortened, locale: LocalizationOverride.formattingLocale))
    }

    // MARK: Note and footer

    /// The bars below the list: what the numbers leave out, and the marked duplicates.
    func storageFooters(_ view: StorageView) -> [InfoBarContent] {
        if view.mode == .duplicates {
            let search = app.storage.duplicates(in: view.folder)
            return [duplicatesNote(search), duplicatesFooter(search)].compactMap { $0 }
        }
        return analysisNote(view).map { [$0] } ?? []
    }

    /// "3 folders could not be read. 14 GB are only in the cloud. Details…"
    func analysisNote(_ view: StorageView) -> InfoBarContent? {
        let analysis = app.storage.analysis(of: view.root)
        guard analysis.hasSizes, !analysis.isRunning, let summary = analysis.report(of: view.folder)?.summary else { return nil }
        var notes: [String] = []
        var details: [String] = []
        if summary.unreadableFolderCount > 0 {
            notes.append(loc("storage.note.unreadable \(summary.unreadableFolderCount)"))
            let shown = summary.unreadablePaths.prefix(4).map { context.valueContext.abbreviatingHome($0) }
            let more = summary.unreadableFolderCount - shown.count
            details.append(shown.joined(separator: ", "))
            if more > 0 { details.append(loc("storage.note.more \(more)")) }
        }
        if summary.cloudOnlySize > 0 || summary.cloudOnlyFolderCount > 0 {
            notes.append(summary.cloudOnlySize > 0 ? loc("storage.note.cloud \(size(summary.cloudOnlySize))") : loc("storage.note.cloudFolders \(summary.cloudOnlyFolderCount)"))
            details.append(loc("storage.note.cloud.detail"))
        }
        if !summary.skippedVolumePaths.isEmpty {
            notes.append(loc("storage.note.volumes \(summary.skippedVolumePaths.count)"))
            details.append(summary.skippedVolumePaths.prefix(4).joined(separator: ", "))
        }
        // Clones matter when removing files would free noticeably less than their size.
        if summary.sharedSize > max(100 << 20, summary.allocatedSize / 100) {
            notes.append(loc("storage.note.shared \(size(summary.sharedSize))"))
            details.append(loc("storage.note.shared.detail"))
        }
        guard !notes.isEmpty else { return nil }
        let id = "storage.note"
        let isOpen = expanded.contains(id)
        var actions = [InfoBarAction(title: isOpen ? loc("storage.note.hideDetails") : loc("storage.note.showDetails"), isLink: true) { [weak self] in self?.toggleDisclosure(id) }]
        if summary.unreadableFolderCount > 0, isOpen {
            let privacy = app.services.privacy
            actions.append(InfoBarAction(title: loc("storage.note.fullDiskAccess"), isLink: true) { Task { _ = await privacy.openPrivacySettings(for: .fullDiskAccess) } })
        }
        return InfoBarContent(id: id, style: .plain, symbolName: "info.circle", text: notes.joined(separator: " "),
                              detail: isOpen ? details.joined(separator: "\n") : nil, actions: actions)
    }

    /// What the search for duplicates left out.
    func duplicatesNote(_ search: DuplicateSearch) -> InfoBarContent? {
        guard case .finished = search.state, search.failure == nil else { return nil }
        var notes: [String] = []
        if search.cloudOnlyFileCount > 0 { notes.append(loc("storage.duplicates.note.cloud \(search.cloudOnlyFileCount)")) }
        if search.skippedItemCount > 0 { notes.append(loc("storage.duplicates.note.unreadable \(search.skippedItemCount)")) }
        if search.hiddenGroupCount > 0 { notes.append(loc("storage.duplicates.note.hidden \(search.hiddenGroupCount)")) }
        guard !notes.isEmpty else { return nil }
        return InfoBarContent(id: "storage.duplicates.note", style: .plain, symbolName: "info.circle", text: notes.joined(separator: " "))
    }

    /// "4 files chosen for the Trash · 192 GB" with Keep, Clear and Move to Trash.
    func duplicatesFooter(_ search: DuplicateSearch) -> InfoBarContent? {
        guard !search.groups.isEmpty, !search.isRunning else { return nil }
        let id = "storage.duplicates.footer"
        let count = search.marks.count
        let app = self.app
        let origin = OperationOrigin(windowID: tab.window?.id, tabID: tab.id)
        let actions = [
            InfoBarAction(title: loc("storage.duplicates.keep \(search.keepRule.title)"), accessibilityLabel: loc("storage.duplicates.keep.accessibility \(search.keepRule.title)")) { [weak self] in
                self?.showKeepMenu(search, below: id)
            },
            InfoBarAction(title: loc("storage.duplicates.clear"), isEnabled: count > 0) { search.clearMarks() },
            InfoBarAction(title: loc("storage.duplicates.trash"), isEnabled: count > 0) { Task { await app.storage.trashMarkedFiles(of: search, origin: origin) } },
        ]
        let text = count == 0 ? loc("storage.duplicates.noneMarked") : [loc("storage.duplicates.marked \(count)"), size(search.markedSize)].joined(separator: separator)
        return InfoBarContent(id: id, style: .plain, symbolName: "trash", text: text, detail: count == 0 ? nil : loc("storage.duplicates.freedLater"), actions: actions)
    }

    private func showKeepMenu(_ search: DuplicateSearch, below id: String) {
        guard let button = (views[id] as? InfoBarView)?.buttons.first else { return }
        keepMenu(search).popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 4 : -4), in: button)
    }

    /// The rules for the file that stays.
    func keepMenu(_ search: DuplicateSearch) -> NSMenu {
        let menu = NSMenu()
        for rule in DuplicateKeepRule.allCases {
            let choice = StorageKeepChoice { search.keep(rule) }
            let item = NSMenuItem(title: rule.title, action: #selector(StorageKeepChoice.choose(_:)), keyEquivalent: "")
            item.target = choice
            item.representedObject = choice
            item.state = rule == search.keepRule ? .on : .off
            menu.addItem(item)
        }
        return menu
    }
}

/// Performs the choice of the Keep menu; its items hold it.
@MainActor
final class StorageKeepChoice: NSObject {
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func choose(_ sender: Any?) { handler() }
}

// MARK: Content state

extension BrowserContentState {
    /// What a disk space page shows instead of its list: the button that starts the work (nothing
    /// starts on its own, also after a restart of the app), the running search, or that there is
    /// nothing to show. `nil` leaves the decision to the list.
    @MainActor
    static func storageState(of tab: TabModel) -> BrowserContentState? {
        guard let view = tab.storageView else { return nil }
        if view.mode == .duplicates {
            let search = tab.app.storage.duplicates(in: view.folder)
            switch search.state {
            case .idle:
                return .pageEmpty(title: loc("storage.duplicates.status.idle"), message: loc("storage.duplicates.explanation"), symbol: "doc.on.doc", actions: [.startStorageWork])
            case .running:
                return .searching(loc("storage.duplicates.running"))
            case .stopped:
                return .pageEmpty(title: loc("storage.duplicates.status.stopped"), message: nil, symbol: "doc.on.doc", actions: [.startStorageWork])
            case .finished:
                if let failure = search.failure { return .pageEmpty(title: failure.localizedDescription, message: nil, symbol: "exclamationmark.triangle", actions: [.startStorageWork]) }
                guard search.groups.isEmpty else { return nil }
                return .pageEmpty(title: loc("storage.duplicates.none"), message: loc("storage.duplicates.explanation"), symbol: "checkmark.circle", actions: [])
            }
        }
        let analysis = tab.app.storage.analysis(of: view.root)
        if analysis.state == .idle {
            return .pageEmpty(title: loc("storage.status.idle"), message: loc("storage.explanation"), symbol: "chart.pie", actions: [.startStorageWork])
        }
        if view.mode == .largestFiles, analysis.isRunning, tab.contents.snapshot.isEmpty { return .searching(loc("storage.running")) }
        return nil
    }
}
