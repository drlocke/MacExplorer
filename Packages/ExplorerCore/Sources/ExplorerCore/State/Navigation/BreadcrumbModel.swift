import Foundation

/// One segment of the address bar (NAV-010).
public struct BreadcrumbSegment: Hashable, Sendable, Identifiable {
    /// What a segment stands for (drives icons, drops and menus).
    public enum Kind: String, Hashable, Sendable {
        /// This Mac, Network, Home, Gallery, Libraries, Trash, All Tags.
        case virtualRoot
        /// The root of a mounted volume ("Macintosh HD").
        case volume
        /// A folder of the file system.
        case folder
        /// iCloud Drive or a File Provider domain.
        case cloudRoot
        /// A server under Network.
        case networkHost
        /// The root of a mounted network share.
        case networkShare
        /// The archive file itself (browsed as a folder).
        case archive
        /// A folder inside an archive.
        case archiveFolder
        /// A camera or phone.
        case device
        /// A folder on a camera or phone.
        case deviceFolder
        /// A library.
        case library
        /// A tag view.
        case tag
        /// Applications or Utilities (union folders).
        case specialFolder
        /// The final "Search Results in …" crumb.
        case searchResults
        /// The first crumb of a disk space analysis; the analysed folder follows (DEV-206).
        case storage
        /// Two compared folders or files, and the items inside them.
        case comparison
        /// A group of servers.
        case serverGroup
    }

    /// Stable within one model: the segment's position and location identity.
    public let id: String
    /// The location a click navigates to.
    public let location: Location
    /// The display name (NAV-003, NAV-G002).
    public let title: String
    /// What the segment stands for.
    public let kind: Kind
    /// Whether this is the last (current) segment.
    public let isCurrent: Bool
    /// The POSIX path shown in the tooltip (file-system segments only, NAV-016).
    public let posixPath: String?
    /// The tag color of a tag segment (SEARCH-G011).
    public let tagColor: TagColor?
    /// The SF Symbol of a virtual segment.
    public let symbolName: String?

    /// Whether items may be dropped onto the segment (NAV-019): file-system segments and the
    /// Trash accept drops; This Mac, Network, Home, Gallery, Libraries, search results and
    /// read-only archive and device segments and a disk space analysis refuse them.
    public var acceptsDrops: Bool {
        if case .storage = location { return false }
        return switch kind {
        case .volume, .folder, .cloudRoot, .networkShare: true
        case .virtualRoot: location == .trash
        case .specialFolder: location == .special(.applications)
        case .networkHost, .archive, .archiveFolder, .device, .deviceFolder, .library, .tag, .searchResults, .storage, .comparison, .serverGroup: false
        }
    }

    /// Whether the segment can be dragged out (copy or alias only, NAV-020).
    public var isDragSource: Bool { posixPath != nil && kind != .archiveFolder }
}

/// The segments, edit text and overflow rules of the address bar for any `Location`
/// (NAV-002, NAV-010, NAV-013, NAV-014, NAV-031, NAV-173). Pure: file-system names come from
/// `Context`.
public struct BreadcrumbModel: Hashable, Sendable {
    /// What the model needs besides the location.
    public struct Context: Sendable {
        /// Volumes and cloud roots (parent rules and names).
        public var volumes: Location.VolumeSnapshot
        /// `navigation.addressBar.serversUnderNetwork`.
        public var serversUnderNetwork: Bool
        /// `navigation.addressBar.networkPathStyle`.
        public var networkPathStyle: AppSettings.NetworkPathStyle
        /// `navigation.abbreviateHome` (edit text, full-path titles and tooltips; never Copy as Path).
        public var abbreviateHome: Bool
        /// The computer name, when `navigation.pane.thisMacLabel` is `computerName`.
        public var computerName: String?
        /// Localized display names by normalized path ("/Users/alex/Desktop" → "Schreibtisch"),
        /// supplied by the Model from `localizedName` (never on network volumes). Folders without an
        /// entry show their file name in display form.
        public var folderDisplayNames: [String: String]
        /// Names of user-created libraries by `LibraryID` raw value.
        public var libraryNames: [String: String]
        /// The names of the groups of servers (SRV-004).
        public var serverGroupNames: [UUID: String] = [:]
        /// Names of cameras and phones by `DeviceID` raw value.
        public var deviceNames: [String: String]
        /// The `macexplorer://search?…` URI of a search (NAV-050). The default is
        /// ``BreadcrumbModel/defaultSearchURI``, the grammar of ``SearchURLCodec``.
        public var searchURI: @Sendable (SearchRequest) -> String
        /// The `macexplorer://search?tag=<name>` URI of a tag view (SEARCH-G011). The default is
        /// ``BreadcrumbModel/defaultTagURI`` (``SearchURLCodec``).
        public var tagURI: @Sendable (TagRef) -> String

