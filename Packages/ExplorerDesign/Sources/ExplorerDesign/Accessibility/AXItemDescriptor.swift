import Accessibility
import AppKit
import ExplorerCore
import Foundation

/// The accessibility description of one file item, shared by every surface that shows items —
/// Details, the icon layouts, Home, Gallery, This Mac, search results, the Trash, navigation-pane
/// rows, File Conflicts rows, the Properties header and the preview-pane title — so the wording
/// is identical everywhere (A11Y-G001, A11Y-G003, A11Y-G061).
///
/// - **Label** (Core's `ItemSpeechFormatter`, A11Y-G002): name, states (cut, hidden, locked,
///   alias, symbolic link, original missing, package, then the badge states the icon adds:
///   quarantine, cloud status, sharing, Git, compression, encryption), then by
///   `accessibility.itemDescriptions` the kind (Standard) or kind, size, date, tags and cloud
///   status (Full). In the Details Name cell the other columns are their own cells: states
///   always, the kind only while the Type column is hidden, whatever the setting.
/// - **Custom content**: the properties not in the label (VO-⌘-/ "More content"), a sync error
///   with high importance. If VoiceOver does not read AppKit custom content on the running
///   system, ``usesHelpFallbackForCustomContent`` moves them into the help text (one flag).
/// - **Input labels** (Voice Control, A11Y-G061): display name, name without and with extension,
///   and a speakable variant for names with "_", punctuation or digits ("IMG_4211.HEIC" → "IMG 4211").
/// - **Identifier**: `fileList.item.<fileID>` (never localized).
public struct AXItemDescriptor: Hashable, Sendable {
    /// Where the item is shown.
    public enum Surface: Hashable, Sendable {
        /// The Name cell of a Details row; the other columns are cells of their own.
        case detailsNameCell(typeColumnVisible: Bool)
        /// Every other surface (icon layouts, Home, Gallery, tree rows, dialogs).
        case standalone
    }

    /// One custom-content entry.
    public struct CustomContentEntry: Hashable, Sendable {
        /// The localized property title ("Size").
        public var label: String
        /// The spoken value.
        public var value: String
        /// Read without asking (a sync error).
        public var isHighImportance: Bool
    }

    /// Moves custom content into the help text (the fallback of A11Y-G003 when VoiceOver on the
    /// running macOS does not read AXCustomContent from AppKit elements). Off: custom content.
    public static var usesHelpFallbackForCustomContent = false

    /// The VoiceOver label.
    public let label: String
    /// The action hint ("Press Return to open. Press Space for Quick Look.").
    public let help: String
    /// The Voice Control input labels.
    public let inputLabels: [String]
    /// The `accessibilityIdentifier`.
    public let identifier: String
    /// The properties that are not part of the label.
    public let customContent: [CustomContentEntry]
    /// The language VoiceOver speaks the label in (A11Y-G019): the UI language when the item's
    /// displayed name is a localized system name ("Schreibtisch"), `nil` for file names.
    public let language: String?

