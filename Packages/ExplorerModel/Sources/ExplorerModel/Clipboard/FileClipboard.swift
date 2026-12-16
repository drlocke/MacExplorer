import AppKit
import ExplorerCore
import ExplorerOperations
import Foundation
import Observation
import UniformTypeIdentifiers

/// What Copy or Cut put on the pasteboard.
public nonisolated enum ClipboardOperation: String, Hashable, Sendable {
    /// ⌘C: Paste copies.
    case copy
    /// ⌘X: Paste moves (while the pasteboard is unchanged and the cut was not cancelled).
    case cut
}

/// The result of a paste.
public nonisolated enum PasteResult: Hashable, Sendable {
    /// A job was submitted.
    case submitted(jobID: UUID, isMove: Bool)
    /// A cut pasted into the folder it came from: nothing happens (OPS-004).
    case sameFolder
    /// Nothing pasteable ("Nothing to paste", A11Y-G121).
    case nothingToPaste
    /// The user cancelled (drop-box warning).
    case cancelled
}

/// The file clipboard (OPS-001 … OPS-012, VIEW-141, A11Y-G027, DEV-081).
///
/// Copy and Cut write one `public.file-url` item per file plus one private item of
/// ``markerType`` with the value `copy` or `move`; the change count after writing binds the cut
/// to this pasteboard content. Paste moves only when the marker says `move`, the change count is
/// still ours and the cut was not cancelled with ⎋ (D-45); otherwise it copies (Finder copies
/// paste as copies; ⌥⌘V always moves). Cut items are ghosted everywhere through
/// ``cutItemIDs``/``isCut(_:)``. The cut ends when it is pasted (the pasteboard is cleared),
/// when anything else is written to the pasteboard (a 0.5 s poll while a cut is pending and the
/// app is active, and on activation), when a cut item disappears (only that item), with ⎋, and
/// with the process. Validation reads only pasteboard types and the change count (OPS-012).
@Observable
public final class FileClipboard {
    /// The private marker type (`UTExportedTypeDeclarations`).
    public nonisolated static let markerType = NSPasteboard.PasteboardType("de.macexplorer.MacExplorer.preferred-drop-effect")
    /// The private type of copied archive entries (DEV-081).
    public nonisolated static let archiveEntriesType = NSPasteboard.PasteboardType("de.macexplorer.archive-entries")
    /// The interval of the cut poll.
    public static let pollInterval: TimeInterval = 0.5

    /// The cut items (ghosted at 50 %).
    public private(set) var cutItemIDs: Set<ItemID> = []
    /// The change count after MacExplorer's last write.
    public private(set) var ownedChangeCount: Int?
    /// What the last write was.
    public private(set) var lastOperation: ClipboardOperation?
    /// ⎋ cancelled the pending cut: the next paste copies (D-45).
    public private(set) var isCutCancelled = false

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var pasteboard: any PasteboardAccessing { app.services.pasteboard }
    @ObservationIgnored private lazy var poll = RepeatingTimer(scheduler: app.scheduler, interval: Self.pollInterval) { [weak self] in
        self?.checkPasteboard(announcing: true)
    }
    @ObservationIgnored private var cutPaths: Set<String> = []

    init(app: AppModel) {
        self.app = app
    }

    // MARK: State

    /// Whether a cut is pending (ghosting, Paste moves).
    public var hasPendingCut: Bool { !cutItemIDs.isEmpty && !isCutCancelled }

    /// Whether an item is drawn as cut: the item itself or, in expanded Details, an ancestor
    /// (VIEWS-G235).
    public func isCut(_ id: ItemID) -> Bool {
        guard hasPendingCut else { return false }
        if cutItemIDs.contains(id) { return true }
        let path = id.rawValue
        return cutPaths.contains { path.hasPrefix($0 + "/") }
    }

    /// Whether an item is drawn as cut.
    public func isCut(_ item: FileItem) -> Bool { isCut(item.id) }

    // MARK: Copy and cut

