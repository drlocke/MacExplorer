import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// One row of the address bar's suggestion list (NAV-060, NAV-063).
nonisolated struct AddressSuggestion: Hashable, Identifiable, Sendable {
    /// What a row stands for.
    enum Kind: Hashable {
        /// The top row: the typed text and what ↩ does ("Open Folder", NAV-051).
        case action
        /// A child folder of the typed folder.
        case folder
        /// A child file.
        case file
        /// A typed-path history entry.
        case history
        /// A recent folder (the history dropdown's second section).
        case recentFolder
        /// A `shell:` name.
        case shellName
        /// An environment variable.
        case variable
        /// A discovered network computer after `\\` (NAV-060).
        case host
        /// A section header (not selectable).
        case header
    }

    var id: String
    var kind: Kind
    /// The display name.
    var title: String
    /// The dimmed detail (the POSIX path, the history target).
    var detail: String
    /// The text a selected row puts into the field.
    var insertionText: String
    /// The badge ("History", "Folder", "File", the ↩ action).
    var badge: String
    /// The location for the icon and for opening the row, when known.
    var location: Location?
    /// The item URL (icons).
    var url: URL?
    /// The index of the history entry (removal with ⌦ or ⓧ, NAV-064).
    var historyText: String?

    /// Whether the row can be chosen.
    var isSelectable: Bool { kind != .header }
    /// Whether the row is a removable history entry.
    var isRemovable: Bool { kind == .history }
}

/// Computes the suggestion rows (NAV-060, NAV-063, NAV-065, NAV-061, NAV-066): children of the
/// folder typed so far (case- and diacritic-insensitive prefix, folders first), matching
/// typed-path history, `shell:` names, variable names, the discovered network computers after
/// `\\`; the top row previews the ↩ action; at most 12 rows, deduplicated by target. Folders
/// are listed off the main actor through the Model's `FolderListing`, once per typing session;
/// privacy-protected folders are only listed when access is known to be granted, so AutoSuggest
/// never triggers a privacy prompt.
@MainActor
final class AddressSuggestionEngine {
    let app: AppModel
    weak var tab: TabModel?
    private var listings: [String: [FileItem]] = [:]
    private var frequentPaths: [String: Int]?
    /// Network discovery while the typed text names a computer (`\\…`): discovery runs only
    /// while someone holds a browsing token, so the first `\\` of a session starts it and
    /// ``endSession()`` stops it.
    private var networkBrowsing: ObserverToken?
    private var networkObservation: ObserverToken?
    /// Called when the discovered computers change while discovery runs for a session (the
    /// address bar recomputes the rows of `\\…` input).
    var onHostsChanged: (() -> Void)?

    /// The most rows the list shows.
    static let rowLimit = 12

    init(app: AppModel, tab: TabModel?) {
        self.app = app
        self.tab = tab
    }

    /// Starts a typing session (cached listings are dropped).
    func beginSession() {
        listings.removeAll()
        frequentPaths = nil
    }

    /// Ends a typing session: network discovery started for `\\` input stops.
    func endSession() {
        networkObservation?.cancel()
        networkObservation = nil
        networkBrowsing?.cancel()
        networkBrowsing = nil
    }

    /// Whether the session keeps network discovery running (tests).
    var isBrowsingNetwork: Bool { networkBrowsing != nil }

    // MARK: Typing (NAV-060)

