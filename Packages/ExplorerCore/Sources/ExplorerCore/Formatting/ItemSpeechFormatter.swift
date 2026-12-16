import Foundation

/// Composes the VoiceOver description of an item (A11Y-G002, A11Y-G019).
///
/// The label is built in a fixed order and joined with ", ":
/// 1. **name** — the displayed name; with hidden extensions the extension is appended when
///    `accessibility.speakExtensions` is on (default);
/// 2. **states** that are set, in this order: cut, hidden, locked, alias or symbolic link,
///    original missing, package;
/// 3. **kind** — the type description;
/// 4. **properties** — size (spoken with the visible digits), the primary date, tags, cloud status;
/// 5. **position** ("12 of 340"), only where VoiceOver does not speak it natively.
///
/// "Selected" is never part of the label, and spoken strings contain no "…", "›" or emoji.
public struct ItemSpeechFormatter: Sendable {
    /// `accessibility.itemDescriptions` (A11Y-G003).
    public enum Verbosity: String, Sendable, Hashable, Codable, CaseIterable {
        /// Name and states.
        case brief
        /// Name, states and kind (default).
        case standard
        /// Name, states, kind, size, date, tags and cloud status.
        case full

        /// The label parts of the verbosity.
        public var parts: Parts {
            switch self {
            case .brief: [.name, .states]
            case .standard: [.name, .states, .kind]
            case .full: [.name, .states, .kind, .size, .date, .tags, .cloudStatus]
            }
        }
    }

    /// The parts of a label.
    public struct Parts: OptionSet, Sendable, Hashable {
        /// The part bits.
        public let rawValue: UInt8
        /// Parts from their bits.
        public init(rawValue: UInt8) { self.rawValue = rawValue }

        /// The displayed name.
        public static let name = Parts(rawValue: 1 << 0)
        /// Cut, hidden, locked, alias, symbolic link, original missing, package.
        public static let states = Parts(rawValue: 1 << 1)
        /// The type description.
        public static let kind = Parts(rawValue: 1 << 2)
        /// The size with the visible digits.
        public static let size = Parts(rawValue: 1 << 3)
        /// The primary date of the view.
        public static let date = Parts(rawValue: 1 << 4)
        /// The tag names.
        public static let tags = Parts(rawValue: 1 << 5)
        /// The cloud sync status.
        public static let cloudStatus = Parts(rawValue: 1 << 6)
        /// "12 of 340" where VoiceOver does not announce the position.
        public static let position = Parts(rawValue: 1 << 7)
    }

    /// The states an item can be announced with, in announcement order.
    public enum State: String, Sendable, Hashable, CaseIterable {
        /// The item is cut (pending move).
        case cut
        /// The item is hidden.
        case hidden
        /// The item is locked.
        case locked
        /// The item is an alias.
        case alias
        /// The item is a symbolic link.
        case symbolicLink
        /// The alias or link target is missing.
        case originalMissing
        /// The item is a package shown as a file.
        case package

        /// The spoken word ("cut" / „ausgeschnitten“).
        public var word: String {
            switch self {
            case .cut: loc("a11y.item.state.cut")
            case .hidden: loc("a11y.item.state.hidden")
            case .locked: loc("a11y.item.state.locked")
            case .alias: loc("a11y.item.state.alias")
            case .symbolicLink: loc("a11y.item.state.symbolicLink")
            case .originalMissing: loc("a11y.item.state.originalMissing")
            case .package: loc("a11y.item.state.package")
            }
        }
    }

    /// What the label needs besides the item.
    public struct Context: Sendable {
        /// The item is cut (pending move).
        public var isCut: Bool
        /// The link target is missing (broken alias or symbolic link).
        public var isLinkBroken: Bool
        /// The number of items of a folder, when known.
        public var folderItemCount: Int?
        /// The position in the view (1-based) and the item count, for surfaces where VoiceOver
        /// does not announce the position natively.
        public var position: (index: Int, count: Int)?
        /// The view's primary date column (`dateModified` by default).
        public var dateKey: PropertyKey
        /// `accessibility.speakExtensions`.
        public var speaksExtensions: Bool
        /// Display-name rules (extension hiding).
        public var nameFormatter: DisplayNameFormatter
        /// `view.sizeUnits`.
        public var sizeUnits: SizeFormatter.Units
        /// `view.dateFormat`.
        public var dateFormat: DateFormatterStyle
        /// The locale of numbers and dates.
        public var locale: Locale
        /// The time zone of dates.
        public var timeZone: TimeZone
        /// The reference time for relative dates; `nil` = now.
        public var now: Date?

