import Foundation

/// Generates unique names for copies, kept-both items, new items and aliases in the Windows or
/// Finder style (OPS-005, OPS-006, OPS-061, OPS-095, OPS-105, D-11).
///
/// Rules (OPS-006):
/// - Files and packages get the suffix before their **last** extension
///   (`archive.tar.gz` → `archive.tar - Copy.gz`); a name whose only dot is the leading one
///   (`.gitignore`) and a name without a dot have no extension; folders are never split
///   (`v1.2` → `v1.2 - Copy`).
/// - Aliases get the suffix after the **full** name, extension included
///   (`Report.pdf` → `Report.pdf - Alias`); an alias has no extension of its own.
/// - Numbers always use the lowest free n ≥ 2.
/// - The result never exceeds ``maximumBytes`` UTF-8 bytes: the base name is shortened on
///   grapheme-cluster boundaries, never the suffix or the extension.
///
/// Names are built in *display space* (`AC/DC - Copy.txt`); convert them with
/// ``FileNameCodec/posix(fromDisplay:)`` before they reach the file system. The existence probe
/// receives display names too. Suffixes are localized through the ExplorerCore String Catalog
/// (English ` - Copy`, German ` - Kopie`, other languages fall back to English).
///
/// The generator is race-safe when used with ``candidates(for:isFolder:strategy:)``: the caller
/// creates each candidate exclusively (`O_EXCL`, `RENAME_EXCL`) and moves on to the next
/// candidate on `EEXIST`.
public struct NameGenerator: Hashable, Sendable {
    /// The duplicate naming style (`files.copyNaming`).
    public enum Style: String, Hashable, Codable, Sendable, CaseIterable {
        /// `Name - Copy.ext`, `Name - Copy (2).ext`, keep both `Name (2).ext`, `Name - Alias`.
        case windows
        /// `Name copy.ext`, `Name copy 2.ext`, keep both `Name 2.ext`, `Name alias`.
        case finder
    }

    /// How a name is derived from the original name.
    public enum Strategy: Hashable, Sendable {
        /// A copy in the same folder (OPS-005): ` - Copy`, ` - Copy (n)`.
        case copySuffix
        /// Keep both and new items (OPS-061, OPS-095): the name itself, then ` (n)`.
        case numbered
        /// A new alias (D-11, OPS-105): ` - Alias`, ` - Alias (n)` after the full name.
        case aliasSuffix
    }

    /// `NAME_MAX` of APFS and HFS+ in UTF-8 bytes.
    public static let defaultMaximumBytes = 255

    /// The duplicate naming style (`files.copyNaming`).
    public var style: Style
    /// The longest allowed name in UTF-8 bytes of the POSIX form (`:` and `/` are one byte each,
    /// so the display form has the same length).
    public var maximumBytes: Int

    /// A generator; Windows style with the 255-byte name limit by default.
    public init(style: Style = .windows, maximumBytes: Int = NameGenerator.defaultMaximumBytes) {
        self.style = style
        self.maximumBytes = max(1, maximumBytes)
    }

    // MARK: - Extension handling

    /// Splits a name into its base and its last extension (without the dot), following the
    /// Windows last-dot rule. Folders are never split; a leading dot alone is not an extension
    /// separator (`.gitignore`), and a trailing dot has no extension (`name.`).
    public static func split(_ name: String, isFolder: Bool) -> (base: String, pathExtension: String?) {
        guard !isFolder, let dot = name.lastIndex(of: ".") else { return (name, nil) }
        let base = name[name.startIndex..<dot]
        let ext = name[name.index(after: dot)...]
        guard !base.isEmpty, !ext.isEmpty else { return (name, nil) }
        return (String(base), String(ext))
    }

    /// Multi-part archive extensions that belong together (`.tar.gz` …), longest first.
    public static let multipartArchiveExtensions = ["tar.gz", "tar.bz2", "tar.xz", "tar.zst", "tar.lz", "tar.lzma", "tar.z"]

    /// The name of an archive without its archive extension, both parts stripped for
    /// multi-part extensions (`photos.tar.gz` → `photos`, `data.zip` → `data`): the default
    /// folder name of Extract All and Extract to “Name” (DEV-083, DEV-084). Names without an
    /// extension stay as they are.
    public static func archiveBaseName(_ name: String) -> String {
        let lower = name.lowercased()
        for ext in multipartArchiveExtensions where lower.hasSuffix("." + ext) && name.count > ext.count + 1 {
            return String(name.dropLast(ext.count + 1))
        }
        return split(name, isFolder: false).base
    }

    // MARK: - Candidates