        /// A context; file-system names, library and device names come from the Model.
        public init(
            volumes: Location.VolumeSnapshot,
            serversUnderNetwork: Bool = true,
            networkPathStyle: AppSettings.NetworkPathStyle = .url,
            abbreviateHome: Bool = false,
            computerName: String? = nil,
            folderDisplayNames: [String: String] = [:],
            libraryNames: [String: String] = [:],
            deviceNames: [String: String] = [:],
            searchURI: @escaping @Sendable (SearchRequest) -> String = BreadcrumbModel.defaultSearchURI,
            tagURI: @escaping @Sendable (TagRef) -> String = BreadcrumbModel.defaultTagURI
        ) {
            self.volumes = volumes
            self.serversUnderNetwork = serversUnderNetwork
            self.networkPathStyle = networkPathStyle
            self.abbreviateHome = abbreviateHome
            self.computerName = computerName
            self.folderDisplayNames = folderDisplayNames.reduce(into: [:]) { $0[Location.normalizedPath($1.key)] = $1.value }
            self.libraryNames = libraryNames
            self.deviceNames = deviceNames
            self.searchURI = searchURI
            self.tagURI = tagURI
        }

        /// A context with the address-bar settings taken from `settings`.
        public init(settings: AppSettings, volumes: Location.VolumeSnapshot, computerName: String? = nil) {
            self.init(
                volumes: volumes,
                serversUnderNetwork: settings.navigation.addressBarServersUnderNetwork,
                networkPathStyle: settings.navigation.addressBarNetworkPathStyle,
                abbreviateHome: settings.navigation.abbreviateHome,
                computerName: settings.navigation.paneThisMacLabel == .computerName ? computerName : nil
            )
        }

        /// The display name of a file-system folder.
        public func displayName(ofFolder path: String) -> String {
            let path = Location.normalizedPath(path)
            if let name = folderDisplayNames[path] { return name }
            if let cloud = volumes.cloudRoot(at: path) { return cloud.name }
            if let volume = volumes.volume(rootedAt: path) { return volume.name }
            if path == "/" { return volumes.startupVolume?.name ?? "/" }
            return BreadcrumbModel.displayName(fromPOSIXName: (path as NSString).lastPathComponent)
        }

        /// The display name of a device.
        public func deviceName(_ id: DeviceID) -> String { deviceNames[id.rawValue] ?? id.rawValue }

        /// The name of a group of servers, "Servers" for all of them.
        public func serversTitle(_ group: UUID?) -> String {
            group.flatMap { serverGroupNames[$0] } ?? loc("location.servers.title")
        }

        /// The display name of a library.
        public func libraryName(_ id: LibraryID) -> String {
            libraryNames[id.rawValue] ?? Location.wellKnownLibraryName(id) ?? id.rawValue
        }

        /// A path with the home folder abbreviated as `~` when `abbreviateHome` is on.
        public func presentedPath(_ path: String) -> String {
            let path = Location.normalizedPath(path)
            guard abbreviateHome else { return path }
            let home = volumes.homeDirectory
            if path == home { return "~" }
            if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
            return path
        }
    }