        /// A context; the defaults describe a normal item in the Details view.
        public init(
            isCut: Bool = false,
            isLinkBroken: Bool = false,
            folderItemCount: Int? = nil,
            position: (index: Int, count: Int)? = nil,
            dateKey: PropertyKey = .dateModified,
            speaksExtensions: Bool = true,
            nameFormatter: DisplayNameFormatter = DisplayNameFormatter(),
            sizeUnits: SizeFormatter.Units = .binary,
            dateFormat: DateFormatterStyle = .short,
            locale: Locale = .autoupdatingCurrent,
            timeZone: TimeZone = .autoupdatingCurrent,
            now: Date? = nil
        ) {
            self.isCut = isCut
            self.isLinkBroken = isLinkBroken
            self.folderItemCount = folderItemCount
            self.position = position
            self.dateKey = dateKey
            self.speaksExtensions = speaksExtensions
            self.nameFormatter = nameFormatter
            self.sizeUnits = sizeUnits
            self.dateFormat = dateFormat
            self.locale = locale
            self.timeZone = timeZone
            self.now = now
        }
    }

    /// A formatter.
    public init() {}

    /// The accessibility label of `item` with the given parts.
    public func label(for item: FileItem, parts: Parts, context: Context = Context()) -> String {
        var pieces: [String] = []
        if parts.contains(.name) { pieces.append(spokenName(for: item, context: context)) }
        if parts.contains(.states) { pieces.append(contentsOf: states(of: item, context: context).map(\.word)) }
        if parts.contains(.kind), !item.typeDescription.isEmpty { pieces.append(item.typeDescription) }
        if parts.contains(.size), let size = spokenSize(for: item, context: context) { pieces.append(size) }
        if parts.contains(.date), let date = spokenDate(for: item, context: context) { pieces.append(date) }
        if parts.contains(.tags), !item.tags.isEmpty {
            let names = item.tags.map(\.name).joined(separator: loc("a11y.item.listSeparator"))
            pieces.append(loc("a11y.item.tags \(names)"))
        }
        if parts.contains(.cloudStatus), let status = item.cloudStatus { pieces.append(spokenCloudStatus(status, locale: context.locale)) }
        if parts.contains(.position), let position = context.position {
            pieces.append(FormattingLocalization.loc("a11y.item.position \(position.index) \(position.count)", locale: context.locale))
        }
        return pieces.filter { !$0.isEmpty }.joined(separator: loc("a11y.item.listSeparator"))
    }

    /// The label for a verbosity level.
    public func label(for item: FileItem, verbosity: Verbosity, context: Context = Context()) -> String {
        label(for: item, parts: verbosity.parts, context: context)
    }

    /// The action hint (`accessibilityHelp`): "Press Return to open. Press Space for Quick Look."
    /// or, with `keyboard.returnKeyRenames` on, "Press Return to rename."
    public func help(returnKeyRenames: Bool) -> String {
        returnKeyRenames ? loc("a11y.item.help.rename") : loc("a11y.item.help.open")
    }

    /// The states of `item` in announcement order.
    public func states(of item: FileItem, context: Context) -> [State] {
        var result: [State] = []
        if context.isCut { result.append(.cut) }
        if item.isHiddenByFlagOrName { result.append(.hidden) }
        if item.flags.contains(.locked) { result.append(.locked) }
        if item.kind == .alias { result.append(.alias) }
        if item.kind == .symlink { result.append(.symbolicLink) }
        if context.isLinkBroken, item.kind == .alias || item.kind == .symlink { result.append(.originalMissing) }
        if item.kind == .package { result.append(.package) }
        return result
    }

    /// The spoken name: the displayed name, with the extension when it is hidden and
    /// `accessibility.speakExtensions` is on.
    public func spokenName(for item: FileItem, context: Context) -> String {
        if context.speaksExtensions { return context.nameFormatter.fullDisplayName(for: item) }
        return context.nameFormatter.displayName(for: item)
    }

    /// The spoken size: files "2.10 megabytes"; folders "12 items" when the count is known.
    public func spokenSize(for item: FileItem, context: Context) -> String? {
        if item.isFolderLike {
            guard let count = context.folderItemCount else { return nil }
            return FormattingLocalization.loc("a11y.item.itemCount \(count)", locale: context.locale)
        }
        guard let size = item.size else { return nil }
        return SizeFormatter(units: context.sizeUnits, locale: context.locale).spokenString(fromByteCount: size)
    }

