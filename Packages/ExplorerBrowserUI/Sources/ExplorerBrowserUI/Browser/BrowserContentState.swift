import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The kind of access problem of a folder placeholder (NAV-G023).
enum AccessPlaceholderKind: String, Hashable, Sendable {
    /// Write-only (a drop box): items can be put in but not seen.
    case writeOnly
    /// Traverse-only: items inside can be opened by name.
    case traverseOnly
    /// No access at all.
    case noAccess
    /// Denied without a known class (VIEW-206).
    case denied
    /// A folder of another user that the user cannot open (DEV-162: another user's home folder,
    /// `drwx------`): "You don't currently have permission to access this folder." with Open as
    /// Administrator (Read-Only) and Get Access Permanently….
    case anotherUser
}

/// The action of an empty-state button.
enum ContentStateAction: Hashable, Sendable {
    /// Clear All Filters (VIEW-201).
    case clearFilters
    /// Search Again in This Mac (SRCH-021).
    case searchThisMac
    /// Search File Contents.
    case searchFileContents
    /// Include System Files.
    case includeSystemFiles
    /// Search the Web.
    case searchWeb
    /// Properties… at Security (NAV-G023).
    case properties
    /// Go Back.
    case goBack
    /// Open the privacy settings (NAV-151).
    case openPrivacySettings
    /// Try Again (VIEW-206, NAV-150).
    case tryAgain
    /// Connect (TAB-070).
    case connect
    /// Search Again after the results were cleared (VIEWS-G281).
    case searchAgain
    /// A command of the dispatcher (Manage Collection…, Connect to Server…, Manage Library…,
    /// Restore Default Libraries…), titled like its menu item.
    case command(CommandID)
    /// Open Privacy Settings of the Trash's Full Disk Access card (DEV-106).
    case openFullDiskAccessSettings
    /// Empty Trash with Finder (DEV-106): Empty Trash, which Finder performs without Full Disk
    /// Access.
    case emptyTrashWithFinder
    /// Show All Tags of an empty tag view (SEARCH-G015).
    case showAllTags
    /// Search Again in This Mac for the tag of an empty tag view (SEARCH-G015).
    case searchTagInThisMac(TagRef)
    /// Spotlight Settings… (the startup volume is not indexed, SEARCH-G015).
    case openSpotlightSettings
    /// Scan Home Folder (slower) for the tag view (SEARCH-G015).
    case scanHomeForTag
    /// Disconnect a network volume whose server stopped responding (DEV-052): ejects the volume
    /// mounted at the URL.
    case disconnect(URL)
    /// Starts the analysis or the search for duplicates of a disk space page (DEV-206, DEV-208).
    case startStorageWork

    /// The button title.
    func title(placeholderTitle: String? = nil) -> String {
        switch self {
        case .command(let id): CommandCatalog.title(of: id)
        case .openFullDiskAccessSettings: TrashTexts.openPrivacySettingsTitle
        case .emptyTrashWithFinder: TrashTexts.emptyWithFinderTitle
        case .showAllTags: loc("state.tag.showAllTags")
        case .searchTagInThisMac: loc("state.search.thisMac")
        case .openSpotlightSettings: loc("search.notice.spotlightSettings")
        case .scanHomeForTag: TagViewCoverage.scanHomeTitle
        case .disconnect: CommandCatalog.title(of: .networkDisconnect)
        case .clearFilters: loc("state.clearFilters")
        case .searchThisMac: loc("state.search.thisMac")
        case .searchFileContents: loc("state.search.fileContents")
        case .includeSystemFiles: loc("state.search.systemFiles")
        case .searchWeb: loc("state.search.web")
        case .properties: loc("state.access.properties")
        case .goBack: loc("state.access.goBack")
        case .startStorageWork: loc("storage.start")
        case .openPrivacySettings, .connect, .searchAgain, .tryAgain: placeholderTitle ?? NavigationTexts.tryAgainTitle
        }
    }
}

