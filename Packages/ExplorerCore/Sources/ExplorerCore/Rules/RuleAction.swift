import Foundation

/// One thing a rule does with an item (RULE-005). The actions of a rule run in order, each on
/// what the previous one left: after a move, the next action works on the moved item.
///
/// Like ``RuleCondition``, an action keeps every value while its kind is switched in the editor
/// and stores only what the kind uses.
public struct RuleAction: Hashable, Sendable, Identifiable {
    /// The kinds, in menu order.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        case move, copy, sortIntoSubfolder, rename, addTags, removeTags, compress, extract, createAlias, openWith, freeUpSpace, moveToTrash, notify
        case runShortcut, runShellScript, runAppleScript

        /// The words of the sentence: "move it to", "add the tag" …
        public var title: String {
            switch self {
            case .move: loc("rules.action.move")
            case .copy: loc("rules.action.copy")
            case .sortIntoSubfolder: loc("rules.action.sortIntoSubfolder")
            case .rename: loc("rules.action.rename")
            case .addTags: loc("rules.action.addTags")
            case .removeTags: loc("rules.action.removeTags")
            case .compress: loc("rules.action.compress")
            case .extract: loc("rules.action.extract")
            case .createAlias: loc("rules.action.createAlias")
            case .openWith: loc("rules.action.openWith")
            case .freeUpSpace: loc("rules.action.freeUpSpace")
            case .moveToTrash: loc("rules.action.moveToTrash")
            case .notify: loc("rules.action.notify")
            case .runShortcut: loc("rules.action.runShortcut")
            case .runShellScript: loc("rules.action.runShellScript")
            case .runAppleScript: loc("rules.action.runAppleScript")
            }
        }

        /// The SF Symbol of the menu item.
        public var symbolName: String {
            switch self {
            case .move: "folder"
            case .copy: "doc.on.doc"
            case .sortIntoSubfolder: "list.bullet.indent"
            case .rename: "pencil"
            case .addTags: "tag"
            case .removeTags: "tag.slash"
            case .compress: "archivebox"
            case .extract: "shippingbox"
            case .createAlias: "arrowshape.turn.up.right"
            case .openWith: "arrow.up.forward.app"
            case .freeUpSpace: "icloud.slash"
            case .moveToTrash: "trash"
            case .notify: "bell"
            case .runShortcut: "square.2.layers.3d"
            case .runShellScript: "terminal"
            case .runAppleScript: "applescript"
            }
        }

        /// The groups of the action menu.
        public static let menuGroups: [[Kind]] = [
            [.move, .copy, .sortIntoSubfolder, .rename], [.addTags, .removeTags], [.compress, .extract, .createAlias],
            [.openWith, .notify], [.freeUpSpace, .moveToTrash], [.runShortcut, .runShellScript, .runAppleScript],
        ]

        /// Whether the action runs something the user wrote or chose outside MacExplorer.
        public var runsCode: Bool { self == .runShortcut || self == .runShellScript || self == .runAppleScript }
    }

    /// How Rename changes a name; every way but the pattern is a rule of ``RenamePlan``.
    public enum RenameStyle: String, Hashable, Codable, Sendable, CaseIterable {
        /// A pattern with placeholders.
        case pattern
        /// Replace text.
        case replaceText
        /// Text before the name.
        case addBefore
        /// Text after the name.
        case addAfter
        /// Lower case.
        case lowercase
        /// Upper case.
        case uppercase

        /// "to a pattern", "by replacing text" …
        public var title: String {
            switch self {
            case .pattern: loc("rules.rename.pattern")
            case .replaceText: loc("rules.rename.replaceText")
            case .addBefore: loc("rules.rename.addBefore")
            case .addAfter: loc("rules.rename.addAfter")
            case .lowercase: loc("rules.rename.lowercase")
            case .uppercase: loc("rules.rename.uppercase")
            }
        }
    }

    /// The identity.
    public var id: UUID
    /// What the action does.
    public var kind: Kind
    /// The target folder of move, copy, alias, compress and extract (a POSIX path). Empty: for
    /// sorting, compressing and extracting the folder of the item.
    public var folderPath: String
    /// The subfolder pattern of sorting ("{year}/{month}").
    public var subfolder: RulePattern
    /// How Rename changes the name.
    public var renameStyle: RenameStyle
    /// The name pattern of Rename ("{date} {name}").
    public var namePattern: RulePattern
    /// The text Replace Text looks for, or the text added before or after.
    public var text: String
    /// The replacement of Replace Text.
    public var replacement: String
    /// The tags to add or remove.
    public var tags: [FinderTag]
    /// The app of Open With (a POSIX path).
    public var applicationPath: String
    /// The message of the notification, with placeholders.
    public var message: RulePattern
    /// The name of the shortcut.
    public var shortcutName: String
    /// The shell script or AppleScript.
    public var script: String
    /// An action of a newer version as it was read.
    var unsupported: SettingValue?

    /// An action.
    public init(
        id: UUID = UUID(), _ kind: Kind = .move, folderPath: String = "", subfolder: RulePattern = .yearAndMonth, renameStyle: RenameStyle = .pattern,
        namePattern: RulePattern = .dateAndName, text: String = "", replacement: String = "", tags: [FinderTag] = [], applicationPath: String = "",
        message: RulePattern = RulePattern("{name}.{extension}"), shortcutName: String = "", script: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.folderPath = folderPath
        self.subfolder = subfolder
        self.renameStyle = renameStyle
        self.namePattern = namePattern
        self.text = text
        self.replacement = replacement
        self.tags = tags
        self.applicationPath = applicationPath
        self.message = message
        self.shortcutName = shortcutName
        self.script = script
    }

    /// Whether the action comes from a newer version.
    public var isUnsupported: Bool { unsupported != nil }

    /// Whether something is still missing (a folder, a tag, a script …).
    public var isIncomplete: Bool {
        func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch kind {
        case .move, .copy, .createAlias: return folderPath.isEmpty
        case .sortIntoSubfolder: return isBlank(subfolder.text)
        case .rename:
            switch renameStyle {
            case .pattern: return isBlank(namePattern.text)
            case .replaceText, .addBefore, .addAfter: return text.isEmpty
            case .lowercase, .uppercase: return false
            }
        case .addTags, .removeTags: return tags.isEmpty
        case .openWith: return applicationPath.isEmpty
        case .notify: return isBlank(message.text)
        case .runShortcut: return isBlank(shortcutName)
        case .runShellScript, .runAppleScript: return isBlank(script)
        case .compress, .extract, .freeUpSpace, .moveToTrash: return false
        }
    }
}