    /// The location the model describes.
    public let location: Location
    /// The segments from the root to the current location.
    public let segments: [BreadcrumbSegment]
    /// The title of the location (tab and window titles, history menus): the current segment's
    /// title, and for searches "<query> – Search Results in <scope>" (SRCH-007).
    public let title: String

    /// Builds the segments of `location`.
    ///
    /// The chain follows `Location.parent(in:)`, except that a cloud root starts the breadcrumb
    /// (This Mac is not shown above it, NAV-009) and search results show the scope's segments plus
    /// a final "Search Results in <scope>" crumb (SRCH-007).
    public init(location: Location, context: Context) {
        self.location = location
        var chain: [Location] = []
        if case .search(let request) = location {
            chain = Self.chain(for: request.scope, context: context)
        }
        let target = { () -> [Location] in
            if case .search = location { return [location] }
            return Self.chain(for: location, context: context)
        }()
        chain += target
        var built = chain.enumerated().map { index, item in
            Self.segment(for: item, index: index, isCurrent: index == chain.count - 1, context: context)
        }
        if case .storage(let view) = location {
            let root = Location.storage(view.showing(view.root))
            built.insert(BreadcrumbSegment(id: "storage:" + root.identityKey, location: root, title: loc("breadcrumb.storage.title"), kind: .storage,
                                           isCurrent: false, posixPath: nil, tagColor: nil, symbolName: root.symbolName), at: 0)
        }
        segments = built
        if case .search(let request) = location {
            let scopeTitle = request.connector?.shortName ?? (built.count >= 2 ? built[built.count - 2].title : "")
            title = Location.searchTitle(query: request.query, scopeName: scopeTitle)
        } else if case .storage = location {
            title = Location.storageTitle(folderName: built.last?.title ?? "")
        } else if case .comparison(let request) = location {
            title = request.title
        } else {
            title = built.last?.title ?? ""
        }
    }

    /// The first segment.
    public var rootSegment: BreadcrumbSegment? { segments.first }
    /// The last (current) segment.
    public var currentSegment: BreadcrumbSegment? { segments.last }

    /// The display path for reading: the segment titles joined with " › " (NAV-G001 rule 2,
    /// ``FileNameCodec/displayPath(_:)``).
    public var displayPath: String { FileNameCodec.displayPath(segments.map(\.title)) }

    /// The display form of a single file name: a `:` on disk is shown as `/` (NAV-G001). Forwards
    /// to ``FileNameCodec/display(fromPOSIX:)``, the one conversion rule.
    public static func displayName(fromPOSIXName name: String) -> String {
        FileNameCodec.display(fromPOSIX: name)
    }

    // MARK: Building

    private static func chain(for location: Location, context: Context) -> [Location] {
        var chain = [location]
        var current = location
        while chain.count < 512 {
            if let path = current.folderPath, context.volumes.cloudRoot(at: path) != nil { break }
            if case .storage(let view) = current, view.isAtRoot { break }
            guard let parent = current.parent(in: context.volumes, serversUnderNetwork: context.serversUnderNetwork) else { break }
            chain.append(parent)
            current = parent
        }
        return chain.reversed()
    }