    /// The rows for typed text.
    func suggestions(for text: String) async -> [AddressSuggestion] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        var rows: [AddressSuggestion] = []
        if let action = await actionRow(for: trimmed) { rows.append(action) }
        if trimmed.lowercased().hasPrefix("shell:") {
            rows += shellRows(for: trimmed)
        } else if let hostRows = hostRows(for: trimmed) {
            rows += hostRows
        } else if let variableRows = variableRows(for: trimmed) {
            rows += variableRows
        } else {
            rows += await childRows(for: trimmed)
        }
        rows += historyRows(matching: trimmed)
        return Self.deduplicated(rows, limit: Self.rowLimit)
    }

    /// The candidates of inline completion and ⇥ completion: the child rows only.
    func completionCandidates(for text: String) async -> [AddressSuggestion] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("shell:") else { return [] }
        return await childRows(for: trimmed)
    }

    private func actionRow(for text: String) async -> AddressSuggestion? {
        guard let tab else { return nil }
        // Resolving looks into the typed folder: never inside a privacy-protected one that no
        // tab shows (NAV-151, no prompt while typing).
        if let split = splitPath(text), !mayList(split.folder) { return nil }
        let resolution = await tab.resolveAddress(text)
        let handler = await handlerName(for: resolution)
        guard let title = resolution.actionTitle(handlerName: handler) else { return nil }
        var location: Location?
        if case .navigate(let target, _, _) = resolution { location = target }
        return AddressSuggestion(id: "action", kind: .action, title: text, detail: expansionLine(for: text) ?? "", insertionText: text, badge: title,
                                 location: location, url: location?.folderURL)
    }

    /// The app ↩ hands a file or an address to (the action row names it: "Open with TextEdit",
    /// "Open in Safari", NAV-051); `nil` when it is not known.
    func handlerName(for resolution: AddressResolution) async -> String? {
        let applications = app.services.applications
        switch resolution {
        case .openFile(let url):
            return await applications.openPlan(for: [url]).groups.first?.application.name
        case .openURL(let url):
            guard let scheme = url.scheme else { return nil }
            return await applications.defaultApplication(forURLScheme: scheme)?.name
        default:
            return nil
        }
    }

    /// "→ /Users/alex/Library/Application Support": the expansion of the variables in a typed
    /// text (NAV-042), `nil` when it holds none.
    func expansionLine(for text: String) -> String? {
        let expansion = AddressResolver.expandVariables(in: text, context: app.addressContext(for: tab))
        guard expansion.didExpand, expansion.text != text else { return nil }
        var expanded = expansion.text
        // A Windows variable accepts `\` as the separator in the rest (`%USERPROFILE%\Desktop`).
        if expansion.usedWindowsSyntax { expanded = expanded.replacingOccurrences(of: "\\", with: "/") }
        return "→ " + expanded
    }

    private func shellRows(for text: String) -> [AddressSuggestion] {
        let partial = String(text.dropFirst("shell:".count))
        return KnownFolderTable.shellNames.filter { Self.hasPrefix($0, partial) }.map { name in
            AddressSuggestion(id: "shell:" + name, kind: .shellName, title: "shell:" + name, detail: "", insertionText: "shell:" + name,
                              badge: loc("address.suggestion.badge.folder"), location: nil, url: nil)
        }
    }

    /// The discovered computers after `\\` or `smb://` (NAV-060): the Model's host suggestions
    /// (computers with file sharing whose name starts with the typed part); `nil` for other
    /// input and once a share or path follows the computer.
    func hostRows(for text: String) -> [AddressSuggestion]? {
        guard let host = Self.typedServer(in: text) else { return nil }
        guard !host.contains("\\"), !host.contains("/") else { return nil }
        startBrowsingNetwork()
        return app.network.hostSuggestions(for: text, limit: Self.rowLimit).map { suggestion in
            AddressSuggestion(id: "host:" + suggestion.id, kind: .host, title: suggestion.name, detail: suggestion.text, insertionText: suggestion.text,
                              badge: loc("address.suggestion.badge.computer"), location: suggestion.location, url: nil)
        }
    }

    /// The text after `\\` or `smb://`, `nil` when the input does not name a server.
    nonisolated static func typedServer(in text: String) -> String? {
        if text.hasPrefix("\\\\") { return String(text.dropFirst(2)) }
        if text.lowercased().hasPrefix("smb://") { return String(text.dropFirst("smb://".count)) }
        return nil
    }

    private func startBrowsingNetwork() {
        guard networkBrowsing == nil else { return }
        networkBrowsing = app.network.beginBrowsing()
        networkObservation = app.network.addObserver { [weak self] in self?.onHostsChanged?() }
    }

    private func variableRows(for text: String) -> [AddressSuggestion]? {
        guard let marker = text.lastIndex(where: { $0 == "%" || $0 == "$" }) else { return nil }
        let isWindows = text[marker] == "%"
        let afterMarker = text[text.index(after: marker)...]
        // `%NAME%` that is already closed, or a `$` followed by a path, is not a partial variable.
        guard !afterMarker.contains("/"), !afterMarker.contains("%"), !afterMarker.contains(" ") else { return nil }
        let head = String(text[..<marker])
        // The `%` that closes a complete `%NAME%` does not start a new name.
        if isWindows, head.filter({ $0 == "%" }).count % 2 == 1 { return nil }
        let partial = String(afterMarker)
        let names = AddressResolver.variableNames(context: app.addressContext(for: tab))
        return names.filter { Self.hasPrefix($0, partial) }.prefix(Self.rowLimit).map { name in
            let insertion = head + (isWindows ? "%\(name)%" : "$\(name)")
            return AddressSuggestion(id: "var:" + name, kind: .variable, title: isWindows ? "%\(name)%" : "$\(name)", detail: expansionLine(for: insertion) ?? "",
                                     insertionText: insertion, badge: "", location: nil, url: nil)
        }
    }

    /// The folder typed so far and the partial last component.
    func splitPath(_ text: String) -> (folder: String, typedFolder: String, partial: String)? {
        let context = app.addressContext(for: tab)
        var expanded = AddressResolver.expandVariables(in: text, context: context).text
        if expanded == "~" || expanded.hasPrefix("~/") {
            expanded = app.homeDirectory.chromePath + expanded.dropFirst()
        } else if !expanded.hasPrefix("/") {
            guard let base = tab?.location.folderURL?.chromePath, !expanded.hasPrefix("~") else { return nil }
            expanded = (base == "/" ? "" : base) + "/" + expanded
        }
        guard let slash = expanded.lastIndex(of: "/") else { return nil }
        let folder = String(expanded[...slash])
        let partial = String(expanded[expanded.index(after: slash)...])
        let typedFolder = text.lastIndex(of: "/").map { String(text[...$0]) } ?? ""
        return (folder.count > 1 ? String(folder.dropLast()) : folder, typedFolder, partial)
    }

    private func childRows(for text: String) async -> [AddressSuggestion] {
        guard let split = splitPath(text) else { return [] }
        let showsHidden = app.settings[AppSettings.Keys.viewShowHiddenItems] || split.partial.hasPrefix(".")
        guard mayList(split.folder) else { return [] }
        let folderURL = URL(filePath: split.folder, directoryHint: .isDirectory)
        let access = await app.services.folderAccess.accessClass(of: folderURL)
        if access == .traverseOnly {
            // Only an exact existing child can be shown (NAV-060).
            guard !split.partial.isEmpty, let item = try? await app.services.fileSystem.item(at: folderURL.appending(component: split.partial)) else { return [] } // posix-name: typed POSIX component (NAV-G004)
            return [row(for: item, typedFolder: split.typedFolder)]
        }
        guard access != .writeOnly, access != .noAccess else { return [] }
        let items = await children(of: split.folder, showsHidden: showsHidden)
        let frequent = await frequentFolderRanks()
        let matches = items.filter { item in
            (showsHidden || !item.flags.contains(.hidden)) && (Self.hasPrefix(item.displayName, split.partial) || Self.hasPrefix(item.name, split.partial))
        }
        let sorted = matches.sorted { lhs, rhs in
            let lhsFolder = lhs.isFolderLike || lhs.flags.contains(.linkTargetIsDirectory)
            let rhsFolder = rhs.isFolderLike || rhs.flags.contains(.linkTargetIsDirectory)
            if lhsFolder != rhsFolder { return lhsFolder }
            let lhsRank = frequent[lhs.url.chromePath] ?? Int.max
            let rhsRank = frequent[rhs.url.chromePath] ?? Int.max
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
        return sorted.prefix(Self.rowLimit).map { row(for: $0, typedFolder: split.typedFolder) }
    }

    private func row(for item: FileItem, typedFolder: String) -> AddressSuggestion {
        let isFolder = item.isFolderLike || item.flags.contains(.linkTargetIsDirectory)
        let insertion = typedFolder + item.name + (isFolder ? "/" : "")
        // Names show in their display form (`Q1:Q2 Folder` reads `Q1/Q2 Folder`), the inserted
        // text keeps the POSIX form (NAV-G004).
        return AddressSuggestion(
            id: item.url.chromePath, kind: isFolder ? .folder : .file, title: FileNameCodec.display(fromPOSIX: item.displayName), detail: item.url.chromePath,
            insertionText: insertion,
            badge: isFolder ? loc("address.suggestion.badge.folder") : loc("address.suggestion.badge.file"),
            location: isFolder ? .chromeFolder(item.url) : nil, url: item.url
        )
    }

    private func children(of folder: String, showsHidden: Bool) async -> [FileItem] {
        let key = folder + (showsHidden ? "|h" : "")
        if let cached = listings[key] { return cached }
        var items: [FileItem] = []
        do {
            for try await batch in app.services.lister.list(URL(filePath: folder, directoryHint: .isDirectory), options: .init(includesHiddenItems: showsHidden)) {
                items += batch.items
            }
        } catch {
            items = []
        }
        listings[key] = items
        return items
    }

    private func frequentFolderRanks() async -> [String: Int] {
        if let frequentPaths { return frequentPaths }
        let folders = await app.stores.recentItems.frequentFolders(limit: 50)
        var ranks: [String: Int] = [:]
        for (index, folder) in folders.enumerated() { ranks[folder.url.chromePath] = index }
        frequentPaths = ranks
        return ranks
    }

    /// Whether a folder may be listed without risking a privacy prompt: Full Disk Access is
    /// granted, the folder is not protected, or a tab already shows the protected folder (its
    /// access was granted then).
    func mayList(_ folder: String) -> Bool {
        Self.mayList(folder, app: app)
    }

    /// ``mayList(_:)`` for any chrome surface that lists folders in the background (the
    /// breadcrumb's drop panels and subfolder probes, NAV-151).
    static func mayList(_ folder: String, app: AppModel) -> Bool {
        guard let root = protectedRoot(of: folder, home: app.homeDirectory.chromePath) else { return true }
        if app.fullDiskAccess == .granted { return true }
        return app.allTabs.contains { tab in
            guard let folder = tab.location.folderURL?.chromePath else { return false }
            let path = PrivacyProtectedLocations.canonicalPath(folder)
            return path == root || path.hasPrefix(root + "/")
        }
    }

    /// The privacy-protected root that contains a folder (Desktop, Documents, Downloads, iCloud
    /// Drive, File Provider storage, other apps' data in the Library, other volumes), `nil` for
    /// unprotected folders: Core's TCC rules (`PrivacyProtectedLocations`), in canonical form.
    static func protectedRoot(of folder: String, home: String) -> String? {
        PrivacyProtectedLocations.protectedRoot(of: folder, homeDirectory: home)
    }

    private func historyRows(matching text: String) -> [AddressSuggestion] {
        app.stores.addressHistory.entries.filter { Self.hasPrefix($0.text, text) || Self.hasPrefix($0.target, text) }.map { entry in
            AddressSuggestion(id: "history:" + entry.text, kind: .history, title: entry.text, detail: entry.target == entry.text ? "" : entry.target,
                              insertionText: entry.text, badge: loc("address.suggestion.badge.history"), location: nil, url: nil, historyText: entry.text)
        }
    }

    // MARK: History dropdown (NAV-063)

    /// The rows of the history dropdown: the typed-path history (newest first) and the Recent
    /// Folders section.
    func historyDropdownRows() async -> [AddressSuggestion] {
        var rows = app.stores.addressHistory.entries.map { entry in
            AddressSuggestion(id: "history:" + entry.text, kind: .history, title: entry.text, detail: entry.target == entry.text ? "" : entry.target,
                              insertionText: entry.text, badge: loc("address.suggestion.badge.history"), location: nil, url: nil, historyText: entry.text)
        }
        let recent = await app.stores.recentItems.recentFolders()
        if !recent.isEmpty {
            rows.append(AddressSuggestion(id: "header:recent", kind: .header, title: loc("address.suggestion.recentFolders"), detail: "", insertionText: "",
                                          badge: "", location: nil, url: nil))
            for folder in recent {
                let location = Location.chromeFolder(folder.url)
                rows.append(AddressSuggestion(id: "recent:" + folder.url.chromePath, kind: .recentFolder, title: app.displayName(ofFolder: folder.url),
                                              detail: folder.url.chromePath, insertionText: folder.url.chromePath, badge: "", location: location,
                                              url: folder.url))
            }
        }
        return rows
    }

    // MARK: Helpers

    /// A case- and diacritic-insensitive prefix match.
    nonisolated static func hasPrefix(_ text: String, _ prefix: String) -> Bool {
        guard !prefix.isEmpty else { return true }
        return text.range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Rows without duplicate targets (the first wins), at most `limit` selectable rows.
    nonisolated static func deduplicated(_ rows: [AddressSuggestion], limit: Int) -> [AddressSuggestion] {
        var seen: Set<String> = []
        var result: [AddressSuggestion] = []
        for row in rows {
            let key: String = row.location.map(\.identityKey) ?? row.insertionText.lowercased()
            guard row.kind == .action || seen.insert(key).inserted else { continue }
            if row.kind == .action { seen.insert(key) }
            result.append(row)
            if result.count >= limit { break }
        }
        return result
    }

    /// The longest common prefix of the candidates' insertion texts (⇥ completion, NAV-066).
    nonisolated static func commonPrefix(of texts: [String]) -> String {
        guard var prefix = texts.first else { return "" }
        for text in texts.dropFirst() {
            while !prefix.isEmpty, !text.lowercased().hasPrefix(prefix.lowercased()) { prefix.removeLast() }
        }
        return prefix
    }
}