extension RuleAction: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        let kind = try? c.decode(Kind.self, forKey: RuleCodingKey("kind"))
        let style = try? c.decodeIfPresent(RenameStyle.self, forKey: RuleCodingKey("renameStyle"))
        self.init(
            id: c.value("id", default: UUID()), kind ?? .notify, folderPath: c.value("folder", default: ""),
            renameStyle: (style ?? nil) ?? .pattern, text: c.value("text", default: ""),
            replacement: c.value("replacement", default: ""), tags: c.value("tags", default: []), applicationPath: c.value("application", default: ""),
            shortcutName: c.value("shortcut", default: ""), script: c.value("script", default: "")
        )
        // A missing value of this action stays empty; the values of other actions start with the
        // usual suggestions, for when the user picks another action.
        subfolder = RulePattern(c.value("subfolder", default: kind == .sortIntoSubfolder ? "" : subfolder.text))
        namePattern = RulePattern(c.value("namePattern", default: kind == .rename && renameStyle == .pattern ? "" : namePattern.text))
        message = RulePattern(c.value("message", default: kind == .notify ? "" : message.text))
        if kind == nil || (kind == .rename && (style ?? nil) == nil) { unsupported = try SettingValue(from: decoder) }
    }

    public func encode(to encoder: any Encoder) throws {
        if let unsupported {
            try unsupported.encode(to: encoder)
            return
        }
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(kind, forKey: RuleCodingKey("kind"))
        switch kind {
        case .move, .copy, .createAlias: try c.encode(folderPath, forKey: RuleCodingKey("folder"))
        case .compress, .extract:
            if !folderPath.isEmpty { try c.encode(folderPath, forKey: RuleCodingKey("folder")) }
        case .sortIntoSubfolder:
            if !folderPath.isEmpty { try c.encode(folderPath, forKey: RuleCodingKey("folder")) }
            try c.encode(subfolder.text, forKey: RuleCodingKey("subfolder"))
        case .rename:
            try c.encode(renameStyle, forKey: RuleCodingKey("renameStyle"))
            switch renameStyle {
            case .pattern: try c.encode(namePattern.text, forKey: RuleCodingKey("namePattern"))
            case .replaceText:
                try c.encode(text, forKey: RuleCodingKey("text"))
                try c.encode(replacement, forKey: RuleCodingKey("replacement"))
            case .addBefore, .addAfter: try c.encode(text, forKey: RuleCodingKey("text"))
            case .lowercase, .uppercase: break
            }
        case .addTags, .removeTags: try c.encode(tags, forKey: RuleCodingKey("tags"))
        case .openWith: try c.encode(applicationPath, forKey: RuleCodingKey("application"))
        case .notify: try c.encode(message.text, forKey: RuleCodingKey("message"))
        case .runShortcut: try c.encode(shortcutName, forKey: RuleCodingKey("shortcut"))
        case .runShellScript, .runAppleScript: try c.encode(script, forKey: RuleCodingKey("script"))
        case .freeUpSpace, .moveToTrash: break
        }
    }
}