    /// The candidate for `attempt` (1-based). Attempt 1 is ` - Copy` / the unchanged name /
    /// ` - Alias`; attempt n ≥ 2 carries the number n.
    public func candidate(for name: String, isFolder: Bool, strategy: Strategy, attempt: Int) -> String {
        let attempt = max(1, attempt)
        switch strategy {
        case .aliasSuffix:
            let affix = attempt == 1 ? Self.aliasAffix(style: style) : Self.aliasNumberedAffix(style: style, number: attempt)
            return assemble(base: name, affix: affix, pathExtension: nil)
        case .copySuffix:
            let (base, ext) = Self.split(name, isFolder: isFolder)
            let affix = attempt == 1 ? Self.copyAffix(style: style) : Self.copyNumberedAffix(style: style, number: attempt)
            return assemble(base: base, affix: affix, pathExtension: ext)
        case .numbered:
            let (base, ext) = Self.split(name, isFolder: isFolder)
            let affix = attempt == 1 ? "" : Self.numberedAffix(style: style, number: attempt)
            return assemble(base: base, affix: affix, pathExtension: ext)
        }
    }

    /// The candidates in order (attempt 1, 2, 3, …). The sequence is infinite; iterate until a
    /// candidate can be created exclusively.
    public func candidates(for name: String, isFolder: Bool, strategy: Strategy) -> Candidates {
        Candidates(generator: self, name: name, isFolder: isFolder, strategy: strategy)
    }

    /// The first candidate for which `exists` returns `false` (lowest free number).
    ///
    /// The probe must use the destination file system (case- and normalization-insensitive on
    /// APFS by default), never a plain string comparison. At most `limit` candidates are tried;
    /// the last one is returned when all exist.
    public func uniqueName(
        for name: String,
        isFolder: Bool,
        strategy: Strategy,
        limit: Int = 100_000,
        exists: (String) throws -> Bool
    ) rethrows -> String {
        var last = name
        for (index, candidate) in candidates(for: name, isFolder: isFolder, strategy: strategy).enumerated() {
            last = candidate
            if try !exists(candidate) || index + 1 >= limit { break }
        }
        return last
    }

    /// Async variant of ``uniqueName(for:isFolder:strategy:limit:exists:)`` for probes that run
    /// off the calling actor.
    public func uniqueName(
        for name: String,
        isFolder: Bool,
        strategy: Strategy,
        limit: Int = 100_000,
        exists: (String) async throws -> Bool
    ) async rethrows -> String {
        var last = name
        for (index, candidate) in candidates(for: name, isFolder: isFolder, strategy: strategy).enumerated() {
            last = candidate
            if try await !exists(candidate) || index + 1 >= limit { break }
        }
        return last
    }

    /// An infinite, lazily computed sequence of candidate names.
    public struct Candidates: Sequence, Sendable {
        let generator: NameGenerator
        let name: String
        let isFolder: Bool
        let strategy: Strategy

        public func makeIterator() -> Iterator {
            Iterator(generator: generator, name: name, isFolder: isFolder, strategy: strategy, attempt: 0)
        }

        /// The iterator of the candidates.
        public struct Iterator: IteratorProtocol, Sendable {
            let generator: NameGenerator
            let name: String
            let isFolder: Bool
            let strategy: Strategy
            var attempt: Int

            public mutating func next() -> String? {
                attempt += 1
                return generator.candidate(for: name, isFolder: isFolder, strategy: strategy, attempt: attempt)
            }
        }
    }

    // MARK: - New items

    /// The default name of a new folder: "New folder" / „Neuer Ordner“ (OPS-095).
    public static var newFolderBaseName: String { loc("name.newFolder") }

    /// The default name of the folder created by New Folder with Selection:
    /// "New Folder With Items" / „Neuer Ordner mit Objekten“ (OPS-100).
    public static var newFolderWithItemsBaseName: String { loc("name.newFolderWithItems") }

    /// The first free name for a new item called `baseName` ("New folder", "New folder (2)" …).
    public func newItemName(_ baseName: String, isFolder: Bool, exists: (String) throws -> Bool) rethrows -> String {
        try uniqueName(for: baseName, isFolder: isFolder, strategy: .numbered, exists: exists)
    }

    // MARK: - Renaming several items at once (OPS-091)

    /// One item of a multiple rename.
    public struct MultiRenameItem: Hashable, Sendable {
        /// The current display name including the extension.
        public var name: String
        /// Whether the existing item is a folder.
        public var isFolder: Bool

        /// An existing item.
        public init(name: String, isFolder: Bool) {
            self.name = name
            self.isFolder = isFolder
        }
    }

