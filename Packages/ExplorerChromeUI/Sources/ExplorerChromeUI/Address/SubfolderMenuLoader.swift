import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The subfolders of a breadcrumb segment for its chevron menu (NAV-012): folders only (plus
/// aliases and symbolic links to folders; packages excluded), hidden folders only while hidden
/// items are shown, sorted by display name in natural order, at most 1,000 entries. Folders the
/// user cannot list yield "Contents not visible" (NAV-G023). Listing runs off the main actor
/// through the Model's `FolderListing`; a TCC-protected folder is only listed when its chevron
/// is clicked.
@MainActor
final class SubfolderMenuLoader {
    /// One subfolder.
    struct Child: Hashable, Sendable {
        /// The folder the entry opens (the target of a link).
        var location: Location
        /// The display name.
        var title: String
        /// The item's own URL (icons).
        var url: URL
    }

    /// The result of a listing.
    enum Result: Hashable, Sendable {
        /// The subfolders (at most ``limit``); `isTruncated` adds "Show All in …".
        case children([Child], isTruncated: Bool)
        /// The folder cannot be listed (write-only, traverse-only, no access).
        case contentsNotVisible
    }

    /// The most entries a menu lists.
    static let limit = 1_000

    let app: AppModel
    private var cache: [String: Result] = [:]

    init(app: AppModel) {
        self.app = app
    }

    /// Forgets cached listings (navigation, changed contents of the current folder).
    func invalidate() {
        cache.removeAll()
    }

    /// The cached result of a folder, if any.
    func cachedResult(for url: URL, showsHidden: Bool) -> Result? {
        cache[key(url, showsHidden)]
    }

    private func key(_ url: URL, _ showsHidden: Bool) -> String {
        url.chromePath + (showsHidden ? "|h" : "")
    }

    /// Lists the subfolders of a folder.
    func load(_ url: URL, showsHidden: Bool) async -> Result {
        if let cached = cache[key(url, showsHidden)] { return cached }
        let access = await app.services.folderAccess.accessClass(of: url)
        if let access, access == .writeOnly || access == .traverseOnly || access == .noAccess {
            cache[key(url, showsHidden)] = .contentsNotVisible
            return .contentsNotVisible
        }
        var children: [Child] = []
        do {
            for try await batch in app.services.lister.list(url, options: .init(includesHiddenItems: showsHidden)) {
                if let access = batch.accessClass, access == .writeOnly || access == .traverseOnly || access == .noAccess {
                    cache[key(url, showsHidden)] = .contentsNotVisible
                    return .contentsNotVisible
                }
                for item in batch.items {
                    guard let child = Self.child(of: item, showsHidden: showsHidden) else { continue }
                    children.append(child)
                }
            }
        } catch {
            let explorerError = error.asExplorerError
            if case .accessDenied = explorerError.kind {
                cache[key(url, showsHidden)] = .contentsNotVisible
                return .contentsNotVisible
            }
            return .children([], isTruncated: false)
        }
        children.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let truncated = children.count > Self.limit
        let result = Result.children(Array(children.prefix(Self.limit)), isTruncated: truncated)
        cache[key(url, showsHidden)] = result
        return result
    }

    /// The menu entry of a listed item, `nil` for files, packages and hidden items.
    nonisolated static func child(of item: FileItem, showsHidden: Bool) -> Child? {
        if item.flags.contains(.hidden), !showsHidden { return nil }
        switch item.kind {
        case .folder, .volume:
            return Child(location: .chromeFolder(item.url), title: item.displayName, url: item.url)
        case .alias, .symlink:
            guard item.flags.contains(.linkTargetIsDirectory) else { return nil }
            let target = item.kind == .alias ? (item.linkTarget ?? item.url) : item.url
            return Child(location: .chromeFolder(target), title: item.displayName, url: item.url)
        case .package, .file, .archiveFolder, .archiveEntry, .virtual:
            return nil
        }
    }
}
