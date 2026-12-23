import ExplorerCore
import ExplorerOperations
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// Turns items of any surface into Quick Look items (MAC-G008, MAC-G010):
///
/// - Folder views, search results, Home, Gallery, This Mac volumes and mounted shares: the
///   item's file URL. Virtual items (hosts, unmounted shares, tags, libraries) have none: Space
///   beeps with a visible message (A11Y-G121).
/// - Trash items keep their original name as the panel title; items the Quick Look service
///   cannot read are cloned into the temporary preview folder.
/// - Archive entries are extracted on demand (read-only, with the archive's quarantine) into
///   `…/MacExplorer/QuickLook/<session>/…`; the folder is removed when the panel closes, at
///   launch and when older than 24 hours. Encrypted entries use the password remembered for this
///   session (DEV-085).
/// - Cloud-only files with `view.quickLook.downloadCloudFiles` off show only their thumbnail,
///   never downloading the file.
/// - Quarantined web files (HTML, web archives, SVG, MHTML) show the "Preview blocked for a
///   downloaded web file" placeholder while `view.preview.blockDownloadedWebFiles` is on, unless
///   Preview Anyway allowed the file for this session (``permissions``, shared with the preview
///   pane's `PreviewProviderRegistry`).
public final class QuickLookItemResolver {
    /// The session allow-list of Preview Anyway and remote content (the app passes the same
    /// instance to ExplorerPreview's registry).
    public let permissions: PreviewSessionPermissions

    private unowned let app: AppModel

    init(app: AppModel, permissions: PreviewSessionPermissions = PreviewSessionPermissions()) {
        self.app = app
        self.permissions = permissions
    }

    /// "Preview blocked for a downloaded web file" / „Vorschau für eine geladene Webdatei blockiert“.
    public nonisolated static var blockedWebFileText: String { loc("quickLook.blockedWebFile") }
    /// "Nothing to preview" / „Keine Vorschau verfügbar“ (Space on a virtual item).
    public nonisolated static var nothingToPreviewText: String { loc("quickLook.nothingToPreview") }

    /// Whether a file is a web file type whose previews are blocked when quarantined (MAC-G010):
    /// `public.html`, `com.apple.webarchive`, `public.svg-image`, MHTML.
    public nonisolated static func isWebFileType(_ url: URL) -> Bool {
        let fileExtension = url.pathExtension.lowercased()
        if fileExtension == "mht" || fileExtension == "mhtml" { return true }
        guard let type = UTType(filenameExtension: fileExtension) else { return false }
        return type.conforms(to: .html) || type.conforms(to: .webArchive) || type.conforms(to: .svg)
    }

    // MARK: Items

    /// The Quick Look item of one item shown in `location`.
    public func item(for fileItem: FileItem, in location: Location?) async -> QuickLookItem {
        guard fileItem.kind != .virtual, !VirtualItems.isVirtual(fileItem) else {
            return QuickLookItem(itemID: fileItem.id, url: nil, title: fileItem.displayName)
        }
        // The panel title is the name the view shows: without its extension while
        // `view.showFileNameExtensions` is off (MAC-G002).
        let title = DisplayNameFormatter(showsExtensions: app.settings[AppSettings.Keys.viewShowFileNameExtensions]).displayName(for: fileItem)
        if fileItem.kind == .alias || fileItem.kind == .symlink {
            // An alias or symbolic link previews its target, a broken one the link file itself
            // (MAC-G002); the title stays the name shown in the view.
            let target: URL? = if let known = fileItem.linkTarget {
                app.userFacingURL(known)
            } else {
                await QuickLookItem(itemID: fileItem.id, url: fileItem.url, title: title).resolvingLinks().url
            }
            return QuickLookItem(itemID: fileItem.id, url: await previewURL(ofTarget: target, title: title), title: title)
        }
        let quickLook = app.services.quickLook
        if fileItem.kind == .archiveEntry || (fileItem.archivePath != nil && !fileItem.isFolderLike) {
            // An encrypted entry previews with the password remembered for this session (DEV-085);
            // the panel never asks, because it prepares every visible item.
            let password = (app.services.jobs as? LiveJobFactory)?.passwords.rememberedPassword(for: fileItem.url)
            guard let entry = fileItem.archivePath,
                  let copy = try? await quickLook.extractArchiveEntry(entry, of: fileItem.url, password: password) else {
                return QuickLookItem(itemID: fileItem.id, url: nil, title: title)
            }
            return QuickLookItem(itemID: fileItem.id, url: copy, title: title)
        }
        if case .trash? = location, !fileItem.isFolderLike, !(await isReadable(fileItem.url)),
           let clone = try? await quickLook.cloneForPreview(fileItem.url) {
            return QuickLookItem(itemID: fileItem.id, url: clone, title: title)
        }
        if isDataless(fileItem), !app.settings[AppSettings.Keys.viewQuickLookDownloadCloudFiles] {
            guard let thumbnail = await quickLook.thumbnailFile(for: fileItem.url, title: title) else {
                return QuickLookItem(itemID: fileItem.id, url: nil, title: title)
            }
            return QuickLookItem(itemID: fileItem.id, url: thumbnail, title: title)
        }
        if await isBlocked(fileItem.url),
           let placeholder = await quickLook.blockedWebFilePlaceholder(for: fileItem.url, text: Self.blockedWebFileText) {
            return QuickLookItem(itemID: fileItem.id, url: placeholder, title: title)
        }
        return QuickLookItem(itemID: fileItem.id, url: fileItem.url, title: title)
    }

