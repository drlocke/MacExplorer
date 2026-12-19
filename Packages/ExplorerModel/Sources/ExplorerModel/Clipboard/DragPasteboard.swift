import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import Foundation
import UniformTypeIdentifiers

/// Copied or dragged archive entries (DEV-081): the archive and the entry paths.
public nonisolated struct ArchiveEntriesPayload: Codable, Hashable, Sendable {
    /// The archive's path.
    public var archivePath: String
    /// The entry paths inside the archive.
    public var entries: [String]

    /// A payload.
    public init(archivePath: String, entries: [String]) {
        self.archivePath = archivePath
        self.entries = entries
    }

    /// The inner folder the entries share (extraction keeps paths relative to it).
    public var commonInnerFolder: String {
        let folders = entries.map { ($0 as NSString).deletingLastPathComponent }
        guard let first = folders.first else { return "" }
        return folders.allSatisfy { $0 == first } ? first : ""
    }
}

/// What a drop or paste brings, in the order of preference of OPS-035.
public enum DropContent {
    /// File URLs.
    case files([URL])
    /// Entries of an archive MacExplorer browses (DEV-081).
    case archiveEntries(ArchiveEntriesPayload)
    /// File promises (Mail attachments, Photos, archive entries of other apps; OPS-007).
    case promises([NSFilePromiseReceiver])
    /// A web URL with its title (`public.url-name`).
    case webURL(URL, title: String?)
    /// Plain text.
    case text(String)
    /// An image (Paste as New File).
    case image(Data)
    /// RTF text (Paste as New File).
    case richText(Data)
    /// Nothing usable.
    case none
}

/// Receives file promises into a staging folder (OPS-007).
///
/// AppKit lets `NSFilePromiseReceiver.receivePromisedFiles` run only while a drag is performed
/// (`prepareForDragOperation`, `performDragOperation`, `concludeDragOperation`) and raises
/// otherwise. Receiving therefore *begins* synchronously when the drop's contents are read
/// (``DragPasteboard/content(of:destination:)`` inside the drag callback); the job that moves
/// the files into the destination waits for them (``FilePromiseReception/files()``).
public protocol FilePromiseStaging: AnyObject {
    /// Begins receiving the promised files into a new staging folder on the volume of
    /// `destination` (the drop's folder; `nil` when the reader does not know it yet: the
    /// temporary folder's volume); must be called while the drag is performed.
    func begin(_ receivers: [NSFilePromiseReceiver], destination: URL?) throws(ExplorerError) -> FilePromiseReception
    /// Removes a staging folder (after the job, also after a cancelled one).
    func removeStaging(_ folder: URL) async
}

/// Promised files being received into a staging folder (OPS-007).
public final class FilePromiseReception {
    /// The staging folder the promises are fulfilled into.
    public let staging: URL
    private var result: Result<[URL], ExplorerError>?
    private var waiters: [CheckedContinuation<Result<[URL], ExplorerError>, Never>] = []

    /// A reception into `staging`.
    public init(staging: URL) {
        self.staging = staging
    }

    /// Every promise was fulfilled, or receiving failed (the first result counts).
    public func complete(_ result: Result<[URL], ExplorerError>) {
        guard self.result == nil else { return }
        self.result = result
        let waiting = waiters
        waiters = []
        for waiter in waiting { waiter.resume(returning: result) }
    }

    /// The received files (waits until every promise was fulfilled).
    public func files() async throws(ExplorerError) -> [URL] {
        let outcome: Result<[URL], ExplorerError>
        if let result {
            outcome = result
        } else {
            outcome = await withCheckedContinuation { waiters.append($0) }
        }
        return try outcome.get()
    }
}

