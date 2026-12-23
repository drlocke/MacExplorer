import ExplorerCore
import Foundation

/// The title facts of a tab's location (TAB-019, TAB-049, TABS-G17).
public nonisolated struct TabTitleInfo: Hashable, Sendable {
    /// The title before disambiguation: the localized folder name, the virtual location's name,
    /// the search title, or with `view.fullPathInTitle` the folder's POSIX path.
    public var baseTitle: String
    /// The identity of the location (tabs on the same folder never get a suffix because of each other).
    public var identity: String
    /// The ancestors' display names, parent first.
    public var ancestorNames: [String]
    /// What the tab shows (the disambiguation rules).
    public var kind: TabTitleDisambiguator.Input.Kind
    /// The mount-point name of a volume root ("Untitled 1").
    public var mountPointName: String?
    /// The BSD name of a volume root ("disk5s1").
    public var bsdName: String?
    /// The tooltip (TAB-021): the path for folders, the title otherwise.
    public var toolTip: String
    /// The SF Symbol of a virtual location; `nil` for file-system locations (IconService).
    public var symbolName: String?
    /// The folder whose icon the tab shows.
    public var iconURL: URL?
    /// Truncate at the head (full-path mode keeps the folder name visible).
    public var truncatesHead: Bool
    /// `NSWindow.representedURL`: the folder, `nil` for virtual locations (TAB-048).
    public var representedURL: URL?
    /// The title kept in the history entry and the session for a restore without I/O: the
    /// folder's name, also while `view.fullPathInTitle` shows the path (turning the setting off
    /// must not bring back a stale path, TAB-049).
    public var cacheTitle: String

    /// Title facts (``TabTitleProvider`` computes them; tests and previews build their own).
    public init(baseTitle: String, identity: String, ancestorNames: [String], kind: TabTitleDisambiguator.Input.Kind, mountPointName: String? = nil,
                bsdName: String? = nil, toolTip: String, symbolName: String? = nil, iconURL: URL? = nil, truncatesHead: Bool,
                representedURL: URL? = nil, cacheTitle: String? = nil) {
        self.cacheTitle = cacheTitle ?? baseTitle
        self.baseTitle = baseTitle
        self.identity = identity
        self.ancestorNames = ancestorNames
        self.kind = kind
        self.mountPointName = mountPointName
        self.bsdName = bsdName
        self.toolTip = toolTip
        self.symbolName = symbolName
        self.iconURL = iconURL
        self.truncatesHead = truncatesHead
        self.representedURL = representedURL
    }

    /// The icon cached for instant restore (TABS-G14): the SF Symbol or `path:<path>`.
    public var cachedIcon: String? {
        if let symbolName { return symbolName }
        return iconURL.map { "path:" + $0.path(percentEncoded: false) }
    }
}

/// A tab title as shown, with its disambiguation suffix (TABS-G17).
public nonisolated struct DisplayedTabTitle: Hashable, Sendable {
    /// The base title.
    public var name: String
    /// The suffix ("ProjectA"), `nil` when none is needed.
    public var suffix: String?

    /// A displayed title.
    public init(name: String, suffix: String? = nil) {
        self.name = name
        self.suffix = suffix
    }
    /// "src — ProjectA" (`tab.title.withSuffix`).
    public var title: String { TabTitleDisambiguator.title(name, suffix: suffix) }
    /// "src, ProjectA" (the accessibility label keeps the suffix when it is hidden).
    public var accessibilityTitle: String { TabTitleDisambiguator.accessibilityTitle(name, suffix: suffix) }
}

/// Computes tab titles from the breadcrumb model without file-system access (TAB-019):
/// localized folder names come from ``AppModel/folderDisplayNames``, virtual names from the
/// catalogs, searches read "<query> – Search Results in <scope>".
public final class TabTitleProvider {
    private unowned let app: AppModel
    /// The number of titles computed (each builds a breadcrumb model; diagnostics and the
    /// tab-switch cost tests of TABS-G16).
    public private(set) var computedCount = 0

    init(app: AppModel) {
        self.app = app
    }

