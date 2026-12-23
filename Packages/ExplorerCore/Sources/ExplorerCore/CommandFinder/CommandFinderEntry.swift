import Foundation

/// One entry of Find Command or Folder… (PAL-002): what is shown and what it is found by. What
/// choosing it does belongs to ExplorerModel (`CommandFinderAction`).
public struct CommandFinderEntry: Identifiable, Hashable, Sendable {
    /// What an entry stands for. The order decides between equally good matches.
    public enum Kind: String, Hashable, Sendable, Codable, CaseIterable {
        /// A command of the menus.
        case command
        /// A folder, a drive or a location such as This Mac.
        case folder
        /// A favorite file.
        case favorite
        /// An open tab.
        case tab
        /// A workspace.
        case workspace
        /// A server; choosing it connects with its default way in.
        case server
        /// A saved search.
        case savedSearch
        /// A setting.
        case setting
        /// The typed path or address and its completions.
        case address
        /// The hand-over of the text to the normal search.
        case search

        /// Whether choosing an entry of this kind is remembered (PAL-006): not the typed text.
        public var isRemembered: Bool { self != .address && self != .search && self != .tab }

        /// The most entries of a kind shown for a query.
        var limit: Int {
            switch self {
            case .command: 8
            case .folder: 6
            case .setting: 5
            case .address: 9
            case .search: 1
            case .favorite, .tab, .workspace, .server, .savedSearch: 4
            }
        }
    }

    /// The identity of an entry: its kind and a key within the kind (the command ID, the folder's
    /// path, the setting's key). It is what the usage history stores.
    public struct ID: Hashable, Sendable, Codable, CustomStringConvertible {
        /// The kind.
        public let kind: Kind
        /// The key within the kind.
        public let key: String

        /// An identity.
        public init(_ kind: Kind, _ key: String) {
            self.kind = kind
            self.key = key
        }

        /// The identity from its text ("command:file.rename"), `nil` for an unknown kind.
        public init?(_ text: String) {
            guard let colon = text.firstIndex(of: ":"), let kind = Kind(rawValue: String(text[..<colon])) else { return nil }
            self.init(kind, String(text[text.index(after: colon)...]))
        }

        public var description: String { "\(kind.rawValue):\(key)" }
    }

    /// The icon of an entry.
    public enum Icon: Hashable, Sendable {
        /// An SF Symbol.
        case symbol(String)
        /// The icon of a location (a folder's own icon, a tag's dot).
        case location(Location)
        /// The icon of a file or an app.
        case file(URL)
    }

    /// The identity.
    public let id: ID
    /// The name shown.
    public var title: String
    /// Where the entry is, shown below the name: the menu, the folder's path, the section of Settings.
    public var detail: String
    /// The icon.
    public var icon: Icon
    /// The command whose shortcut is shown (a command, or a folder that has one in the Go menu).
    public var command: CommandID?
    /// The texts the entry is found by.
    public var fields: [CommandFinderField]

    /// An entry found by its title, its detail and further texts.
    public init(id: ID, title: String, detail: String = "", icon: Icon, command: CommandID? = nil,
                otherTitles: [String] = [], keywords: [String] = []) {
        self.id = id
        self.title = title
        self.detail = detail
        self.icon = icon
        self.command = command
        var fields = CommandFinderField.fields(.title, title)
        var seen: Set<String> = [title]
        for text in otherTitles where seen.insert(text).inserted { fields += CommandFinderField.fields(.otherTitle, text) }
        for text in keywords where seen.insert(text).inserted { fields += CommandFinderField.fields(.keyword, text) }
        if !detail.isEmpty { fields += CommandFinderField.fields(.place, detail) }
        self.fields = fields
    }
}

/// Whether an entry can be chosen now, asked when it was found.
public struct CommandFinderAvailability: Hashable, Sendable {
    /// Whether the entry is left out.
    public var isHidden: Bool
    /// Whether the entry can be chosen.
    public var isAvailable: Bool
    /// Why it cannot be chosen, when the command says so.
    public var reason: String?
    /// The title that fits the moment ("Copy 3 Items"), `nil` for the entry's own.
    public var title: String?
    /// Whether the command is switched on (a check mark in the menu).
    public var isOn: Bool

    /// An availability.
    public init(isHidden: Bool = false, isAvailable: Bool = true, reason: String? = nil, title: String? = nil, isOn: Bool = false) {
        self.isHidden = isHidden
        self.isAvailable = isAvailable
        self.reason = reason
        self.title = title
        self.isOn = isOn
    }

    /// Available without further facts.
    public static let available = CommandFinderAvailability()
    /// Left out.
    public static let hidden = CommandFinderAvailability(isHidden: true, isAvailable: false)
}

/// A found entry as the list shows it.
public struct CommandFinderResult: Identifiable, Hashable, Sendable {
    /// The entry.
    public var entry: CommandFinderEntry
    /// Whether and how it can be chosen.
    public var availability: CommandFinderAvailability
    /// The matched letters of ``title`` (UTF-16 ranges).
    public var highlights: [NSRange]