/// Drag and paste contents (OPS-007, OPS-035, DEV-081): classifies what a drop or paste brings,
/// turns it into operations (file URLs by the volume rule, file promises through a staging
/// folder and the conflict pipeline, web URLs as internet shortcuts, text as "Pasted Text.txt"),
/// and writes drag items (file URLs; file promises for archive entries).
public final class DragPasteboard {
    /// The file promise types (`NSFilePromiseReceiver.readableDraggedTypes`).
    public nonisolated static var promiseTypes: [NSPasteboard.PasteboardType] {
        NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    /// The types item views, segments, nodes and tabs register for drops (the private tab type
    /// included, so a dragged tab is recognised and refused instead of being read as a file).
    public nonisolated static var registeredTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, FileClipboard.archiveEntriesType] + promiseTypes + [.URL, .string, tabType]
    }

    /// `de.macexplorer.MacExplorer.tab`: a dragged tab (its UUID string, TAB-082). MacExplorer's
    /// own drop targets never perform a file operation for it.
    public nonisolated static let tabType = NSPasteboard.PasteboardType("de.macexplorer.MacExplorer.tab")

    /// `de.macexplorer.MacExplorer.folderReference`: a reference to a folder dragged from the
    /// address bar's location icon or a breadcrumb segment (NAV-011, NAV-020); dropped on a folder
    /// it creates an alias (⌥: a copy), never a move.
    public nonisolated static let folderReferenceType = NSPasteboard.PasteboardType("de.macexplorer.MacExplorer.folderReference")

    /// The pasteboard item of a folder-reference drag (the location icon, a breadcrumb segment,
    /// a tab's proxy icon): the file URL, the POSIX path as text (Terminal and text fields insert
    /// it) and the folder-reference marker; a tab's drag also carries ``tabType``.
    public nonisolated static func folderReferenceItem(for url: URL, tabID: UUID? = nil) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setString(url.path(percentEncoded: false), forType: .string)
        item.setString(url.path(percentEncoded: false), forType: folderReferenceType)
        if let tabID { item.setString(tabID.uuidString, forType: tabType) }
        return item
    }

    /// Whether a drag carries a MacExplorer tab (TAB-082: never a file operation).
    public static func isTabDrag(_ pasteboard: any PasteboardAccessing) -> Bool {
        pasteboard.availableType(from: [tabType]) != nil
    }

    /// Whether a drag is a folder reference (NAV-011: a plain drop makes an alias).
    public static func isFolderReference(_ pasteboard: any PasteboardAccessing) -> Bool {
        pasteboard.availableType(from: [folderReferenceType]) != nil
    }

    private unowned let app: AppModel
    /// Receives file promises (the app's live staging; tests inject their own).
    public var staging: any FilePromiseStaging = LiveFilePromiseStaging()

    init(app: AppModel) {
        self.app = app
    }

    /// Whether a pasteboard holds something a folder accepts (metadata only).
    public func hasDroppableContent(_ pasteboard: any PasteboardAccessing) -> Bool {
        pasteboard.availableType(from: Self.registeredTypes) != nil
    }

    /// Reads the contents of a drop or paste (inside the user action only, OPS-012). Drop
    /// targets pass the folder the drop goes into: promised files are received into a staging
    /// folder on its volume, so the move into the destination is a rename (OPS-007).
    public func content(of pasteboard: any PasteboardAccessing, destination: URL? = nil) -> DropContent {
        let files = pasteboard.readFileURLs()
        if !files.isEmpty { return .files(files) }
        if pasteboard.availableType(from: [FileClipboard.archiveEntriesType]) != nil,
           let data = pasteboard.data(forType: FileClipboard.archiveEntriesType),
           let payload = try? JSONDecoder().decode(ArchiveEntriesPayload.self, from: data) {
            return .archiveEntries(payload)
        }
        if pasteboard.availableType(from: Self.promiseTypes) != nil {
            // Promises are received only from a drag that is being performed (AppKit raises
            // otherwise): the drop's contents are read inside the drag callback, so receiving
            // begins now. A paste cannot receive promises.
            guard pasteboard.isDragPasteboard else { return .none }
            let receivers = pasteboard.readFilePromiseReceivers()
            if !receivers.isEmpty {
                beginReceiving(receivers, destination: destination)
                return .promises(receivers)
            }
        }
        if pasteboard.availableType(from: [.URL]) != nil, let url = pasteboard.readWebURLs().first {
            let title = pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name"))
            return .webURL(url, title: title)
        }
        if pasteboard.availableType(from: [.string]) != nil, let text = pasteboard.string(forType: .string), !text.isEmpty {
            return .text(text)
        }
        return .none
    }

    /// The contents for Paste as New File (images and RTF first, OPS-008).
    public func newFileContent(of pasteboard: any PasteboardAccessing) -> DropContent {
        if pasteboard.availableType(from: [.png]) != nil, let data = pasteboard.data(forType: .png) { return .image(data) }
        if pasteboard.availableType(from: [.tiff]) != nil, let data = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) {
            return .image(png)
        }
        if pasteboard.availableType(from: [.rtf]) != nil, let data = pasteboard.data(forType: .rtf) { return .richText(data) }
        if pasteboard.availableType(from: [.URL]) != nil, let url = pasteboard.readWebURLs().first {
            return .webURL(url, title: pasteboard.string(forType: NSPasteboard.PasteboardType("public.url-name")))
        }
        if let text = pasteboard.string(forType: .string), !text.isEmpty { return .text(text) }
        return .none
    }

    /// "Pasted Text.txt" / „Eingefügter Text.txt“, "Pasted Image.png", "Pasted Text.rtf".
    public nonisolated static func pastedTextName(extension fileExtension: String) -> String { loc("paste.newFile.text") + "." + fileExtension } // lint:allow file name: localized base name, then the extension
    /// "Pasted Image.png" / „Eingefügtes Bild.png“.
    public nonisolated static var pastedImageName: String { loc("paste.newFile.image") + ".png" } // lint:allow file name: localized base name, then the extension

    /// The create intent of text, images, RTF and web URLs (OPS-008, OPS-035).
    public func intent(forNewFile content: DropContent, in folder: URL) -> FileOperationIntent? {
        switch content {
        case .text(let text):
            return .newDocument(in: folder, name: Self.pastedTextName(extension: "txt"), content: .data(Data(text.utf8)), kind: .pasteAsNewFile)
        case .richText(let data):
            return .newDocument(in: folder, name: Self.pastedTextName(extension: "rtf"), content: .data(data), kind: .pasteAsNewFile)
        case .image(let data):
            return .newDocument(in: folder, name: Self.pastedImageName, content: .data(data), kind: .pasteAsNewFile)
        case .webURL(let url, let title):
            return .createInternetShortcut(link: url, title: title, in: folder)
        case .files, .archiveEntries, .promises, .none:
            return nil
        }
    }

    // MARK: Performing drops

    /// Performs a drop into a folder with a resolved operation (after DropPolicy and, for write-only
    /// destinations, the drop-box warning inside `performDragOperation`). Returns the job.
    @discardableResult
    public func perform(_ content: DropContent, operation: DropOperation, into folder: URL, origin: OperationOrigin) async -> UUID? {
        switch content {
        case .files(let urls):
            let intent: FileOperationIntent
            switch operation {
            case .move: intent = .move(sources: urls, destination: folder)
            case .copy:
                intent = urls.allSatisfy({ $0.deletingLastPathComponent().modelPath == folder.modelPath }) ? .duplicate(items: urls) : .copy(sources: urls, destination: folder)
            case .alias: intent = .createAliases(targets: urls, in: folder, kind: .createAlias)
            case .moveToTrash:
                return await app.operations.moveToTrash(urls, origin: origin)
            case .deletePermanently:
                return await app.operations.deletePermanently(urls, origin: origin)
            case .addTag(let tag):
                // A tag applied by a drop (a tag node, a Home tag chip, All Tags, a tag view's
                // background) is a recent tag like one applied from a menu (MAC-G021).
                let id = await app.operations.submit(.writeProperties(targets: urls, changes: [.addTags([FinderTag(name: tag.name, color: tag.color)])]),
                                                     origin: origin, checksDestination: false)
                if id != nil { app.stores.tags.recordUsage(of: [tag.name]) }
                return id
            case .none:
                return nil
            }
            return await app.operations.submit(intent, origin: origin, checksDestination: false)
        case .archiveEntries(let payload):
            let intent = FileOperationIntent.extract(archive: URL(filePath: payload.archivePath), destination: .here(folder), entries: payload.entries,
                                                     innerFolder: payload.commonInnerFolder, showsFilesWhenComplete: false)
            return await app.operations.submit(intent, origin: origin, checksDestination: false)
        case .promises(let receivers):
            return await receivePromises(receivers, into: folder, origin: origin)
        case .webURL, .text, .image, .richText:
            guard let intent = intent(forNewFile: content, in: folder) else { return nil }
            return await app.operations.submit(intent, origin: origin, checksDestination: false)
        case .none:
            return nil
        }
    }

    /// Receives file promises into a staging folder on the destination volume, then moves them
    /// into the destination through the conflict pipeline; the staging folder is removed after
    /// the job (OPS-007).
    public func receivePromises(_ receivers: [NSFilePromiseReceiver], into folder: URL, origin: OperationOrigin) async -> UUID? {
        guard let key = Self.receptionKey(receivers), let reception = receptions.removeValue(forKey: key)?.reception else {
            // Receiving did not begin inside the drag (a paste): nothing can be received.
            app.feedback.report(ExplorerError(.unsupported, url: folder).message, category: .operation, kind: .error, windowID: origin.windowID, beep: true)
            return nil
        }
        let staging = self.staging
        let files: [URL]
        do {
            files = try await reception.files()
        } catch {
            app.feedback.report(error.message, category: .operation, kind: .error, windowID: origin.windowID, beep: true)
            await staging.removeStaging(reception.staging)
            return nil
        }
        guard !files.isEmpty,
              let id = await app.operations.submit(.move(sources: files, destination: folder), origin: origin, checksDestination: false) else {
            await staging.removeStaging(reception.staging)
            return nil
        }
        Task { [weak self] in
            _ = await self?.app.operations.completion(of: id)
            await staging.removeStaging(reception.staging)
        }
        return id
    }

    /// Receptions that began inside a drag, by their first receiver, until a drop claims them.
    private var receptions: [ObjectIdentifier: (reception: FilePromiseReception, cleanup: ScheduledWork)] = [:]

    /// How long an unclaimed reception (a refused drop) keeps its staging folder.
    static let unclaimedReceptionLifetime: TimeInterval = 120

    private static func receptionKey(_ receivers: [NSFilePromiseReceiver]) -> ObjectIdentifier? {
        receivers.first.map(ObjectIdentifier.init)
    }

    /// Begins receiving promises (inside the drag callback); a reception no drop claims is removed
    /// after ``unclaimedReceptionLifetime``.
    private func beginReceiving(_ receivers: [NSFilePromiseReceiver], destination: URL?) {
        guard let key = Self.receptionKey(receivers), receptions[key] == nil else { return }
        do {
            let reception = try staging.begin(receivers, destination: destination)
            let staging = self.staging
            let cleanup = app.scheduler.schedule(after: Self.unclaimedReceptionLifetime) { [weak self] in
                guard self?.receptions.removeValue(forKey: key) != nil else { return }
                Task { await staging.removeStaging(reception.staging) }
            }
            receptions[key] = (reception, cleanup)
        } catch {
            Log.ops.error("File promises could not be received: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    // MARK: Drop sources and targets (shared by every drop target)

    /// The comparison key of a URL's volume for the same-volume rule (OPS-022): the mount point of
    /// the listed volume that contains it (one key per mounted volume, like `volumeIdentifierKey`),
    /// else the `/Volumes/<name>` prefix of the path, else the startup volume `/`. The path is compared in
    /// its canonical form, and the startup disk's System and Data volumes count as one volume:
    /// `/Users/alex/a` and `/System/Volumes/Data/Users/alex/b` are on the same volume (they are
    /// one APFS volume group joined by firmlinks). No file-system access (the drag hovers).
    public func volumeKey(for url: URL) -> String {
        let path = Location.canonicalPath(url.modelPath)
        if Location.path(path, isInside: FirmlinkTable.dataVolumeRoot) { return "/" }
        let canonical = URL(filePath: path)
        if let volume = app.volumes.volume(containing: canonical) {
            let mountPoint = volume.mountPoint.modelPath
            if mountPoint == "/" || mountPoint == FirmlinkTable.dataVolumeRoot { return "/" }
            return mountPoint
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        if components.count >= 2, components[0] == "Volumes" { return "/Volumes/" + components[1] }
        return "/"
    }

    /// The drop sources of dragged file URLs for a target: a URL is a folder when it has a
    /// directory path or contains the target folder (OPS-039, pasteboard URLs of other apps have
    /// no trailing slash); read-only volumes come from the app's volume list.
    public func dropSources(for urls: [URL], target: DropTarget) -> [DropSource] {
        var targetPath: String?
        if case .folder(let folder, _, _, _) = target { targetPath = folder.modelPath }
        return urls.map { url in
            let path = url.modelPath
            let containsTarget = targetPath.map { $0 == path || $0.hasPrefix(path == "/" ? "/" : path + "/") } ?? false
            return DropSource(url: url, isFolder: url.hasDirectoryPath || containsTarget, volumeID: volumeKey(for: url),
                              isOnReadOnlyVolume: app.volumes.volume(containing: url)?.isReadOnly ?? false)
        }
    }

    /// The drop sources of MacExplorer's own dragged items (their kinds are known: packages
    /// count as files).
    public func dropSources(for items: [FileItem]) -> [DropSource] {
        items.map { item in
            DropSource(url: item.url, isFolder: item.isFolderLike && item.kind != .package, volumeID: volumeKey(for: item.url),
                       isOnReadOnlyVolume: app.volumes.volume(containing: item.url)?.isReadOnly ?? false)
        }
    }

    /// The drop target of a folder (an item row, a breadcrumb segment of a folder): read-only
    /// when `isReadOnly` says so or its volume is read-only.
    public func dropTarget(forFolder folder: URL, isReadOnly: Bool? = nil, accessClass: FolderAccessClass? = nil) -> DropTarget {
        let url = URL(filePath: folder.modelPath, directoryHint: .isDirectory)
        let readOnly = isReadOnly ?? (app.volumes.volume(containing: url)?.isReadOnly ?? false)
        return .folder(url, volumeID: volumeKey(for: url), isReadOnly: readOnly, accessClass: accessClass)
    }

    /// The drop target of an item row (folders, volumes, and aliases or symbolic links to folders):
    /// a link drops into its resolved target, so dragging folder `A` onto a link to `A/B` is
    /// refused while it hovers (OPS-039); `nil` for items that are not drop targets. Uses the
    /// link target loaded with the row's details (no file-system access while the drag hovers).
    public func dropTarget(forItem item: FileItem, accessClass: FolderAccessClass? = nil) -> DropTarget? {
        switch item.kind {
        case .folder, .volume:
            return dropTarget(forFolder: item.url, isReadOnly: item.flags.contains(.readOnly) ? true : nil, accessClass: accessClass)
        case .alias, .symlink:
            guard item.flags.contains(.linkTargetIsDirectory), let target = item.linkTarget else { return nil }
            return dropTarget(forFolder: target, accessClass: accessClass)
        default:
            return nil
        }
    }

    /// The drop target of a location (tabs TAB-029, breadcrumb segments NAV-019, the location
    /// icon, the background of a tab): the provider's drop behaviour; locations no provider
    /// serves use the fixed rules (folders transfer, Applications drops into /Applications, the
    /// Trash moves to the Trash, a tag view adds the tag, everything else refuses).
    public func dropTarget(for location: Location) -> DropTarget {
        let capabilities = app.locationProviders.capabilities(for: location)
        let behavior = capabilities == .none ? Self.fallbackDropBehavior(for: location) : capabilities.dropBehavior
        switch behavior {
        case .transfer:
            guard let folder = capabilities.pasteDestination ?? Self.fallbackDropDestination(for: location) else { return .refusing }
            // A shown location knows its access class (write-only drop boxes, NAV-G022).
            let accessClass = app.directoryModels.existingModel(for: location)?.accessClass
            let refusesPastes = capabilities != .none && !capabilities.canPaste
            return dropTarget(forFolder: folder, isReadOnly: refusesPastes ? true : nil, accessClass: accessClass)
        case .moveToTrash:
            return .trash
        case .addTag(let tag):
            return .tag(tag)
        case .refuse:
            return .refusing
        }
    }

    /// The drop target of a navigation-pane node (PANE-026, OPS-033, MAC-G021).
    public func dropTarget(for destination: NavigationDropDestination) -> DropTarget {
        switch destination {
        case .folder(let url): dropTarget(forFolder: url)
        case .trash: .trash
        case .tag(let tag): .tag(tag)
        case .refuse: .refusing
        }
    }

    /// The drop behaviour of a location without a provider.
    public nonisolated static func fallbackDropBehavior(for location: Location) -> LocationDropBehavior {
        switch location {
        case .folder: .transfer
        case .special(.applications): .transfer
        case .trash: .moveToTrash
        case .tag(let tag): .addTag(tag)
        default: .refuse
        }
    }

    /// The folder drops on a location without a provider go into.
    public nonisolated static func fallbackDropDestination(for location: Location) -> URL? {
        switch location {
        case .folder(let url): url
        case .special(.applications): URL(filePath: "/Applications", directoryHint: .isDirectory)
        default: nil
        }
    }

    /// The decision for a drag over a target at this moment (`draggingUpdated` and the drop use
    /// the same call, so the caption always equals the performed operation, A11Y-G111): file URLs
    /// follow ``DropPolicy``; drags without file URLs (promises, web links, text) copy into
    /// folders and are refused elsewhere; MacExplorer's own tab drags are refused (TAB-082) and
    /// folder references from the address bar create aliases (NAV-011). The drag's
    /// secondary-button state comes from ``beginDrag(sequenceNumber:isSecondaryButton:)``.
    public func decision(for pasteboard: any PasteboardAccessing, sequenceNumber: Int?, target: DropTarget, sourceMask: NSDragOperation,
                         modifierFlags: NSEvent.ModifierFlags, sources: [DropSource]? = nil) -> DropDecision {
        if case .refusing = target { return .refused }
        // A dragged tab is a folder reference for other apps only (TAB-082).
        if Self.isTabDrag(pasteboard) { return .refused }
        let isFolderReference = Self.isFolderReference(pasteboard)
        let sources = sources ?? dropSources(for: pasteboard.readFileURLs(), target: target)
        let isSecondary = sequenceNumber.map(isSecondaryButtonDrag) ?? false
        guard !sources.isEmpty else {
            guard case .folder(_, _, let isReadOnly, _) = target, !isReadOnly, hasDroppableContent(pasteboard) else { return .refused }
            return DropDecision(operation: .copy, showsMenu: false, needsDropBoxWarning: false)
        }
        return DropOperationResolver.decide(sources: sources, target: target, sourceMask: sourceMask, modifierFlags: modifierFlags,
                                            isSecondaryButton: isSecondary, settings: app.settings, isFolderReference: isFolderReference)
    }

    // MARK: Secondary-button drags (OPS-025)

    /// The drags MacExplorer started, by dragging-session sequence number, with whether the
    /// secondary (right) mouse button started them. Every drop target, in any package, asks
    /// ``isSecondaryButtonDrag(_:)`` so a right-drag from the item list shows the drop menu over
    /// the navigation pane, a tab or a breadcrumb segment too.
    private var ownDrags: [Int: Bool] = [:]

    /// A drag started in MacExplorer (the drag source calls it with
    /// `NSDraggingSession.draggingSequenceNumber`).
    public func beginDrag(sequenceNumber: Int, isSecondaryButton: Bool) {
        if ownDrags.count > 32 { ownDrags.removeAll() }
        ownDrags[sequenceNumber] = isSecondaryButton
    }

    /// The drag ended (`draggingSession(_:endedAt:operation:)`).
    public func endDrag(sequenceNumber: Int) {
        ownDrags[sequenceNumber] = nil
    }

    /// Whether the drag with `sequenceNumber` is MacExplorer's own.
    public func isOwnDrag(_ sequenceNumber: Int) -> Bool { ownDrags[sequenceNumber] != nil }

    /// Whether the drag with `sequenceNumber` was started with the secondary mouse button (the
    /// drop menu is shown at the drop, OPS-025).
    public func isSecondaryButtonDrag(_ sequenceNumber: Int) -> Bool { ownDrags[sequenceNumber] ?? false }

    // MARK: Drops onto archives (OPS-032)

    /// Adds dropped files to a ZIP archive in the item list (OPS-032): one archive-update job with
    /// progress and the conflict dialog for existing entry names; the files become top-level
    /// entries. Returns the job, `nil` when nothing was dropped or the archive refuses drops.
    @discardableResult
    public func performArchiveDrop(_ content: DropContent, onto archive: URL, origin: OperationOrigin) async -> UUID? {
        guard DropPolicy.acceptsDrops(onArchive: archive), case .files(let urls) = content, !urls.isEmpty else { return nil }
        return await app.operations.submit(.addToArchive(archive: archive, items: urls, innerFolder: ""), origin: origin, checksDestination: false)
    }

    // MARK: Writing drags

    /// The pasteboard writers of dragged items: file URLs, and file promises for archive entries
    /// (DEV-081) so other apps receive real files.
    public func draggingWriters(for items: [FileItem]) -> [any NSPasteboardWriting] {
        items.map { item in
            item.archivePath != nil ? promiseProvider(forArchiveEntry: item) as any NSPasteboardWriting : item.url as NSURL
        }
    }

    /// A file promise for an archive entry: the entry is extracted when the receiver asks.
    public func promiseProvider(forArchiveEntry item: FileItem) -> NSFilePromiseProvider {
        let entry = item.archivePath ?? ""
        let archive = item.url
        let quickLook = app.services.quickLook
        let type = item.contentType ?? UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
        let delegate = ArchiveEntryPromiseDelegate(fileName: item.name) { target in
            let extracted = try await quickLook.extractArchiveEntry(entry, of: archive)
            try ArchiveEntryPromiseDelegate.copyItem(at: extracted, to: target)
        }
        let provider = RetainingFilePromiseProvider(fileType: type.identifier, delegate: delegate)
        provider.retainedDelegate = delegate
        return provider
    }
}

extension DragPasteboard {
    /// A file promise for a file on a camera or phone (DEV-028, drag-out): the original file is
    /// downloaded when the receiver asks; `nil` for other items or without a device browser.
    public func promiseProvider(forDeviceFile item: FileItem) -> NSFilePromiseProvider? {
        guard case .deviceFile(let device, let path)? = VirtualItems.target(of: item), let download = app.devices.downloader else { return nil }
        let type = item.contentType ?? UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
        let delegate = ArchiveEntryPromiseDelegate(fileName: item.name) { target in
            let folder = URL.temporaryDirectory.appending(components: "MacExplorer", "Devices", UUID().uuidString, directoryHint: .isDirectory) // posix-name: a generated UUID folder
            let downloaded = try await download(path, device, folder)
            try ArchiveEntryPromiseDelegate.copyItem(at: downloaded, to: target)
        }
        let provider = RetainingFilePromiseProvider(fileType: type.identifier, delegate: delegate)
        provider.retainedDelegate = delegate
        return provider
    }
}

/// A promise provider that keeps its delegate alive (NSFilePromiseProvider holds it weakly).
nonisolated final class RetainingFilePromiseProvider: NSFilePromiseProvider {
    var retainedDelegate: AnyObject?
}

/// The delegate of an archive entry promise: writes the extracted entry to the receiver's
/// destination. Built nonisolated: AppKit calls it on its promise queue.
///
/// The SDK marks `fileNameForType` and `operationQueue(for:)` as main-actor requirements, and the
/// witnesses inherit that isolation even in a nonisolated class. Foundation calls both on its file
/// coordination queue when the receiver asks through file coordination (for example 3D slicers),
/// so the main-actor check trapped (INSIGHTS.md); the witnesses are `nonisolated` explicitly.
nonisolated final class ArchiveEntryPromiseDelegate: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
    // @unchecked: immutable after init; the write closure is @Sendable.
    private let fileName: String
    private let write: @Sendable (URL) async throws -> Void
    private let queue = OperationQueue()

    init(fileName: String, write: @escaping @Sendable (URL) async throws -> Void) {
        self.fileName = fileName
        self.write = write
        queue.qualityOfService = .userInitiated
        super.init()
    }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        fileName
    }

    nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue { queue }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
        let write = self.write
        let completion = UncheckedCompletion(handler: completionHandler)
        Task.detached {
            do {
                try await write(url)
                completion.handler(nil)
            } catch {
                completion.handler(error)
            }
        }
    }

    static func copyItem(at source: URL, to target: URL) throws {
        let status = copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE))
        guard status == 0 else { throw ExplorerError.posix(errno, url: target) }
    }
}