    /// What previews the target of a link: its thumbnail while it is only in the cloud and Quick
    /// Look may not download (`view.quickLook.downloadCloudFiles`), like for the file itself.
    private func previewURL(ofTarget target: URL?, title: String) async -> URL? {
        guard let target, !app.settings[AppSettings.Keys.viewQuickLookDownloadCloudFiles] else { return target }
        let isCloudOnly: Bool
        do {
            isCloudOnly = isDataless(try await app.services.fileSystem.item(at: target))
        } catch {
            // Below a folder that is only in the cloud.
            isCloudOnly = (error as? ExplorerError)?.kind == .notDownloaded
        }
        guard isCloudOnly else { return target }
        return await app.services.quickLook.thumbnailFile(for: target, title: title)
    }

    /// Whether the file's preview is blocked (MAC-G010).
    public func isBlocked(_ url: URL) async -> Bool {
        guard app.settings[AppSettings.Keys.viewPreviewBlockDownloadedWebFiles], Self.isWebFileType(url), !permissions.isPreviewAllowed(for: url) else {
            return false
        }
        return await app.services.quickLook.isBlockedWebFile(url)
    }

    private func isDataless(_ item: FileItem) -> Bool {
        if item.flags.contains(.dataless) { return true }
        if case .cloudOnly? = item.cloudStatus { return true }
        return false
    }

    private func isReadable(_ url: URL) async -> Bool {
        (try? await app.services.fileSystem.readBytes(of: url, in: 0..<1)) != nil
    }

    // MARK: Snapshots

    /// The snapshot of a tab's selection (`view.quickLook.scope`, MAC-G002); `nil` when nothing
    /// can be previewed.
    public func snapshot(for tab: TabModel, isCollection: Bool = false) async -> QuickLookSnapshot? {
        let selected = tab.selection.selectedItems
        let visibleIDs = tab.browserView?.visibleItemIDs
        let visible: [FileItem]
        if tab.location == .gallery {
            // The Gallery is a collection in timeline order: → in the panel goes to the next
            // photo of the timeline, whatever the scope setting (PANE-067, MAC-G002).
            let timeline = await app.gallery.timeline(for: tab)
            visible = timeline.itemIDs.compactMap { tab.contents.anyItem(withID: $0) }
            return await snapshot(selection: selected, focused: tab.selection.focusedID, visible: visible, location: tab.location, isCollection: true)
        }
        if isCollection || app.settings[AppSettings.Keys.viewQuickLookScope] == .folder {
            visible = tab.contents.displayedRows.map { tab.contents.snapshot[$0] }
        } else {
            visible = visibleIDs?.compactMap { tab.contents.item(withID: $0) } ?? selected
        }
        return await snapshot(selection: selected, focused: tab.selection.focusedID, visible: visible, location: tab.location, isCollection: isCollection)
    }

    /// The snapshot of explicit items (navigation pane rows, Home sections, Gallery).
    public func snapshot(selection: [FileItem], focused: ItemID?, visible: [FileItem], location: Location?, isCollection: Bool = false) async -> QuickLookSnapshot? {
        let scope = app.settings[AppSettings.Keys.viewQuickLookScope]
        let usesVisible = isCollection || (scope == .folder && selection.count == 1)
        var prepared: [ItemID: QuickLookItem] = [:]
        let needed = usesVisible ? visible : selection
        for item in needed where prepared[item.id] == nil {
            prepared[item.id] = await self.item(for: item, in: location)
        }
        let selectionItems = selection.map { prepared[$0.id] ?? QuickLookItem(itemID: $0.id, url: nil, title: $0.displayName) }
        let visibleItems = visible.map { prepared[$0.id] ?? QuickLookItem(itemID: $0.id, url: nil, title: $0.displayName) }
        return QuickLookSnapshot.make(selection: selectionItems, focused: focused, visibleItems: visibleItems, scope: scope, isCollection: isCollection)
    }

    // MARK: Panel

    /// Space (`file.quickLook`): opens or closes the panel of the tab's window; beeps with a
    /// message when nothing can be previewed.
    @discardableResult
    public func toggle(in tab: TabModel, fullScreen: Bool = false) async -> Bool {
        guard let preview = tab.window?.preview else { return false }
        if preview.isQuickLookVisible, !fullScreen {
            preview.closeQuickLook()
            return true
        }
        guard let snapshot = await snapshot(for: tab) else {
            app.feedback.report(Self.nothingToPreviewText, category: .feedback, kind: .error, windowID: tab.window?.id, beep: true, priority: .low)
            return false
        }
        if fullScreen { preview.openQuickLook(snapshot, fullScreen: true) } else { preview.toggleQuickLook(snapshot) }
        return true
    }

    /// The selection changed while the panel is open.
    public func selectionDidChange(in tab: TabModel) async {
        guard let preview = tab.window?.preview, preview.isQuickLookVisible, let snapshot = await snapshot(for: tab) else { return }
        preview.quickLookSelectionDidChange(snapshot)
    }

    /// Preview Anyway (PANE-095): allows the file for this session and reloads the preview pane
    /// and the panel.
    public func allowPreview(of url: URL, in window: WindowModel?) {
        permissions.allowPreview(of: url)
        window?.preview?.refreshPreviewPane()
        if let tab = window?.activeTab {
            Task { await self.selectionDidChange(in: tab) }
        }
    }

    /// The panel closed: the session's temporary preview folder is removed.
    public func panelDidClose() async {
        await app.services.quickLook.removeTemporaryFiles(olderThan: nil)
    }
}