/// What the content area shows instead of (or while waiting for) items (VIEW-200, VIEW-201,
/// VIEW-202, VIEW-206, SRCH-021, NAV-G023, A11Y-G018).
enum BrowserContentState: Equatable {
    /// The items.
    case items
    /// "Working on it…" (after 300 ms without a first batch, VIEW-202).
    case loading(String)
    /// "This folder is empty." (VIEW-200).
    case empty
    /// "No items match your search." with its buttons (VIEW-201, SRCH-021).
    case noMatches(actions: [ContentStateAction])
    /// A restricted folder (NAV-G023, VIEW-206).
    case access(AccessPlaceholderKind, folderName: String)
    /// Another placeholder of the Model (privacy, unavailable, not connected, cleared, failed).
    case placeholder(title: String, message: String?, actions: [ContentStateAction], buttonTitle: String?)
    /// A search or tag view gathers its first results: "Searching…" with a spinner (SRCH-021,
    /// SEARCH-G008); the address bar shows the progress line meanwhile.
    case searching(String)
    /// The empty state of a special location: "The Trash is empty.", "There are no items with
    /// the tag “Red”." with Show All Tags (SEARCH-G015), the empty Gallery with Manage
    /// Collection… (PANE-057), Network, libraries.
    case pageEmpty(title: String, message: String?, symbol: String?, actions: [ContentStateAction])
    /// A card that replaces the items (the Trash without Full Disk Access, DEV-106).
    case card(title: String, message: String?, symbol: String?, actions: [ContentStateAction])

    /// The state of a tab now; `accessClassName` is the access class of a denied folder as
    /// classified by the view (the raw value of the file system's access class), and
    /// `deniedFolderIsAnotherUsers` whether that folder belongs to another user (DEV-162).
    @MainActor
    static func resolve(for tab: TabModel, accessClassName: String? = nil, deniedFolderIsAnotherUsers: Bool = false,
                        tagCoverage: TagViewCoverage? = nil) -> BrowserContentState {
        if let placeholder = tab.placeholder {
            return state(of: placeholder, tab: tab, accessClassName: accessClassName, deniedFolderIsAnotherUsers: deniedFolderIsAnotherUsers)
        }
        if case .tag = tab.location, let card = tagCoverageCard(tagCoverage, home: tab.app.homeDirectory) { return card }
        // Home draws its own sections and their hints (PANE-040).
        if tab.location == .home { return .items }
        // A comparison shows its own progress and results (CMP-001).
        if case .comparison = tab.location { return .items }
        // The overview of servers says itself that there are none (SRV-004).
        if case .servers = tab.location { return .items }
        if tab.location == .trash, tab.app.trash.needsFullDiskAccess { return trashCard }
        if let state = storageState(of: tab) { return state }
        let contents = tab.contents
        let gathers = gathersResults(tab.location)
        switch contents.loadingState {
        case .idle:
            return .items
        case .loading(let indicator):
            guard contents.snapshot.isEmpty else { return .items }
            if gathers { return .searching(searchingText(of: tab)) }
            return indicator.map { .loading($0.text) } ?? .items
        case .failed:
            return .items
        case .loaded, .stopped:
            break
        }
        guard contents.snapshot.isEmpty, !contents.isArranging, !tab.isNavigating else { return .items }
        let counts = contents.counts
        if case .search(let request) = tab.location {
            // "Searching…" until the search settled, or what the search reports it does
            // ("Searching network location…", SRCH-016); then the empty state (SRCH-021).
            if tab.search.isRunning || contents.isStreaming { return .searching(searchingText(of: tab)) }
            // A Spotlight search of indexed locations already searched the contents (SRCH-021).
            let summary = tab.search.run?.summary
            let searchedIndex = summary.map { $0.sourcesUsed.contains(.spotlight) && $0.nonIndexedRoots.isEmpty } ?? false
            return .noMatches(actions: searchActions(request: request, isFiltered: counts.isFiltered, searchedIndex: searchedIndex))
        }
        if contents.isStreaming { return gathers ? .searching(searchingText(of: tab)) : .items }
        if counts.isFiltered, counts.unfiltered > 0 { return .noMatches(actions: [.clearFilters]) }
        return pageEmptyState(of: tab) ?? .empty
    }

    /// The text of the searching state: the search's own progress line when it reports one
    /// ("Searching network location…" / „Netzwerkort wird durchsucht …“, SRCH-016), else
    /// "Searching…".
    @MainActor
    static func searchingText(of tab: TabModel) -> String {
        if let text = tab.directory?.progress?.text, !text.isEmpty { return text }
        return loc("state.searching")
    }

    /// The empty state of the tab's location, with the messages the Model decides: a tag that is
    /// no longer used anywhere (SEARCH-G014) and a phone that lists nothing in MTP mode (DEV-030).
    @MainActor
    static func pageEmptyState(of tab: TabModel) -> BrowserContentState? {
        switch tab.location {
        case .tag:
            // "The tag “Red” is no longer used on this Mac." with Show All Tags (SEARCH-G014).
            if let message = tab.tagNoLongerUsedMessage { return .pageEmpty(title: message, message: nil, symbol: "tag.slash", actions: [.showAllTags]) }
        case .device:
            // "Switch your phone to “Transfer photos (PTP)” …" (DEV-030).
            if let message = tab.deviceEmptyStateMessage { return .pageEmpty(title: message, message: nil, symbol: DevicesModel.phoneSymbol, actions: []) }
        default:
            break
        }
        return pageEmptyState(for: tab.location)
    }