    /// The title facts of a location. `cachedTitle` is used for folders whose localized name
    /// is not known yet (restore without I/O, TABS-G14).
    public func info(for location: Location, cachedTitle: String?) -> TabTitleInfo {
        computedCount += 1
        let context = app.breadcrumbContext
        let model = BreadcrumbModel(location: location, context: context)
        let fullPath = app.settings[AppSettings.Keys.viewFullPathInTitle]
        var title = model.title
        var cacheTitle = title
        var toolTip = title
        var kind: TabTitleDisambiguator.Input.Kind = .folder
        var mountPoint: String?
        var bsdName: String?
        var truncatesHead = false
        var iconURL: URL?
        switch location {
        case .folder(let url):
            let path = url.modelPath
            if context.folderDisplayNames[path] == nil, let cachedTitle, !cachedTitle.contains("/"), context.volumes.volume(rootedAt: path) == nil {
                // A name cached before the localized name is known (restore without I/O); a
                // path cached by full-path mode in an older session is not a name.
                cacheTitle = cachedTitle
                if !fullPath { title = cachedTitle }
            }
            toolTip = context.presentedPath(path)
            if fullPath {
                title = toolTip
                truncatesHead = true
            }
            if let volume = context.volumes.volume(rootedAt: path) {
                kind = .volumeRoot
                mountPoint = volume.mountPointName
                bsdName = volume.bsdName
            }
            iconURL = url
        case .search(let request):
            kind = .search
            toolTip = NavigationHistory.defaultMenuText(for: NavigationHistory.Entry(location: location), context: context).toolTip
            if case .folder(let url) = request.scope { iconURL = url }
        case .archive(let url, _):
            toolTip = BreadcrumbModel.editText(for: location, context: context)
            iconURL = url
        case .special:
            iconURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        default:
            kind = .virtual
        }
        let ancestors: [String]
        if case .search(let request) = location {
            // The search title already names the scope ("… Search Results in src"), so the suffix
            // names the scope's ancestors like a folder tab's ("src — ProjectA", TABS-G17).
            ancestors = BreadcrumbModel(location: request.scope, context: context).segments.dropLast().reversed().map(\.title)
        } else {
            ancestors = model.segments.dropLast().reversed().map(\.title)
        }
        return TabTitleInfo(
            baseTitle: title, identity: location.identityKey, ancestorNames: ancestors, kind: kind, mountPointName: mountPoint, bsdName: bsdName,
            toolTip: toolTip, symbolName: location.symbolName, iconURL: iconURL, truncatesHead: truncatesHead, representedURL: location.folderURL,
            cacheTitle: cacheTitle
        )
    }

    /// The displayed titles of a window's tabs (TABS-G17, off in full-path mode).
    public func displayedTitles(of tabs: [TabModel]) -> [UUID: DisplayedTabTitle] {
        // "Downloads | Documents" names a split tab well enough without a suffix.
        let inputs = tabs.filter { $0.split == nil }.map { tab in
            TabTitleDisambiguator.Input(id: tab.id, displayName: tab.titleInfo.baseTitle, identity: tab.titleInfo.identity,
                                        ancestorDisplayNames: tab.titleInfo.ancestorNames, kind: tab.titleInfo.kind,
                                        mountPointName: tab.titleInfo.mountPointName, bsdName: tab.titleInfo.bsdName)
        }
        let suffixes = TabTitleDisambiguator.suffixes(
            for: inputs, enabled: app.settings[AppSettings.Keys.generalTabsShowParentFolderForSameNames],
            fullPathMode: app.settings[AppSettings.Keys.viewFullPathInTitle]
        )
        var result: [UUID: DisplayedTabTitle] = [:]
        for tab in tabs { result[tab.id] = title(of: tab, suffix: suffixes[tab.id]) }
        return result
    }

    /// The title of a tab in the strip: its folder, or both folders of a split (TAB-083).
    func title(of tab: TabModel, suffix: String? = nil) -> DisplayedTabTitle {
        guard tab.split != nil else { return DisplayedTabTitle(name: tab.titleInfo.baseTitle, suffix: suffix) }
        let names = tab.sides.map(\.titleInfo.baseTitle)
        return DisplayedTabTitle(name: loc("tab.title.split \(names[0]) \(names[1])"))
    }
}

/// The window titles (TAB-048, TABS-G18): the active tab's title, disambiguated across the
/// active tabs of all windows ("src — ProjectA", plain text), no app-name suffix.
public final class WindowTitleProvider {
    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// Recomputes every window's title (a window's active tab changed, windows opened or closed).
    public func update() {
        let windows = app.windows
        let inputs: [TabTitleDisambiguator.Input] = windows.compactMap { window in
            guard let tab = window.activeTab else { return nil }
            return TabTitleDisambiguator.Input(id: window.id, displayName: tab.titleInfo.baseTitle, identity: tab.titleInfo.identity,
                                               ancestorDisplayNames: tab.titleInfo.ancestorNames, kind: tab.titleInfo.kind,
                                               mountPointName: tab.titleInfo.mountPointName, bsdName: tab.titleInfo.bsdName)
        }
        let suffixes = TabTitleDisambiguator.suffixes(
            for: inputs, enabled: app.settings[AppSettings.Keys.generalTabsShowParentFolderForSameNames],
            fullPathMode: app.settings[AppSettings.Keys.viewFullPathInTitle]
        )
        for window in windows {
            guard let tab = window.activeTab else { continue }
            window.setWindowTitle(TabTitleDisambiguator.title(tab.titleInfo.baseTitle, suffix: suffixes[window.id]),
                                  representedURL: tab.titleInfo.representedURL)
        }
    }
}