    private static func segment(for location: Location, index: Int, isCurrent: Bool, context: Context) -> BreadcrumbSegment {
        let id = "\(index):\(location.identityKey)"
        func make(_ title: String, _ kind: BreadcrumbSegment.Kind, path: String? = nil, color: TagColor? = nil) -> BreadcrumbSegment {
            BreadcrumbSegment(id: id, location: location, title: title, kind: kind, isCurrent: isCurrent, posixPath: path,
                              tagColor: color, symbolName: location.symbolName)
        }
        switch location {
        case .folder:
            let path = location.folderPath ?? "/"
            let title = context.displayName(ofFolder: path)
            if context.volumes.cloudRoot(at: path) != nil { return make(title, .cloudRoot, path: path) }
            if let volume = context.volumes.volume(rootedAt: path) {
                return make(title, volume.isNetworkVolume ? .networkShare : .volume, path: path)
            }
            if path == "/" { return make(title, .volume, path: path) }
            return make(title, .folder, path: path)
        case .thisMac:
            return make(context.computerName ?? location.virtualDisplayName ?? "", .virtualRoot)
        case .home, .network, .trash, .libraries, .gallery, .allTags:
            return make(location.virtualDisplayName ?? "", .virtualRoot)
        case .networkHost(let host):
            return make(host.name, .networkHost)
        case .library(let id):
            return make(context.libraryName(id), .library)
        case .search(let request):
            if let connector = request.connector {
                // "Search Results in Contoso Docs" (SRCH-094).
                return make(Location.searchResultsCrumbTitle(scopeName: connector.shortName), .searchResults)
            }
            if request.isMultiRoot {
                // "Search Results in Documents, Pictures and Music" (SRCH-013).
                let names = request.roots.map { BreadcrumbModel(location: .folder($0), context: context).currentSegment?.title ?? "" }
                let formatter = ListFormatter()
                formatter.locale = LocalizationOverride.formattingLocale
                let visible = names.filter { !$0.isEmpty }
                let list = formatter.string(from: visible) ?? visible.joined(separator: ", ")
                return make(Location.searchResultsCrumbTitle(scopeName: list), .searchResults)
            }
            let scope = BreadcrumbModel(location: request.scope, context: context)
            return make(Location.searchResultsCrumbTitle(scopeName: scope.currentSegment?.title ?? ""), .searchResults)
        case .archive(let url, let inner):
            let components = inner.split(separator: "/")
            if let last = components.last {
                return make(BreadcrumbModel.displayName(fromPOSIXName: String(last)), .archiveFolder)
            }
            let archivePath = Location.normalizedPath(url.path(percentEncoded: false))
            return make(BreadcrumbModel.displayName(fromPOSIXName: (archivePath as NSString).lastPathComponent), .archive, path: archivePath)
        case .tag(let tag):
            return make(tag.name, .tag, color: tag.color)
        case .device(let id, let inner):
            if let last = inner.split(separator: "/").last {
                return make(String(last), .deviceFolder)
            }
            return make(context.deviceName(id), .device)
        case .special(let id):
            return make(Location.specialFolderName(id), .specialFolder)
        case .storage(let view):
            return make(context.displayName(ofFolder: view.folderPath), .folder, path: view.folderPath)
        case .comparison(let request):
            return make(request.innerPath.isEmpty ? loc("breadcrumb.comparison.title \(request.title)") : request.title, .comparison)
        case .servers(let group):
            return make(context.serversTitle(group), group == nil ? .virtualRoot : .serverGroup)
        }
    }

    // MARK: Edit text (NAV-031)

    /// The text of the address field in edit mode (and in the text-path style, NAV-036).
    ///
    /// File-system locations show their POSIX path (colon form; `~` only with
    /// `navigation.abbreviateHome`), mounted network shares the network form of
    /// `navigation.addressBar.networkPathStyle` (`smb://server/share/sub` or `\\server\share\sub`),
    /// virtual locations their localized name, searches and tag views their `macexplorer://` URI,
    /// archives the archive path plus the inner path, devices the device name plus the inner
    /// path, libraries "Libraries/<name>".
    public static func editText(for location: Location, context: Context) -> String {
        switch location {
        case .folder:
            let path = location.folderPath ?? "/"
            if let volume = context.volumes.volume(containing: path), let remount = volume.remountURL {
                return networkText(remount: remount, subpath: relative(path, to: volume.rootPath), style: context.networkPathStyle)
            }
            return context.presentedPath(path)
        case .networkHost(let host):
            let name = host.hostName ?? host.name
            switch context.networkPathStyle {
            case .unc: return "\\\\" + name
            case .url: return scheme(forServiceTypes: host.serviceTypes) + "://" + name
            }
        case .home, .thisMac, .network, .trash, .libraries, .gallery, .allTags, .special:
            if location == .thisMac, let name = context.computerName { return name }
            return location.virtualDisplayName ?? ""
        case .library(let id):
            return (Location.libraries.virtualDisplayName ?? "") + "/" + context.libraryName(id)
        case .search(let request):
            return context.searchURI(request)
        case .tag(let tag):
            return context.tagURI(tag)
        case .archive(let url, let inner):
            let archivePath = context.presentedPath(url.path(percentEncoded: false))
            let innerPath = Location.normalizedInnerPath(inner)
            return innerPath.isEmpty ? archivePath : archivePath + "/" + innerPath
        case .device(let id, let inner):
            let innerPath = Location.normalizedInnerPath(inner)
            return innerPath.isEmpty ? context.deviceName(id) : context.deviceName(id) + "/" + innerPath
        case .storage(let view):
            return context.presentedPath(view.folderPath)
        case .comparison(let request):
            return BreadcrumbModel(location: .comparison(request), context: context).displayPath
        case .servers(let group):
            let all = context.serversTitle(nil)
            return group == nil ? all : all + "/" + context.serversTitle(group)
        }
    }