    /// Whether a location gathers its items like a search (tag views and the Gallery are
    /// Spotlight queries): "Searching…" instead of "Working on it…" (SEARCH-G008).
    static func gathersResults(_ location: Location) -> Bool {
        switch location {
        case .search, .tag, .allTags, .gallery: true
        default: false
        }
    }

    /// The full-view message of a tag view while Spotlight does not index the startup volume
    /// (SEARCH-G015): "Tags can't be shown because Spotlight indexing is turned off for
    /// “Macintosh HD”." with Spotlight Settings… and Scan Home Folder (slower); gone once the
    /// home folder is scanned.
    static func tagCoverageCard(_ coverage: TagViewCoverage?, home: URL) -> BrowserContentState? {
        guard let coverage, let message = coverage.startupNotIndexedMessage else { return nil }
        let homePath = home.standardizedFileURL.path
        guard !coverage.scannedRoots.contains(where: { $0.standardizedFileURL.path == homePath }) else { return nil }
        return .card(title: message, message: nil, symbol: "exclamationmark.magnifyingglass", actions: [.openSpotlightSettings, .scanHomeForTag])
    }

    /// The Trash card without Full Disk Access (DEV-106).
    static var trashCard: BrowserContentState {
        .card(title: TrashTexts.fullDiskAccessMessage, message: loc("state.trash.fullDiskAccess.detail"), symbol: "lock.shield",
              actions: [.openFullDiskAccessSettings, .emptyTrashWithFinder])
    }

    /// The empty state of a special location (`nil`: "This folder is empty.").
    static func pageEmptyState(for location: Location) -> BrowserContentState? {
        switch location {
        case .trash:
            return .pageEmpty(title: loc("state.trash.empty"), message: nil, symbol: "trash", actions: [])
        case .gallery:
            return .pageEmpty(title: loc("state.gallery.empty"), message: loc("state.gallery.empty.message"), symbol: "photo.on.rectangle.angled",
                              actions: [.command(.viewManageCollection)])
        case .network:
            // Connect to Server… is on the page's bar already.
            return .pageEmpty(title: loc("state.network.empty"), message: loc("state.network.empty.message"), symbol: "network", actions: [])
        case .networkHost:
            return .pageEmpty(title: loc("state.networkHost.empty"), message: nil, symbol: "externaldrive.connected.to.line.below", actions: [])
        case .tag(let tag):
            return .pageEmpty(title: loc("state.tag.empty \(tag.name)"), message: nil, symbol: "tag", actions: [.showAllTags, .searchTagInThisMac(tag)])
        case .allTags:
            return .pageEmpty(title: loc("state.allTags.empty"), message: nil, symbol: "tag", actions: [])
        case .libraries:
            return .pageEmpty(title: loc("state.libraries.empty"), message: nil, symbol: "books.vertical",
                              actions: [.command(.toolsRestoreDefaultLibraries)])
        case .library:
            return .pageEmpty(title: loc("state.library.empty"), message: loc("state.library.empty.message"), symbol: "books.vertical",
                              actions: [.command(.toolsManageLibrary)])
        default:
            return nil
        }
    }

    /// The buttons of an empty search (SRCH-021): Search Again in This Mac (not in a This Mac
    /// search), Search File Contents (not when contents were searched: with File Contents on, or
    /// in an indexed scope, where Spotlight matches the contents anyway), Include System Files
    /// (not when on), Search the Web, and Clear Filters with active column filters.
    static func searchActions(request: SearchRequest, isFiltered: Bool, searchedIndex: Bool = false) -> [ContentStateAction] {
        var actions: [ContentStateAction] = []
        if request.scope != .thisMac { actions.append(.searchThisMac) }
        if !request.options.includesFileContents, !searchedIndex { actions.append(.searchFileContents) }
        if !request.options.includesSystemFiles { actions.append(.includeSystemFiles) }
        actions.append(.searchWeb)
        if isFiltered { actions.append(.clearFilters) }
        return actions
    }