    /// ⌘C (OPS-001): puts the items (never their contents) on the pasteboard. Archive entries
    /// are written as the private archive type plus file promises (DEV-081). Returns whether
    /// anything was written.
    @discardableResult
    public func copy(_ items: [FileItem], windowID: UUID? = nil) -> Bool {
        guard write(items, operation: .copy) else { return false }
        app.feedback.report(Self.copiedText(names: items.map(\.displayName)), category: .clipboard, windowID: windowID)
        return true
    }

    // MARK: Texts (A11Y-G027; shown in the status bar and announced)

    /// "report.pdf copied" / "3 items copied".
    public nonisolated static func copiedText(names: [String]) -> String {
        names.count == 1 ? loc("clipboard.copied.one \(names[0])") : loc("clipboard.copied \(names.count)")
    }

    /// "report.pdf cut" / "3 items cut".
    public nonisolated static func cutText(names: [String]) -> String {
        names.count == 1 ? loc("clipboard.cut.one \(names[0])") : loc("clipboard.cut \(names.count)")
    }

    /// "Path copied" / "3 paths copied" (⇧⌘C).
    public nonisolated static func pathsCopiedText(count: Int) -> String {
        count == 1 ? loc("clipboard.pathCopied") : loc("clipboard.pathsCopied \(count)")
    }

    /// "Cut cancelled" (Esc on a pending cut).
    public nonisolated static var cutCancelledText: String { loc("clipboard.cutCancelled") }

    /// "Cut cancelled. The clipboard changed." (another app replaced the clipboard).
    public nonisolated static var cutCancelledExternallyText: String { loc("clipboard.cutCancelledExternally") }

    /// "Nothing to paste" (⌘V with an empty clipboard).
    public nonisolated static var nothingToPasteText: String { loc("clipboard.nothingToPaste") }

    /// ⌘C of files on a camera or phone (DEV-028): they are downloaded first (the original
    /// files), then their copies are on the pasteboard like any other files — Paste and other
    /// apps get real files. Returns whether anything was written.
    @discardableResult
    public func copyDeviceFiles(_ items: [FileItem], windowID: UUID? = nil) async -> Bool {
        let files: [URL]
        do {
            files = try await app.devices.export(items)
        } catch {
            app.feedback.report(error.asExplorerError.message, category: .clipboard, kind: .error, windowID: windowID, beep: true)
            return false
        }
        let copies = files.map { FileItem(url: $0, kind: .file) }
        return copy(copies, windowID: windowID)
    }

    /// ⌘X (OPS-002): the same content marked as a move; the items are ghosted.
    @discardableResult
    public func cut(_ items: [FileItem], windowID: UUID? = nil) -> Bool {
        guard write(items, operation: .cut) else { return false }
        cutItemIDs = Set(items.map(\.id))
        cutPaths = Set(items.filter(\.isFolderLike).map(\.id.rawValue))
        isCutCancelled = false
        updatePolling()
        invalidateCutAppearance()
        app.feedback.report(Self.cutText(names: items.map(\.displayName)), category: .clipboard, windowID: windowID)
        return true
    }

    private func write(_ items: [FileItem], operation: ClipboardOperation) -> Bool {
        guard !items.isEmpty else { return false }
        let wasCut = !cutItemIDs.isEmpty
        let entries = items.filter { $0.archivePath != nil }
        let files = items.filter { $0.archivePath == nil && $0.kind != .virtual && !VirtualItems.isVirtual($0) }
        pasteboard.clearContents()
        var objects: [any NSPasteboardWriting] = files.map { $0.url as NSURL }
        let marker = NSPasteboardItem()
        marker.setString(operation == .cut ? "move" : "copy", forType: Self.markerType)
        if !entries.isEmpty, let archive = entries.first?.url {
            let payload = ArchiveEntriesPayload(archivePath: archive.modelPath, entries: entries.compactMap(\.archivePath))
            if let data = try? JSONEncoder().encode(payload) { marker.setData(data, forType: Self.archiveEntriesType) }
            objects += entries.map { app.dragPasteboard.promiseProvider(forArchiveEntry: $0) }
        }
        objects.append(marker)
        guard pasteboard.writeObjects(objects) else { return false }
        ownedChangeCount = pasteboard.changeCount
        lastOperation = operation
        lastItemCount = items.count
        if operation == .copy {
            if wasCut { endCut(announcing: false) }
        }
        return true
    }

