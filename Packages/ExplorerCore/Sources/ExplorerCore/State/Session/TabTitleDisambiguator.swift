import Foundation

/// Parent-folder suffixes for tabs (and window titles) that show different folders with the same
/// name: "src — ProjectA" (TABS-G17, TABS-G18). Pure; the inputs come from the breadcrumb
/// model's cached names, so no file-system access happens on the main actor.
public enum TabTitleDisambiguator {
    /// One tab (or window) to disambiguate.
    public struct Input: Hashable, Sendable, Identifiable {
        /// What the tab shows.
        public enum Kind: Hashable, Sendable {
            /// A file-system folder.
            case folder
            /// The root of a volume.
            case volumeRoot
            /// Home, This Mac, Network, Trash, Gallery and other virtual locations: never suffixed.
            case virtual
            /// Search results: `displayName` is the search title and `ancestorDisplayNames` are the
            /// scope folder's names, so the suffix names the scope ("… Search Results in src —
            /// ProjectA").
            case search
        }

        /// The tab (or window) the suffix is for.
        public var id: UUID
        /// The title before disambiguation.
        public var displayName: String
        /// The folder identity (volume UUID + file resource ID, or the canonical path). Tabs on the
        /// same folder never get a suffix because of each other.
        public var identity: String
        /// The ancestors' display names, parent first.
        public var ancestorDisplayNames: [String]
        /// What the tab shows.
        public var kind: Kind
        /// The mount-point name of the folder's volume ("Untitled 1"), the first fallback.
        public var mountPointName: String?
        /// The BSD name of the volume ("disk5s1"), the second fallback.
        public var bsdName: String?

        /// A tab description.
        public init(
            id: UUID,
            displayName: String,
            identity: String,
            ancestorDisplayNames: [String],
            kind: Kind = .folder,
            mountPointName: String? = nil,
            bsdName: String? = nil
        ) {
            self.id = id
            self.displayName = displayName
            self.identity = identity
            self.ancestorDisplayNames = ancestorDisplayNames
            self.kind = kind
            self.mountPointName = mountPointName
            self.bsdName = bsdName
        }
    }

    /// Below this text width the suffix is hidden in the tab (it stays in the accessibility
    /// label).
    public static let minimumTextWidthForSuffix: Double = 90

    /// The separator between ancestor names (the breadcrumb separator).
    public static let separator = " › "

    /// The suffixes of the tabs that need one, keyed by input ID.
    ///
    /// Titles are grouped after Unicode NFC normalization and case folding; within a group of
    /// different folders the suffix uses the smallest number k of ancestor names that makes the
    /// titles differ pairwise: "<parent>", "<grandparent> › <parent>" or "<ancestor> › … ›
    /// <parent>". Without a distinguishing ancestor it falls back to the mount-point name, the
    /// BSD name, then an ordinal. Off when `enabled` is false
    /// (`general.tabs.showParentFolderForSameNames`) or in full-path mode (`view.fullPathInTitle`).
    public static func suffixes(for inputs: [Input], enabled: Bool = true, fullPathMode: Bool = false) -> [UUID: String] {
        guard enabled, !fullPathMode else { return [:] }
        let eligible = inputs.filter { $0.kind != .virtual }
        var groups: [String: [Input]] = [:]
        var order: [String] = []
        for input in eligible {
            let key = fold(input.displayName)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(input)
        }
        var result: [UUID: String] = [:]
        for key in order {
            guard let group = groups[key] else { continue }
            var representatives: [Input] = []
            var seen = Set<String>()
            for input in group where seen.insert(input.identity).inserted { representatives.append(input) }
            guard representatives.count > 1 else { continue }
            let suffixByIdentity = suffixesForDistinctFolders(representatives)
            for input in group {
                if let suffix = suffixByIdentity[input.identity] { result[input.id] = suffix }
            }
        }
        return result
    }

    private static func suffixesForDistinctFolders(_ folders: [Input]) -> [String: String] {
        let depth = folders.map(\.ancestorDisplayNames.count).max() ?? 0
        if depth > 0 {
            for k in 1...depth {
                let keys = folders.map { input in input.ancestorDisplayNames.prefix(k).map(fold) }
                if Set(keys).count == folders.count {
                    return Dictionary(uniqueKeysWithValues: folders.map { ($0.identity, format($0.ancestorDisplayNames, k: k)) })
                }
            }
        }
        let mountNames = folders.map { $0.mountPointName.map(fold) ?? "" }
        if !mountNames.contains(""), Set(mountNames).count == folders.count {
            return Dictionary(uniqueKeysWithValues: folders.map { ($0.identity, $0.mountPointName ?? "") })
        }
        let bsdNames = folders.map { $0.bsdName ?? "" }
        if !bsdNames.contains(""), Set(bsdNames).count == folders.count {
            return Dictionary(uniqueKeysWithValues: folders.map { ($0.identity, $0.bsdName ?? "") })
        }
        return Dictionary(uniqueKeysWithValues: folders.enumerated().map { ($0.element.identity, String($0.offset + 1)) })
    }

    private static func format(_ ancestors: [String], k: Int) -> String {
        let count = min(k, ancestors.count)
        guard count > 0 else { return "" }
        switch count {
        case 1: return ancestors[0]
        case 2: return ancestors[1] + separator + ancestors[0]
        default: return ancestors[count - 1] + separator + "…" + separator + ancestors[0]
        }
    }

    /// The comparison form of a name: NFC-normalized and case-folded.
    public static func fold(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.folding(options: [.caseInsensitive], locale: nil)
    }

    /// The visible title: "src — ProjectA" (format key `tab.title.withSuffix`, so languages can
    /// reorder it).
    public static func title(_ name: String, suffix: String?) -> String {
        guard let suffix, !suffix.isEmpty else { return name }
        return loc("tab.title.withSuffix \(name) \(suffix)")
    }

    /// The accessibility label: "src, ProjectA".
    public static func accessibilityTitle(_ name: String, suffix: String?) -> String {
        guard let suffix, !suffix.isEmpty else { return name }
        return loc("tab.title.withSuffix.accessibility \(name) \(suffix)")
    }

    /// Whether the suffix is drawn at `textWidth` (hidden below about 90 pt).
    public static func showsSuffix(atTextWidth textWidth: Double) -> Bool {
        textWidth >= minimumTextWidthForSuffix
    }
}