    /// Describes `item`.
    ///
    /// - Parameters:
    ///   - item: the item as the view renders it.
    ///   - speech: Core's formatting context (cut state, broken link, extensions, units, locale …).
    ///   - verbosity: `accessibility.itemDescriptions`.
    ///   - surface: the Details Name cell or any other surface.
    ///   - returnKeyRenames: `keyboard.returnKeyRenames` (the action hint).
    ///   - badgeStates: the spoken states the icon's badges add (``ItemBadgePlan/additionalAccessibilityStates``
    ///     plus ``ItemStyle/accessibilityStates``), in order.
    ///   - fileID: the file identity for the identifier (inode + volume UUID); the item ID's
    ///     stable hash when `nil`.
    public init(
        item: FileItem, speech: ItemSpeechFormatter.Context = ItemSpeechFormatter.Context(), verbosity: ItemSpeechFormatter.Verbosity = .standard,
        surface: Surface = .standalone, returnKeyRenames: Bool = false, badgeStates: [String] = [], fileID: String? = nil
    ) {
        let formatter = ItemSpeechFormatter()
        let parts: ItemSpeechFormatter.Parts
        switch surface {
        case .detailsNameCell(let typeColumnVisible):
            parts = typeColumnVisible ? [.name, .states] : [.name, .states, .kind]
        case .standalone:
            parts = verbosity.parts
        }
        var pieces = [formatter.label(for: item, parts: parts.intersection([.name, .states]), context: speech)]
        var seenStates = Set<String>()
        pieces.append(contentsOf: badgeStates.filter { !$0.isEmpty && seenStates.insert($0).inserted })
        let rest = parts.subtracting([.name, .states])
        if !rest.isEmpty {
            let tail = formatter.label(for: item, parts: rest, context: speech)
            if !tail.isEmpty { pieces.append(tail) }
        }
        label = pieces.filter { !$0.isEmpty }.joined(separator: ", ")

        var content: [CustomContentEntry] = []
        let omitted = ItemSpeechFormatter.Parts([.kind, .size, .date, .tags, .cloudStatus]).subtracting(parts)
        if omitted.contains(.kind), !item.typeDescription.isEmpty {
            content.append(CustomContentEntry(label: Self.title(of: .type), value: item.typeDescription, isHighImportance: false))
        }
        if omitted.contains(.size), let size = formatter.spokenSize(for: item, context: speech) {
            content.append(CustomContentEntry(label: Self.title(of: .size), value: size, isHighImportance: false))
        }
        if omitted.contains(.date), case .date(let date) = item.propertyValue(for: speech.dateKey) {
            let text = speech.dateFormat.spokenString(from: date, locale: speech.locale, timeZone: speech.timeZone, now: speech.now ?? Date())
            content.append(CustomContentEntry(label: Self.title(of: speech.dateKey), value: text, isHighImportance: false))
        }
        if omitted.contains(.tags), !item.tags.isEmpty {
            content.append(CustomContentEntry(label: Self.title(of: .tags), value: item.tags.map(\.name).joined(separator: ", "), isHighImportance: false))
        }
        if let status = item.cloudStatus {
            let isError: Bool = if case .error = status { true } else { false }
            if omitted.contains(.cloudStatus) || isError {
                content.append(CustomContentEntry(label: Self.title(of: .cloudStatus), value: formatter.spokenCloudStatus(status, locale: speech.locale),
                                                  isHighImportance: isError))
            }
        }
        customContent = content

        let hint = formatter.help(returnKeyRenames: returnKeyRenames)
        if Self.usesHelpFallbackForCustomContent, !content.isEmpty {
            help = ([hint] + content.map { "\($0.label): \($0.value)" }).joined(separator: " ")
        } else {
            help = hint
        }
        inputLabels = Self.inputLabels(for: item, nameFormatter: speech.nameFormatter)
        identifier = AccessibilityIdentifier.fileListItem(fileID ?? AccessibilityIdentifier.stableHash(item.id.rawValue))
        language = ItemSpeechFormatter.nameLanguage(of: item)
    }

    private static func title(of key: PropertyKey) -> String {
        PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue
    }

    // MARK: Voice Control names (A11Y-G061)