    @MainActor
    private static func state(of placeholder: TabPlaceholder, tab: TabModel, accessClassName: String?,
                              deniedFolderIsAnotherUsers: Bool) -> BrowserContentState {
        let folderName = tab.titleInfo.baseTitle
        switch placeholder {
        case .accessDenied:
            let kind: AccessPlaceholderKind = switch tab.directory?.accessClass?.rawValue ?? accessClassName {
            case "writeOnly": .writeOnly
            case "traverseOnly": .traverseOnly
            case "noAccess": .noAccess
            default: .denied
            }
            // Another user's folder that the user can neither list nor enter (DEV-162); a drop box
            // or a traverse-only folder keeps saying what the user can still do (NAV-G023).
            if deniedFolderIsAnotherUsers, kind == .noAccess || kind == .denied { return .access(.anotherUser, folderName: folderName) }
            return .access(kind, folderName: folderName)
        case .privacyDenied(let message, let buttonTitle):
            return .placeholder(title: message, message: nil, actions: [.openPrivacySettings], buttonTitle: buttonTitle)
        case .unavailable(let title, let message, _):
            // A server that stopped responding also offers [Disconnect] for its volume (DEV-052).
            let disconnect = tab.unresponsiveServerVolume.map { [ContentStateAction.disconnect($0.mountPoint)] } ?? []
            return .placeholder(title: title, message: message, actions: [.tryAgain] + disconnect, buttonTitle: NavigationTexts.tryAgainTitle)
        case .notConnected(let title, let buttonTitle, let volumeName):
            return .placeholder(title: volumeName.map { loc("state.notConnected.volume \(title) \($0)") } ?? title, message: nil, actions: [.connect], buttonTitle: buttonTitle)
        case .searchResultsCleared(let message, let buttonTitle):
            return .placeholder(title: message, message: nil, actions: [.searchAgain], buttonTitle: buttonTitle)
        case .failed(let message):
            return .placeholder(title: message, message: nil, actions: [], buttonTitle: nil)
        }
    }

    /// The Design empty-state content (titles, symbol, spinner); the buttons are added by the host.
    var content: (title: String, message: String?, symbol: String?, showsProgress: Bool) {
        switch self {
        case .items: ("", nil, nil, false)
        case .loading(let text): (text, nil, nil, true)
        case .empty: (loc("state.empty"), nil, nil, false)
        case .noMatches: (loc("state.noMatches"), nil, SymbolCatalog.Glyph.noResults.name, false)
        case .access(let kind, let folderName): (Self.accessTitle(kind, folderName: folderName), Self.accessMessage(kind), SymbolCatalog.Glyph.accessDenied.name, false)
        case .placeholder(let title, let message, _, _): (title, message, SymbolCatalog.Glyph.unavailable.name, false)
        case .searching(let text): (text, nil, nil, true)
        case .pageEmpty(let title, let message, let symbol, _): (title, message, symbol, false)
        case .card(let title, let message, let symbol, _): (title, message, symbol, false)
        }
    }

    /// The buttons.
    var actions: [ContentStateAction] {
        switch self {
        case .noMatches(let actions): actions
        case .access(let kind, _):
            switch kind {
            case .denied: [.properties]
            case .anotherUser: [.command(.fileOpenAsAdministrator), .command(.fileGetAccessPermanently)]
            case .writeOnly, .traverseOnly, .noAccess: [.properties, .goBack]
            }
        case .placeholder(_, _, let actions, _): actions
        case .pageEmpty(_, _, _, let actions), .card(_, _, _, let actions): actions
        default: []
        }
    }

    /// The title of a placeholder's own button.
    var placeholderButtonTitle: String? {
        if case .placeholder(_, _, _, let title) = self { return title }
        return nil
    }

    /// The container value for VoiceOver (A11Y-G018): "Empty folder".
    var accessibilityValue: String? {
        switch self {
        case .empty: loc("state.empty.accessibilityValue")
        case .loading: loc("state.loading.accessibilityValue")
        case .searching: loc("state.searching.accessibilityValue")
        case .pageEmpty: loc("state.pageEmpty.accessibilityValue")
        default: nil
        }
    }

    /// Whether the state reports a problem (focus moves to its button, announced at high priority).
    var isProblem: Bool {
        switch self {
        case .access, .placeholder, .card: true
        default: false
        }
    }

    /// Whether the empty state sits near the top (empty and no-match states) or centred.
    var isTopAligned: Bool {
        switch self {
        case .empty, .noMatches, .loading, .searching, .pageEmpty: true
        default: false
        }
    }

    static func accessTitle(_ kind: AccessPlaceholderKind, folderName: String) -> String {
        switch kind {
        case .writeOnly: loc("state.access.writeOnly.title \(folderName)")
        case .traverseOnly, .noAccess: loc("state.access.noPermission.title \(folderName)")
        case .denied: loc("state.access.denied.title")
        case .anotherUser: loc("state.access.anotherUser.title")
        }
    }

    static func accessMessage(_ kind: AccessPlaceholderKind) -> String? {
        switch kind {
        case .writeOnly: loc("state.access.writeOnly.message")
        case .traverseOnly: loc("state.access.traverseOnly.message")
        case .noAccess: loc("state.access.noAccess.message")
        case .denied, .anotherUser: nil
        }
    }
}