    /// Copy as Path (⇧⌘C; `edit.copyAsPath`): the paths as text in `files.copyAsPath.format`.
    /// Writing text ends a pending cut.
    public func copyPaths(of urls: [URL], format: AppSettings.CopyAsPathFormat? = nil, abbreviatesHome: Bool? = nil, windowID: UUID? = nil) {
        guard !urls.isEmpty else { return }
        let style = format ?? app.settings[AppSettings.Keys.filesCopyAsPathFormat]
        let abbreviate = abbreviatesHome ?? app.settings[AppSettings.Keys.filesCopyAsPathAbbreviateHome]
        let text = urls.map { Self.pathText($0, format: style, abbreviatesHome: abbreviate, home: app.services.homeDirectory) }.joined(separator: "\n")
        copyText(text)
        let message = Self.pathsCopiedText(count: urls.count)
        app.feedback.report(message, category: .clipboard, windowID: windowID)
    }

    /// Copies plain text (Copy Name, Copy Path variants). Writing text ends a pending cut.
    public func copyText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string])
        pasteboard.setString(text, forType: .string)
        ownedChangeCount = pasteboard.changeCount
        lastOperation = nil
        if !cutItemIDs.isEmpty { endCut(announcing: false) }
    }

    /// A string in POSIX shell single quotes: every `'` becomes `'\''`.
    public nonisolated static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The text of a path in a Copy as Path format.
    public nonisolated static func pathText(_ url: URL, format: AppSettings.CopyAsPathFormat, abbreviatesHome: Bool, home: URL) -> String {
        var path = url.modelPath
        if abbreviatesHome, format != .fileURL {
            let homePath = home.modelPath
            if path == homePath { path = "~" } else if path.hasPrefix(homePath + "/") { path = "~" + path.dropFirst(homePath.count) }
        }
        switch format {
        case .quoted: return "\"" + path + "\""
        case .plain: return path
        case .shellEscaped:
            // OPS-014: the POSIX single-quoted form ('/tmp/x/My File.txt', it's → 'it'\''s'); an
            // abbreviated home stays outside the quotes so the shell still expands it (~/'Docs').
            if abbreviatesHome, path == "~" { return "~" }
            if abbreviatesHome, path.hasPrefix("~/") { return "~/" + shellQuoted(String(path.dropFirst(2))) }
            return shellQuoted(path)
        case .fileURL: return url.standardizedFileURL.absoluteString
        }
    }

    // MARK: Ending the cut (OPS-003)

    /// ⎋ in the item list or tree while no rename, drag, infotip or search is active (D-45):
    /// the ghosting ends, the pasteboard keeps the items as a copy. Returns whether ⎋ was used.
    @discardableResult
    public func cancelCut(windowID: UUID? = nil) -> Bool {
        guard hasPendingCut else { return false }
        isCutCancelled = true
        let ids = cutItemIDs
        cutItemIDs = []
        cutPaths = []
        updatePolling()
        invalidateAppearance(of: ids)
        app.feedback.report(Self.cutCancelledText, category: .clipboard, windowID: windowID)
        return true
    }

    /// Compares the change count with ours (poll, activation). A change by anyone else ends the
    /// cut; while the app is active VoiceOver hears "Cut cancelled. The clipboard changed.".
    public func checkPasteboard(announcing: Bool) {
        guard let owned = ownedChangeCount, pasteboard.changeCount != owned else { return }
        ownedChangeCount = nil
        lastOperation = nil
        guard !cutItemIDs.isEmpty else { return }
        endCut(announcing: announcing && app.isApplicationActive)
    }

    private func endCut(announcing: Bool) {
        let ids = cutItemIDs
        cutItemIDs = []
        cutPaths = []
        isCutCancelled = false
        updatePolling()
        invalidateAppearance(of: ids)
        if announcing {
            app.announcements.announce(Announcement(category: .clipboard, key: "cut", text: Self.cutCancelledExternallyText, priority: .low))
        }
    }

    /// Cut items that disappeared leave the cut set (only those).
    public func itemsDisappeared(_ ids: some Sequence<ItemID>) {
        guard !cutItemIDs.isEmpty else { return }
        let removed = cutItemIDs.intersection(ids)
        guard !removed.isEmpty else { return }
        cutItemIDs.subtract(removed)
        cutPaths.subtract(removed.map(\.rawValue))
        updatePolling()
    }

    /// Runs the 0.5 s poll only while a cut is pending and the app is active (no timer otherwise,
    /// so an idle app can enter App Nap).
    public func updatePolling() {
        if hasPendingCut && app.isApplicationActive { poll.start() } else { poll.stop() }
    }

    /// Whether the cut poll runs.
    public var isPolling: Bool { poll.isRunning }

    private func invalidateCutAppearance() {
        invalidateAppearance(of: cutItemIDs)
    }

    private func invalidateAppearance(of ids: Set<ItemID>) {
        guard !ids.isEmpty else { return }
        for tab in app.allTabs { tab.browserView?.invalidateAppearance(of: ids) }
    }

    // MARK: Validation (metadata only, OPS-012)

    /// Paste is possible: file URLs, archive entries or file promises are on the pasteboard.
    public var canPaste: Bool {
        pasteboard.availableType(from: [.fileURL, Self.archiveEntriesType] + DragPasteboard.promiseTypes) != nil
    }

    /// Paste as New File is offered: no file URLs, but an image, text, RTF or a web URL (OPS-008).
    public var canPasteAsNewFile: Bool {
        guard pasteboard.availableType(from: [.fileURL]) == nil else { return false }
        return pasteboard.availableType(from: [.png, .tiff, .rtf, .string, .URL]) != nil
    }

    /// The number of file items for count-aware titles ("Paste 2 Items"): the items MacExplorer
    /// wrote itself, else `nil` (reading the count of foreign content would read contents).
    public var ownedItemCount: Int? {
        guard let owned = ownedChangeCount, owned == pasteboard.changeCount else { return nil }
        return lastItemCount
    }

    @ObservationIgnored private var lastItemCount: Int?

    // MARK: Paste (OPS-004, OPS-009, OPS-008)

    /// Paste into a folder: moves a pending cut of MacExplorer's own pasteboard content, copies
    /// otherwise; `forcesMove` is Move Item Here (⌥⌘V). After a completed move the pasteboard
    /// is cleared and Paste becomes disabled.
    @discardableResult
    public func paste(into folder: URL, origin: OperationOrigin, forcesMove: Bool = false) async -> PasteResult {
        let content = app.dragPasteboard.content(of: pasteboard)
        let isOurCut = lastOperation == .cut && ownedChangeCount == pasteboard.changeCount && !isCutCancelled
            && pasteboard.itemString(forType: Self.markerType) == "move"
        let move = forcesMove || isOurCut
        switch content {
        case .files(let urls):
            if BurnFolders.isBurnFolder(folder) {
                // A burn folder collects aliases (DEV-038); a cut stays on the pasteboard.
                guard let id = await app.operations.submit(.createAliases(targets: urls, in: folder, kind: .pasteAlias), origin: origin) else { return .cancelled }
                return .submitted(jobID: id, isMove: false)
            }
            if move, urls.allSatisfy({ $0.deletingLastPathComponent().modelPath == folder.modelPath }) { return .sameFolder }
            // A cut from a volume that was disconnected meanwhile stays on the pasteboard; Paste
            // says where the items are and works again once the volume is back (DEVICES-G10).
            if move, let volumeName = await disconnectedVolumeName(of: urls) {
                app.feedback.report(Self.cutItemsNotConnectedText(volumeName: volumeName), category: .clipboard, kind: .error,
                                    windowID: origin.windowID, beep: true)
                return .cancelled
            }
            let intent: FileOperationIntent = move ? .move(sources: urls, destination: folder) : .copy(sources: urls, destination: folder)
            guard let id = await app.operations.submit(intent, origin: origin) else { return .cancelled }
            if move {
                let changeCount = pasteboard.changeCount
                Task { [weak self] in
                    guard let self, let state = await self.app.operations.completion(of: id), let outcome = state.outcome, !outcome.wasCancelled else { return }
                    if self.pasteboard.changeCount == changeCount {
                        self.pasteboard.clearContents()
                        self.ownedChangeCount = nil
                        self.lastOperation = nil
                    }
                    self.endCut(announcing: false)
                }
            }
            return .submitted(jobID: id, isMove: move)
        case .archiveEntries(let payload):
            let intent = FileOperationIntent.extract(archive: URL(filePath: payload.archivePath), destination: .here(folder), entries: payload.entries,
                                                     innerFolder: payload.commonInnerFolder, showsFilesWhenComplete: false)
            guard let id = await app.operations.submit(intent, origin: origin) else { return .cancelled }
            return .submitted(jobID: id, isMove: false)
        case .promises(let receivers):
            guard let id = await app.dragPasteboard.receivePromises(receivers, into: folder, origin: origin) else { return .cancelled }
            return .submitted(jobID: id, isMove: false)
        case .webURL, .text, .image, .richText, .none:
            reportNothingToPaste(windowID: origin.windowID)
            return .nothingToPaste
        }
    }

    /// Paste Alias (⌃⌘V, OPS-009): one alias per item; does not consume a cut.
    @discardableResult
    public func pasteAlias(into folder: URL, origin: OperationOrigin) async -> PasteResult {
        guard case .files(let urls) = app.dragPasteboard.content(of: pasteboard) else {
            reportNothingToPaste(windowID: origin.windowID)
            return .nothingToPaste
        }
        guard let id = await app.operations.submit(.createAliases(targets: urls, in: folder, kind: .pasteAlias), origin: origin) else { return .cancelled }
        return .submitted(jobID: id, isMove: false)
    }

    /// Paste as New File (OPS-008): an image becomes "Pasted Image.png", text "Pasted Text.txt",
    /// RTF "Pasted Text.rtf", a web URL an internet shortcut; the new file enters rename mode.
    @discardableResult
    public func pasteAsNewFile(into folder: URL, origin: OperationOrigin) async -> PasteResult {
        var origin = origin
        origin.renamesResult = true
        let content = app.dragPasteboard.newFileContent(of: pasteboard)
        guard let intent = app.dragPasteboard.intent(forNewFile: content, in: folder) else {
            reportNothingToPaste(windowID: origin.windowID)
            return .nothingToPaste
        }
        guard let id = await app.operations.submit(intent, origin: origin) else { return .cancelled }
        return .submitted(jobID: id, isMove: false)
    }

    /// "The items you cut are on “KINGSTON”, which isn't connected." (DEVICES-G10).
    public nonisolated static func cutItemsNotConnectedText(volumeName: String) -> String { loc("clipboard.cutItemsNotConnected \(volumeName)") }

    /// The name of the volume of items none of which can be reached because the volume under
    /// `/Volumes` is not mounted now; `nil` when an item is reachable or the volume is there.
    private func disconnectedVolumeName(of urls: [URL]) async -> String? {
        guard let first = urls.first else { return nil }
        let components = first.modelPath.split(separator: "/", omittingEmptySubsequences: true)
        guard components.count >= 2, components[0] == "Volumes" else { return nil }
        let mountPoint = URL(filePath: "/Volumes/" + components[1], directoryHint: .isDirectory)
        guard app.volumes.volume(mountedAt: mountPoint) == nil else { return nil }
        let fileSystem = app.services.fileSystem
        for url in urls where (try? await fileSystem.item(at: url)) != nil { return nil }
        return FileNameCodec.display(String(components[1]))
    }

    /// "Nothing to paste" in the status bar, as an announcement and with the alert sound (A11Y-G121).
    public func reportNothingToPaste(windowID: UUID?) {
        app.feedback.report(Self.nothingToPasteText, category: .clipboard, kind: .error, windowID: windowID, beep: true, priority: .low)
    }
}