    /// The deduplicated input labels of an item: display name, name without extension, name
    /// with extension, speakable variant.
    public static func inputLabels(for item: FileItem, nameFormatter: DisplayNameFormatter = DisplayNameFormatter()) -> [String] {
        let displayed = nameFormatter.displayName(for: item)
        let full = nameFormatter.fullDisplayName(for: item)
        let withoutExtension: String
        if item.isFolderLike {
            withoutExtension = full
        } else {
            let base = (full as NSString).deletingPathExtension
            withoutExtension = base.isEmpty ? full : base
        }
        var labels = [displayed, withoutExtension, full]
        if let speakable = speakableVariant(of: full, isFolder: item.isFolderLike) { labels.append(speakable) }
        var seen = Set<String>()
        return labels.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// A speakable variant of a name with underscores, punctuation or digits: the extension is
    /// dropped, punctuation becomes spaces and letters and digits are separated
    /// ("IMG_4211.HEIC" → "IMG 4211", "Report2026-final" → "Report 2026 final"); `nil` when the
    /// name needs none.
    public static func speakableVariant(of name: String, isFolder: Bool = false) -> String? {
        var base = name
        if !isFolder {
            let stripped = (name as NSString).deletingPathExtension
            if !stripped.isEmpty { base = stripped }
        }
        var result = ""
        var previous: Character?
        for character in base {
            let isSeparator = character == "_" || (character.isPunctuation && character != "'") || character.isSymbol
            if isSeparator {
                if result.last != " " { result.append(" ") }
                previous = nil
                continue
            }
            if let previous, previous.isLetter != character.isLetter, previous.isNumber != character.isNumber,
               previous.isLetter || previous.isNumber, character.isLetter || character.isNumber, result.last != " " {
                result.append(" ")
            }
            result.append(character)
            previous = character
        }
        let collapsed = result.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !collapsed.isEmpty, collapsed != base, collapsed != name else { return nil }
        return collapsed
    }

    // MARK: Applying

    /// The custom content objects for `AXCustomContentProvider` elements.
    @MainActor
    public func makeCustomContent() -> [AXCustomContent] {
        customContent.map { entry in
            let content = AXCustomContent(label: entry.label, value: entry.value)
            content.importance = entry.isHighImportance ? .high : .default
            return content
        }
    }

    /// Applies label, help, input labels, identifier and (unless the fallback is active) custom
    /// content to an accessibility element.
    @MainActor
    public func apply(to element: NSAccessibilityElement) {
        element.setAccessibilityLabel(label)
        element.setAccessibilityHelp(help)
        element.setAccessibilityUserInputLabels(inputLabels)
        element.setAccessibilityIdentifier(identifier)
        if let virtual = element as? VirtualAccessibilityElement { virtual.accessibilityLanguageCode = language }
        guard !Self.usesHelpFallbackForCustomContent else { return }
        if let item = element as? AccessibleItemElement {
            item.accessibilityCustomContentBlock = Self.customContentBlock(customContent)
        } else if let provider = element as? any AXCustomContentProvider {
            provider.accessibilityCustomContent = makeCustomContent()
        }
    }

    /// Applies the description to a view (cell views of NSOutlineView / NSCollectionView items).
    @MainActor
    public func apply(to view: NSView) {
        view.setAccessibilityLabel(label)
        view.setAccessibilityHelp(help)
        view.setAccessibilityUserInputLabels(inputLabels)
        view.setAccessibilityIdentifier(identifier)
        if let languageView = view as? any AccessibilityLanguageProviding { languageView.accessibilityLanguageCode = language }
        if let provider = view as? any AXCustomContentProvider, !Self.usesHelpFallbackForCustomContent {
            provider.accessibilityCustomContent = makeCustomContent()
        }
    }

    /// The lazily evaluated custom content (built when VoiceOver asks for "More content").
    nonisolated static func customContentBlock(_ entries: [CustomContentEntry]) -> AXCustomContentReturnBlock {
        {
            entries.map { entry in
                let content = AXCustomContent(label: entry.label, value: entry.value)
                content.importance = entry.isHighImportance ? .high : .default
                return content
            }
        }
    }
}

/// A virtual item element that offers custom content (the "More content" rotor, A11Y-G003).
nonisolated public final class AccessibleItemElement: VirtualAccessibilityElement, AXCustomContentProvider, @unchecked Sendable {
    /// The custom content (set by ``AXItemDescriptor/apply(to:)-(NSAccessibilityElement)``).
    public var accessibilityCustomContent: [AXCustomContent]! = []
    /// The lazily built custom content.
    public var accessibilityCustomContentBlock: AXCustomContentReturnBlock?
}