    /// The new names when several items are renamed to one typed name (OPS-091): every item gets
    /// `typedName (n)` numbered from (1) in the given (view) order and keeps its own extension. If
    /// the user typed an extension that differs from the focused item's extension (extensions
    /// shown), that extension applies to every file (not to folders). A number is skipped for an
    /// item when the resulting name is already taken by an item outside the selection.
    ///
    /// - Parameters:
    ///   - typedName: the text committed in the editor (display form).
    ///   - focusedItemName: the name of the item that was edited (its extension decides whether
    ///     the typed text contains a new extension).
    ///   - showsExtensions: whether the editor showed the extension.
    ///   - isTaken: probe for names outside the selection (case-insensitive on most volumes).
    public func multiRenameNames(
        typedName: String,
        focusedItemName: String,
        items: [MultiRenameItem],
        showsExtensions: Bool,
        isTaken: (String) throws -> Bool
    ) rethrows -> [String] {
        let trimmed = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = trimmed
        var overridingExtension: String?
        if showsExtensions {
            let focusedIsFolder = items.first(where: { $0.name == focusedItemName })?.isFolder ?? false
            let focused = Self.split(focusedItemName, isFolder: focusedIsFolder)
            let typed = Self.split(trimmed, isFolder: false)
            if let typedExtension = typed.pathExtension {
                if let focusedExtension = focused.pathExtension, focusedExtension.caseInsensitiveCompare(typedExtension) == .orderedSame {
                    base = typed.base
                } else if !focusedIsFolder {
                    base = typed.base
                    overridingExtension = typedExtension
                }
            }
        }
        var names: [String] = []
        var number = 1
        for item in items {
            let ext: String?
            if item.isFolder {
                ext = nil
            } else {
                ext = overridingExtension ?? Self.split(item.name, isFolder: false).pathExtension
            }
            while true {
                let candidate = assemble(base: base, affix: Self.multiRenameAffix(number: number), pathExtension: ext)
                number += 1
                if try !isTaken(candidate) {
                    names.append(candidate)
                    break
                }
            }
        }
        return names
    }

    // MARK: - Assembly

    /// Joins base, affix and extension and shortens the base on grapheme boundaries until the
    /// UTF-8 length fits ``maximumBytes``.
    func assemble(base: String, affix: String, pathExtension: String?) -> String {
        let tail = affix + (pathExtension.map { "." + $0 } ?? "")
        let budget = maximumBytes - tail.utf8.count
        return Self.truncated(base, toBytes: max(0, budget)) + tail
    }

    /// `text` shortened to at most `bytes` UTF-8 bytes, cut on a grapheme-cluster boundary.
    public static func truncated(_ text: String, toBytes bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        var result = ""
        var count = 0
        for character in text {
            let length = String(character).utf8.count
            if count + length > bytes { break }
            result.append(character)
            count += length
        }
        return result
    }

    // MARK: - Localized affixes

    /// The affixes are the catalog formats applied to an empty base name (every format puts the
    /// base name first: "%@ - Copy").
    static func copyAffix(style: Style) -> String {
        let base = ""
        switch style {
        case .windows: return loc("name.copy.windows \(base)")
        case .finder: return loc("name.copy.finder \(base)")
        }
    }

    static func copyNumberedAffix(style: Style, number: Int) -> String {
        let base = ""
        let text = String(number)
        switch style {
        case .windows: return loc("name.copy.windows.numbered \(base) \(text)")
        case .finder: return loc("name.copy.finder.numbered \(base) \(text)")
        }
    }

    static func numberedAffix(style: Style, number: Int) -> String {
        let base = ""
        let text = String(number)
        switch style {
        case .windows: return loc("name.numbered.windows \(base) \(text)")
        case .finder: return loc("name.numbered.finder \(base) \(text)")
        }
    }

    static func aliasAffix(style: Style) -> String {
        let base = ""
        switch style {
        case .windows: return loc("name.alias.windows \(base)")
        case .finder: return loc("name.alias.finder \(base)")
        }
    }

    static func aliasNumberedAffix(style: Style, number: Int) -> String {
        let base = ""
        let text = String(number)
        switch style {
        case .windows: return loc("name.alias.windows.numbered \(base) \(text)")
        case .finder: return loc("name.alias.finder.numbered \(base) \(text)")
        }
    }

    /// Multiple rename always uses the Windows form ` (n)` (OPS-091).
    static func multiRenameAffix(number: Int) -> String {
        let base = ""
        let text = String(number)
        return loc("name.numbered.windows \(base) \(text)")
    }
}