    /// A result.
    public init(entry: CommandFinderEntry, availability: CommandFinderAvailability = .available, highlights: [NSRange] = []) {
        self.entry = entry
        self.availability = availability
        self.highlights = highlights
    }

    public var id: CommandFinderEntry.ID { entry.id }
    /// The title shown.
    public var title: String { availability.title ?? entry.title }
    /// Whether the result can be chosen.
    public var isAvailable: Bool { availability.isAvailable }
}

/// A headed group of results.
public struct CommandFinderSection: Identifiable, Hashable, Sendable {
    /// What a group holds.
    public enum Content: Hashable, Sendable {
        /// The results of one kind.
        case kind(CommandFinderEntry.Kind)
        /// The entries used last (empty field).
        case recent
        /// Useful commands for the current selection (empty field).
        case suggestions
    }

    /// What the group holds.
    public let content: Content
    /// The results in order.
    public var results: [CommandFinderResult]

    /// A group.
    public init(_ content: Content, results: [CommandFinderResult]) {
        self.content = content
        self.results = results
    }

    public var id: Content { content }

    /// The heading; none for the hand-over to the search.
    public var title: String? {
        switch content {
        case .recent: loc("commandFinder.section.recent")
        case .suggestions: loc("commandFinder.section.suggestions")
        case .kind(let kind):
            switch kind {
            case .command: loc("commandFinder.section.commands")
            case .folder: loc("commandFinder.section.folders")
            case .favorite: loc("commandFinder.section.favorites")
            case .tab: loc("commandFinder.section.tabs")
            case .workspace: loc("commandFinder.section.workspaces")
            case .server: loc("commandFinder.section.servers")
            case .savedSearch: loc("commandFinder.section.savedSearches")
            case .setting: loc("commandFinder.section.settings")
            case .address: loc("commandFinder.section.address")
            case .search: nil
            }
        }
    }
}

/// Orders the entries found for a query (PAL-003, PAL-004, PAL-006).
public enum CommandFinderRanking {
    /// The number of solid matches from which on no slips are forgiven any more.
    static let tolerantThreshold = 6
    /// The rating of a solid match: a word, a part of a word or complete initials.
    static let solidScore = 37.0
    /// The most points a frequently used entry gains: enough to win against an equally good
    /// match, too few to put a poor match before a good one.
    static let usageBonus = 18.0

    /// The points of a usage score (0 = never used, about 1 = used once just now).
    static func bonus(forUsage score: Double) -> Double {
        usageBonus * (1 - exp(-max(score, 0)))
    }

    /// The groups for a query. The group with the best match comes first; in a group the entries
    /// that can be chosen come before the others.
    ///
    /// - Parameters:
    ///   - entries: every entry, in the order that decides between equally good matches.
    ///   - usage: how much an entry was used lately.
    ///   - availability: asked once for every entry that matches.
    public static func sections(for query: CommandFinderQuery, entries: [CommandFinderEntry], usage: (CommandFinderEntry.ID) -> Double,
                                availability: (CommandFinderEntry) -> CommandFinderAvailability) -> [CommandFinderSection] {
        struct Candidate {
            var index: Int
            var score: Double
            var availability: CommandFinderAvailability
        }
        var found: [Candidate] = []
        var missed: [Int] = []
        var solidCount = 0
        func add(_ index: Int, _ score: Double) {
            let state = availability(entries[index])
            guard !state.isHidden else { return }
            found.append(Candidate(index: index, score: score + bonus(forUsage: usage(entries[index].id)), availability: state))
        }
        for index in entries.indices {
            guard let score = CommandFinderMatcher.score(query, in: entries[index].fields) else {
                missed.append(index)
                continue
            }
            if score >= solidScore { solidCount += 1 }
            add(index, score)
        }
        if solidCount < tolerantThreshold {
            for index in missed {
                if let score = CommandFinderMatcher.score(query, in: entries[index].fields, tolerant: true) { add(index, score) }
            }
        }
        found.sort { lhs, rhs in
            if lhs.availability.isAvailable != rhs.availability.isAvailable { return lhs.availability.isAvailable }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.index < rhs.index
        }
        var order: [CommandFinderEntry.Kind] = []
        var groups: [CommandFinderEntry.Kind: [CommandFinderResult]] = [:]
        for candidate in found {
            let entry = entries[candidate.index]
            let kind = entry.id.kind
            if groups[kind] == nil { order.append(kind) }
            guard groups[kind, default: []].count < kind.limit else { continue }
            let title = candidate.availability.title ?? entry.title
            groups[kind, default: []].append(CommandFinderResult(entry: entry, availability: candidate.availability,
                                                                 highlights: CommandFinderMatcher.highlights(query, in: title)))
        }
        return order.map { CommandFinderSection(.kind($0), results: groups[$0] ?? []) }
    }
}