/// Carries AppKit's completion handler into a task.
nonisolated struct UncheckedCompletion: @unchecked Sendable {
    // @unchecked: AppKit's promise completion handler may be called from any thread.
    let handler: ((any Error)?) -> Void
}

/// The production staging of file promises: an item replacement directory on the destination's
/// volume (so the job's move into the destination is a rename), created synchronously inside the
/// drag callback (one `mkdir`); the receivers write into it on a private operation queue, and the
/// job then moves the files into the destination through the conflict pipeline.
public final class LiveFilePromiseStaging: FilePromiseStaging {
    /// Asks a receiver to write its promised files into a folder and to report every file (or
    /// error) to the reader on the queue: `receivePromisedFiles(atDestination:options:operationQueue:reader:)`.
    /// Tests fulfil promises themselves, since AppKit receives only during a real drag.
    public typealias Receive = (NSFilePromiseReceiver, URL, OperationQueue, @escaping @Sendable (URL, (any Error)?) -> Void) -> Void

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 2
        return queue
    }()
    private let receive: Receive
    private let temporaryDirectory: URL

    /// A staging service.
    /// - Parameters:
    ///   - temporaryDirectory: the fallback volume when the destination is unknown or refuses a
    ///     staging folder (read-only or network volumes without item replacement folders).
    ///   - receive: receives one receiver's promises (AppKit's by default).
    public init(temporaryDirectory: URL = URL.temporaryDirectory, receive: @escaping Receive = LiveFilePromiseStaging.receiveWithAppKit) {
        self.temporaryDirectory = temporaryDirectory
        self.receive = receive
    }

    /// AppKit's receiving.
    public static let receiveWithAppKit: Receive = { receiver, folder, queue, reader in
        receiver.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: queue, reader: reader)
    }

    public func begin(_ receivers: [NSFilePromiseReceiver], destination: URL?) throws(ExplorerError) -> FilePromiseReception {
        let staging = try Self.makeStagingFolder(appropriateFor: destination, fallback: temporaryDirectory)
        let reception = FilePromiseReception(staging: staging)
        let expected = receivers.reduce(0) { $0 + max(1, $1.fileNames.count) }
        let collector = PromiseCollector(expected: expected, completion: Self.completion(for: reception))
        let reader = Self.reader(collector)
        for receiver in receivers {
            receive(receiver, staging, queue, reader)
        }
        return reception
    }

    /// Creates a new staging folder on the volume of `destination` (an item replacement directory
    /// the system removes at the latest at the next startup), on the volume of `fallback` when
    /// the destination is unknown or its volume refuses one.
    ///
    /// This is the one place the model creates a folder itself: AppKit asks for the promise
    /// destination synchronously inside `performDragOperation`, before any service call could
    /// answer, and the item replacement directory is a single `mkdir` the system cleans up. The
    /// service seam is ``FilePromiseStaging`` (tests inject their own staging).
    public nonisolated static func makeStagingFolder(appropriateFor destination: URL?, fallback: URL) throws(ExplorerError) -> URL {
        if let destination, let folder = try? replacementDirectory(appropriateFor: destination) {
            return folder
        }
        do {
            return try replacementDirectory(appropriateFor: fallback)
        } catch {
            throw ExplorerError(error, url: destination)
        }
    }

    /// A new item replacement directory on the volume of `url`.
    private nonisolated static func replacementDirectory(appropriateFor url: URL) throws -> URL {
        try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true) // lint:allow file promise staging folder, created synchronously in the drop callback (OPS-007)
    }

    public func removeStaging(_ folder: URL) async {
        await Self.remove(folder)
    }

    private nonisolated static func remove(_ folder: URL) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "de.macexplorer.model.promises.cleanup").async {
                try? FileManager.default.removeItem(at: folder) // lint:allow file promise staging folder cleanup (OPS-007)
                continuation.resume()
            }
        }
    }

    /// Hands the collected result to the reception on the main actor.
    private nonisolated static func completion(for reception: FilePromiseReception) -> @Sendable (Result<[URL], ExplorerError>) -> Void {
        let box = UncheckedReception(reception: reception)
        return { @Sendable result in
            Task { @MainActor in box.reception.complete(result) }
        }
    }

    /// Builds the reader in a nonisolated context: AppKit calls it on the operation queue.
    private nonisolated static func reader(_ collector: PromiseCollector) -> @Sendable (URL, (any Error)?) -> Void {
        { @Sendable url, error in collector.add(url, error: error) }
    }
}