    /// The spoken primary date: "modified September 25, 2026 at 2:03 PM" or, with relative
    /// dates, "modified yesterday at 2:03 PM".
    public func spokenDate(for item: FileItem, context: Context) -> String? {
        guard case .date(let date) = item.propertyValue(for: context.dateKey) else { return nil }
        let now = context.now ?? Date()
        let text = context.dateFormat.spokenString(from: date, locale: context.locale, timeZone: context.timeZone, now: now)
        let relative = context.dateFormat.isSpokenRelative(date, locale: context.locale, timeZone: context.timeZone, now: now)
        switch (context.dateKey, relative) {
        case (.dateCreated, false): return loc("a11y.item.date.created \(text)")
        case (.dateCreated, true): return loc("a11y.item.date.created.relative \(text)")
        case (.dateAccessed, false), (.dateLastOpened, false): return loc("a11y.item.date.accessed \(text)")
        case (.dateAccessed, true), (.dateLastOpened, true): return loc("a11y.item.date.accessed.relative \(text)")
        case (.dateAdded, false): return loc("a11y.item.date.added \(text)")
        case (.dateAdded, true): return loc("a11y.item.date.added.relative \(text)")
        case (.dateTaken, false): return loc("a11y.item.date.taken \(text)")
        case (.dateTaken, true): return loc("a11y.item.date.taken.relative \(text)")
        case (.dateDeleted, false): return loc("a11y.item.date.deleted \(text)")
        case (.dateDeleted, true): return loc("a11y.item.date.deleted.relative \(text)")
        case (.date, false): return loc("a11y.item.date.dated \(text)")
        case (.date, true): return loc("a11y.item.date.dated.relative \(text)")
        case (_, false): return loc("a11y.item.date.modified \(text)")
        case (_, true): return loc("a11y.item.date.modified.relative \(text)")
        }
    }

    /// The spoken cloud status in D-13 wording ("online only", "syncing, 45 percent").
    public func spokenCloudStatus(_ status: CloudItemStatus, locale: Locale) -> String {
        switch status {
        case .cloudOnly: return loc("a11y.item.cloud.cloudOnly")
        case .downloaded: return loc("a11y.item.cloud.available")
        case .pinned: return loc("a11y.item.cloud.pinned")
        case .downloading(let progress), .uploading(let progress):
            guard let progress else { return loc("a11y.item.cloud.syncing") }
            let percent = Int((min(max(progress, 0), 1) * 100).rounded())
            return FormattingLocalization.loc("a11y.item.cloud.syncingPercent \(percent)", locale: locale)
        // The spoken status keeps the Availability wording ("Sync pending"), like the badge's
        // accessibility text; only the badge's tooltip uses Finder's "Waiting to Upload" (DEV-062).
        case .waitingToUpload: return loc("a11y.item.cloud.syncing")
        case .error: return loc("a11y.item.cloud.error")
        case .paused: return loc("a11y.item.cloud.paused")
        case .excluded: return loc("a11y.item.cloud.excluded")
        }
    }
}

// MARK: - Language of spoken names (A11Y-G019)

public extension FileItem {
    /// Whether the displayed name is a localized system name (`URLResourceValues.localizedName`:
    /// "Schreibtisch" for `Desktop`, "Programme" for `Applications`) rather than the file name. The
    /// display codec (`:` shown as `/`, NAV-G001) does not count as localization.
    var hasLocalizedSystemName: Bool { displayName != FileNameCodec.display(name) }
}

public extension ItemSpeechFormatter {
    /// The language VoiceOver speaks the displayed name of `item` in (A11Y-G019): the UI language
    /// for localized system names, `nil` for file names, which keep the voice's own language.
    /// The UI packages put it on the name as the accessibility language attribute
    /// (`NSAttributedString.Key.accessibilityLanguage`).
    ///
    /// - Parameter uiLanguage: the language of the localized names; by default the forced
    ///   language (``LocalizationOverride``), else the app's preferred localization.
    static func nameLanguage(of item: FileItem, uiLanguage: String? = nil) -> String? {
        guard item.hasLocalizedSystemName else { return nil }
        if let uiLanguage { return uiLanguage }
        return LocalizationOverride.effectiveLanguage ?? Bundle.main.preferredLocalizations.first ?? "en"
    }
}
