import AppKit
import ExplorerCore
import Foundation
import Quartz

/// One item of the Quick Look panel (MAC-G002): an immutable `QLPreviewItem`.
///
/// `previewItemTitle` is the display name exactly as the view shows it; the display state
/// (page, zoom, playback position) stored for the URL during the session is handed back when
/// the panel returns to the item (MAC-G001).
public final class PreviewEntry: NSObject, QLPreviewItem, @unchecked Sendable {
    /// The identity of the item in the view (selection sync).
    public let itemID: ItemID
    /// The file Quick Look shows (for links: the resolved target; `nil` while an archive entry
    /// extracts, which shows the panel's loading state).
    public let url: URL?
    public let title: String
    private let displayState: Any?

    public init(itemID: ItemID, url: URL?, title: String, displayState: Any? = nil) {
        self.itemID = itemID
        self.url = url
        self.title = title
        self.displayState = displayState
    }

    public var previewItemURL: URL? { url }
    public var previewItemTitle: String? { title }
    public var previewItemDisplayState: Any? { displayState }

    /// The same entry with another display state.
    func with(displayState: Any?) -> PreviewEntry {
        PreviewEntry(itemID: itemID, url: url, title: title, displayState: displayState)
    }
}

/// An item offered to Quick Look by a surface (the model's `QuickLookItemResolver` builds
/// them from `FileItem`s: Trash items with their original names, archive entries extracted,
/// cloud files per `view.quickLook.downloadCloudFiles`, MAC-G008).
public struct QuickLookItem: Sendable, Hashable {
    public var itemID: ItemID
    /// The file URL; `nil` for virtual items (This Mac, network hosts, tags), which are skipped.
    public var url: URL?
    /// The display name as the view shows it.
    public var title: String

    public init(itemID: ItemID, url: URL?, title: String) {
        self.itemID = itemID
        self.url = url
        self.title = title
    }

    /// An item for a file URL.
    public init(url: URL, title: String? = nil) {
        self.init(itemID: ItemID(url: url), url: url, title: title ?? url.lastPathComponent)
    }

    /// Whether Quick Look can show the item (it has a file URL).
    public var isPreviewable: Bool { url != nil }

    /// Resolves an alias or symbolic link to its target; a broken link previews the link file
    /// itself (MAC-G002). Metadata only.
    public func resolvingLinks() async -> QuickLookItem {
        guard let url else { return self }
        let resolved = await PreviewWork.shared.probe { _ -> URL? in
            guard let values = try? url.resourceValues(forKeys: [.isAliasFileKey, .isSymbolicLinkKey]) else { return nil }
            if values.isSymbolicLink == true { return LinkResolver.resolveTarget(of: url, kind: .symlink) }
            if values.isAliasFile == true { return LinkResolver.resolveTarget(of: url, kind: .alias) }
            return nil
        }
        guard let resolved else { return self }
        var copy = self
        copy.url = resolved
        return copy
    }
}

/// The models of MAC-G002.
public enum QuickLookModel: Sendable, Hashable {
    /// The selected items (default, `view.quickLook.scope = selection`).
    case selection
    /// Every visible item of the view when one item is selected (`scope = folder`).
    case folder
    /// The whole visible collection (Gallery, slide show), independent of the setting.
    case collection
}

/// A value snapshot of the panel's items (MAC-G002): taken when the panel opens and at each
/// reload, so a background refresh never changes indices under the open panel.
public struct QuickLookSnapshot: Sendable, Hashable {
    public var items: [QuickLookItem]
    /// The index the panel starts at.
    public var startIndex: Int
    public var model: QuickLookModel

    public init(items: [QuickLookItem], startIndex: Int, model: QuickLookModel) {
        self.items = items
        self.startIndex = items.isEmpty ? 0 : min(max(0, startIndex), items.count - 1)
        self.model = model
    }

    /// Builds the snapshot of a surface; `nil` when nothing can be previewed (the command
    /// beeps and the panel does not open).
    ///
    /// - Parameters:
    ///   - selection: the selected items in view order.
    ///   - focused: the focused (anchor) item.
    ///   - visibleItems: every visible item of the view in view order (collapsed groups and
    ///     filtered-out items excluded).
    ///   - scope: `view.quickLook.scope`.
    ///   - isCollection: Gallery and slide show surfaces.
    public static func make(selection: [QuickLookItem], focused: ItemID?, visibleItems: [QuickLookItem], scope: AppSettings.QuickLookScope,
                            isCollection: Bool = false) -> QuickLookSnapshot? {
        let previewableSelection = selection.filter(\.isPreviewable)
        let model: QuickLookModel
        let items: [QuickLookItem]
        if isCollection {
            model = .collection
            items = visibleItems.filter(\.isPreviewable)
        } else if scope == .folder, selection.count == 1 {
            model = .folder
            items = visibleItems.filter(\.isPreviewable)
        } else {
            model = .selection
            items = previewableSelection
        }
        guard !items.isEmpty else { return nil }
        let anchor = focused ?? previewableSelection.first?.itemID
        let start = anchor.flatMap { id in items.firstIndex { $0.itemID == id } }
            ?? previewableSelection.first.flatMap { first in items.firstIndex { $0.itemID == first.itemID } }
            ?? 0
        return QuickLookSnapshot(items: items, startIndex: start, model: model)
    }

    /// The index of an item.
    public func index(of itemID: ItemID) -> Int? { items.firstIndex { $0.itemID == itemID } }
}

/// The `QLPreviewPanelDataSource` of one surface (MAC-G002). It serves the snapshot and keeps
/// the display states per URL for the session.
@MainActor
public final class QuickLookDataSource: NSObject, QLPreviewPanelDataSource {
    /// The items the panel shows.
    public private(set) var snapshot: QuickLookSnapshot?
    /// The display states by URL (page, zoom and playback position come back, MAC-G001).
    private var displayStates: [URL: Any] = [:]

    public override init() {}

    /// Replaces the snapshot.
    public func setSnapshot(_ snapshot: QuickLookSnapshot?) { self.snapshot = snapshot }

    /// The number of items.
    public var count: Int { snapshot?.items.count ?? 0 }

    /// The entry at an index, with the stored display state.
    public func entry(at index: Int) -> PreviewEntry? {
        guard let snapshot, snapshot.items.indices.contains(index) else { return nil }
        let item = snapshot.items[index]
        return PreviewEntry(itemID: item.itemID, url: item.url, title: item.title, displayState: item.url.flatMap { displayStates[$0.standardizedFileURL] })
    }

    /// Stores the display state of an item.
    public func storeDisplayState(_ state: Any?, for url: URL?) {
        guard let url else { return }
        displayStates[url.standardizedFileURL] = state
    }

    /// The stored display state of a URL.
    public func displayState(for url: URL) -> Any? { displayStates[url.standardizedFileURL] }

    /// Forgets the display states (session end).
    public func resetDisplayStates() { displayStates.removeAll() }

    // MARK: QLPreviewPanelDataSource

    public nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { count }
    }

    public nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { entry(at: index) }
    }
}