    private static func relative(_ path: String, to root: String) -> String {
        guard path != root else { return "" }
        return root == "/" ? String(path.dropFirst()) : String(path.dropFirst(root.count + 1))
    }

    private static func networkText(remount: URL, subpath: String, style: AppSettings.NetworkPathStyle) -> String {
        let host = remount.host(percentEncoded: false) ?? ""
        let shareComponents = remount.path(percentEncoded: false).split(separator: "/").map(String.init)
        let subComponents = subpath.split(separator: "/").map(String.init)
        switch style {
        case .unc:
            return "\\\\" + ([host] + shareComponents + subComponents).joined(separator: "\\")
        case .url:
            var components = URLComponents()
            components.scheme = remount.scheme?.lowercased() ?? "smb"
            components.host = host
            if let port = remount.port { components.port = port }
            let all = shareComponents + subComponents
            components.path = all.isEmpty ? "" : "/" + all.joined(separator: "/")
            return components.string ?? "\(components.scheme ?? "smb")://\(host)"
        }
    }

    private static func scheme(forServiceTypes types: [String]) -> String {
        for type in types {
            switch type {
            case "_smb._tcp": return "smb"
            case "_afpovertcp._tcp": return "afp"
            case "_nfs._tcp": return "nfs"
            case "_webdav._tcp": return "http"
            case "_sftp-ssh._tcp": return "sftp"
            default: continue
            }
        }
        return "smb"
    }

    /// The search URI of ``SearchURLCodec`` (NAV-050): `macexplorer://search?q=<AQS>&scope=<value>`
    /// plus the non-default options, so the edit text pastes back into the same search. Scopes the
    /// codec cannot express keep only the query (the default scope applies when it is opened).
    public static let defaultSearchURI: @Sendable (SearchRequest) -> String = { request in
        (SearchURLCodec.url(for: request) ?? SearchURLCodec.build([("q", request.query)]))?.absoluteString
            ?? "\(SearchURLCodec.scheme)://\(SearchURLCodec.host)"
    }

    /// The tag URI of ``SearchURLCodec`` (SEARCH-G011): `macexplorer://search?tag=<name>`, plus
    /// `color=<0…7>` for a colored tag.
    public static let defaultTagURI: @Sendable (TagRef) -> String = { tag in
        SearchURLCodec.url(for: tag)?.absoluteString ?? "\(SearchURLCodec.scheme)://\(SearchURLCodec.host)"
    }

    // MARK: Overflow (NAV-014)

    /// How the segments fit into the bar.
    public struct OverflowLayout: Hashable, Sendable {
        /// Segments collapsed into the `…` menu, root first.
        public var collapsed: [BreadcrumbSegment]
        /// Segments shown in the bar.
        public var visible: [BreadcrumbSegment]
        /// The current segment alone does not fit and is truncated in the middle.
        public var truncatesCurrent: Bool

        /// Whether the overflow button is shown.
        public var showsOverflowButton: Bool { !collapsed.isEmpty }
    }