/// Carries a reception (main-actor state) into the completion closure; it is only touched on
/// the main actor.
nonisolated struct UncheckedReception: @unchecked Sendable {
    // @unchecked: the reception is used only inside `MainActor` tasks.
    let reception: FilePromiseReception
}

/// Collects the files of the promise receivers of one drop: when every promise reported, the
/// files (or, when none arrived, the first error) go to the completion.
nonisolated final class PromiseCollector: @unchecked Sendable {
    // @unchecked: every access goes through `lock`; `completion` is immutable.
    private let lock = NSLock()
    private var urls: [URL] = []
    private var failure: (any Error)?
    private var remaining: Int
    private let completion: @Sendable (Result<[URL], ExplorerError>) -> Void

    init(expected: Int, completion: @escaping @Sendable (Result<[URL], ExplorerError>) -> Void) {
        remaining = expected
        self.completion = completion
    }

    func add(_ url: URL, error: (any Error)?) {
        let finished: (done: Bool, urls: [URL], failure: (any Error)?) = lock.withLock {
            if let error { failure = failure ?? error } else { urls.append(url) }
            remaining -= 1
            return (remaining == 0, urls, failure)
        }
        guard finished.done else { return }
        if let error = finished.failure, finished.urls.isEmpty {
            completion(.failure(ExplorerError(error, url: nil)))
        } else {
            completion(.success(finished.urls))
        }
    }
}