    /// Collapses ancestors from the left until the rest fits: `segmentWidths[i]` is the measured
    /// width of segment *i* including its chevron. The current segment never collapses; if it
    /// alone does not fit, it is truncated.
    public func overflowLayout(segmentWidths: [Double], availableWidth: Double, overflowButtonWidth: Double) -> OverflowLayout {
        let widths = segments.indices.map { $0 < segmentWidths.count ? max(segmentWidths[$0], 0) : 0 }
        let total = widths.reduce(0, +)
        guard total > availableWidth, segments.count > 0 else {
            return OverflowLayout(collapsed: [], visible: segments, truncatesCurrent: false)
        }
        var first = 0
        var width = total
        let budget = availableWidth - overflowButtonWidth
        while first < segments.count - 1, width > budget {
            width -= widths[first]
            first += 1
        }
        let collapsed = Array(segments[..<first])
        let visible = Array(segments[first...])
        let effectiveBudget = collapsed.isEmpty ? availableWidth : budget
        return OverflowLayout(collapsed: collapsed, visible: visible, truncatesCurrent: width > effectiveBudget)
    }

    // MARK: Root menu (NAV-013)

    /// One entry of the root chevron menu.
    public struct RootMenuItem: Hashable, Sendable {
        /// The location the entry opens.
        public var location: Location
        /// The entry title.
        public var title: String
        /// A separator follows the entry.
        public var isFollowedBySeparator: Bool
    }

    /// The top-level locations in navigation-pane order (NAV-013 part 2): Home, Gallery, the
    /// cloud roots, This Mac, the home folder, Desktop, Documents, Downloads, Applications, the
    /// mounted volumes, Network, Libraries and Trash — each omitted while its navigation-pane
    /// `show*` key hides it.
    public static func rootMenuItems(context: Context, settings: AppSettings) -> [RootMenuItem] {
        let pane = settings.navigation
        var items: [RootMenuItem] = []
        func add(_ location: Location, _ title: String) {
            items.append(RootMenuItem(location: location, title: title, isFollowedBySeparator: false))
        }
        if pane.paneShowHome { add(.home, Location.home.virtualDisplayName ?? "") }
        if pane.paneShowGallery { add(.gallery, Location.gallery.virtualDisplayName ?? "") }
        if pane.paneShowCloudProviders {
            for root in context.volumes.cloudRoots { add(Location.folder(path: root.path), root.name) }
        }
        if pane.paneShowThisMac { add(.thisMac, context.computerName ?? Location.thisMac.virtualDisplayName ?? "") }
        let home = context.volumes.homeDirectory
        add(Location.folder(path: home), context.displayName(ofFolder: home))
        for name in ["Desktop", "Documents", "Downloads"] {
            let path = home + "/" + name
            add(Location.folder(path: path), context.displayName(ofFolder: path))
        }
        add(.special(.applications), Location.specialFolderName(.applications))
        if pane.paneShowThisMac {
            for volume in context.volumes.volumes where !volume.isNetworkVolume {
                add(Location.folder(path: volume.rootPath), volume.name)
            }
        }
        if pane.paneShowNetwork { add(.network, Location.network.virtualDisplayName ?? "") }
        if pane.paneShowLibraries { add(.libraries, Location.libraries.virtualDisplayName ?? "") }
        if pane.paneShowTrash { add(.trash, Location.trash.virtualDisplayName ?? "") }
        return items
    }

    /// The overflow menu (NAV-014): the collapsed ancestors root first, a separator, then the root
    /// items of NAV-013.
    public static func overflowMenuItems(collapsed: [BreadcrumbSegment], context: Context, settings: AppSettings) -> [RootMenuItem] {
        var items = collapsed.map { RootMenuItem(location: $0.location, title: $0.title, isFollowedBySeparator: false) }
        if !items.isEmpty { items[items.count - 1].isFollowedBySeparator = true }
        return items + rootMenuItems(context: context, settings: settings)
    }

    /// The path menu of the location icon (⌘-click, NAV-011, NAV-113): the current location and
    /// each ancestor up to the root.
    public var pathMenuLocations: [BreadcrumbSegment] { segments.reversed() }
}
