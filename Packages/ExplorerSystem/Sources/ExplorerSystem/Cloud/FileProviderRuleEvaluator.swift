import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The operations File Provider rules can react to (MAC-G045).
public enum FileProviderAction: String, Sendable, Hashable, CaseIterable {
    /// A move within the domain.
    case move = "Move"
    /// A move out of the domain.
    case moveOut = "MoveOut"
    /// A move into the domain.
    case moveIn = "MoveIn"
    case copy = "Copy"
    case copyIn = "CopyIn"
    case create = "Create"
    case rename = "Rename"
    case trash = "Trash"
    case delete = "Delete"
}

/// One item of an operation as the rules see it.
public struct FileProviderItemInfo: Sendable, Hashable {
    /// The file name (`sourceItem.filename`).
    public var filename: String
    /// The type identifier ("com.adobe.pdf").
    public var contentType: String
    /// Whether the item is a folder (`sourceItem.isFolder`).
    public var isFolder: Bool

    public init(filename: String, contentType: String, isFolder: Bool) {
        self.filename = filename
        self.contentType = contentType
        self.isFolder = isFolder
    }

    /// The info of a URL (type from the file name, no I/O).
    public init(url: URL, isFolder: Bool) {
        let type = isFolder ? UTType.folder : (UTType(filenameExtension: url.pathExtension) ?? .data)
        self.init(filename: url.lastPathComponent, contentType: type.identifier, isFolder: isFolder)
    }
}

/// The operation a rule is evaluated for.
public struct FileProviderInteractionContext: Sendable, Hashable {
    /// The operation.
    public var action: FileProviderAction
    /// The items the operation acts on (rules are evaluated per item).
    public var sourceItems: [FileProviderItemInfo]
    /// The destination folder of moves and copies.
    public var destinationItem: FileProviderItemInfo?

    public init(action: FileProviderAction, sourceItems: [FileProviderItemInfo], destinationItem: FileProviderItemInfo? = nil) {
        self.action = action
        self.sourceItems = sourceItems
        self.destinationItem = destinationItem
    }
}

/// A declared user-interaction rule of a File Provider extension, with its nested
/// `SubInteractions` (the first matching sub-rule with an alert wins).
public struct FileProviderInteractionRule: Sendable, Hashable {
    /// The `ActivationRule` text.
    public var activationRule: String
    /// The parsed predicate; `nil` when the rule cannot be evaluated.
    public var predicate: ProviderPredicate?
    /// The rule references `userInfo`, `inheritedUserInfo` or `domainUserInfo` (skipped).
    public var usesUserInfo: Bool
    /// The alert of the rule, if it has one.
    public var alert: AlertTemplate?
    /// Nested rules evaluated when this rule matches.
    public var subInteractions: [FileProviderInteractionRule]

    /// A localizable text: a string-table key, or `NSStringFormat` with `NSStringFormatValues`
    /// (key paths such as `sourceItem.filename`).
    public struct Text: Sendable, Hashable {
        /// The string-table key or format key.
        public var key: String
        /// The key paths whose values fill the format's placeholders.
        public var formatValues: [String]
    }

    /// The alert declared by a rule.
    public struct AlertTemplate: Sendable, Hashable {
        /// The alert title.
        public var title: Text?
        /// The alert's informative text.
        public var message: Text?
        /// Whether the operation may continue (`RecoveryOptions ▸ Continue`, default true when
        /// a Continue label is declared).
        public var allowsContinue: Bool
        /// Continue is destructive (`RecoveryOptions ▸ Destructive`).
        public var isDestructive: Bool
        /// The string key of the Continue button.
        public var continueKey: String?
        /// The string key of the Cancel button.
        public var cancelKey: String?
    }

    /// Whether the rule itself can be evaluated.
    public var isEvaluable: Bool { predicate != nil && !usesUserInfo }
}

/// The alert of a matching rule, in the provider's own words (MAC-G045).
public struct FileProviderAlert: Sendable, Hashable {
    /// The provider's title in its localization.
    public var title: String
    /// The provider's informative text.
    public var message: String?
    /// The buttons that continue the operation ([Continue] …); empty = the action is blocked.
    public var continueButtons: [String]
    /// [Cancel] when there are recovery options; [OK] when blocked.
    public var dismissButton: String
    /// The continue button is destructive (red).
    public var isDestructive: Bool

    /// Whether the operation is blocked (no recovery option: a single OK).
    public var blocksAction: Bool { continueButtons.isEmpty }
}

/// A File Provider extension on the Mac.
public struct FileProviderExtension: Sendable, Hashable {
    /// The `.appex` bundle.
    public var bundleURL: URL
    /// The name of the app that contains it ("OneDrive", "Google Drive").
    public var appName: String?
    /// The declared rules (`NSFileProviderUserInteractions`).
    public var rules: [FileProviderInteractionRule]

    public init(bundleURL: URL, appName: String?, rules: [FileProviderInteractionRule]) {
        self.bundleURL = bundleURL
        self.appName = appName
        self.rules = rules
    }
}

/// Evaluates the declared user-interaction rules of third-party File Provider domains before an
/// operation (MAC-G045): `NSExtension ▸ NSFileProviderUserInteractions` of each extension's
/// Info.plist. A matching rule with recovery options shows the provider's alert (Cancel aborts);
/// one without recovery options blocks with a single OK. Rules that cannot be evaluated are
/// skipped. Items map to an extension by the CloudStorage folder prefix and the app name.
public actor FileProviderRuleEvaluator {
    static let pluginkit = URL(fileURLWithPath: "/usr/bin/pluginkit")

    private let runner: (any ProcessRunning)?
    private let extensionOverride: [FileProviderExtension]?
    private var cached: [FileProviderExtension]?
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.fileproviderrules")

    /// - Parameters:
    ///   - runner: Runs `pluginkit -m -p com.apple.fileprovider-nonui -v` to find extensions.
    ///   - extensions: Fixed extensions (tests); when given, `pluginkit` is not run.
    public init(runner: (any ProcessRunning)?, extensions: [FileProviderExtension]? = nil) {
        self.runner = runner
        self.extensionOverride = extensions
    }

    /// The installed File Provider extensions with their rules.
    public func extensions() async -> [FileProviderExtension] {
        if let extensionOverride { return extensionOverride }
        if let cached { return cached }
        guard let runner else { return [] }
        let request = ProcessRequest(executable: Self.pluginkit, arguments: ["-m", "-p", "com.apple.fileprovider-nonui", "-v"],
                                     timeout: .seconds(15))
        let output = (try? await runner.run(request))?.standardOutputText ?? ""
        let bundles = Self.parsePluginKitOutput(output)
        let found = await queue.perform { bundles.map(Self.extensionInfo(bundleURL:)) }
        cached = found
        return found
    }

    /// Reads the rules of an extension bundle (its `Contents/Info.plist`).
    public static func extensionInfo(bundleURL url: URL) -> FileProviderExtension {
        let plist = (try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
        return FileProviderExtension(bundleURL: url, appName: appName(of: url), rules: parseRules(infoPlist: plist))
    }

    /// Forgets the cached extension list (after apps were installed or removed).
    public func invalidateCache() {
        cached = nil
    }

    /// The extension of a provider: the app whose name matches the CloudStorage folder prefix
    /// ("OneDrive-Personal" → OneDrive.app, "GoogleDrive-…" → Google Drive.app).
    public func extensionFor(_ provider: CloudProvider) async -> FileProviderExtension? {
        guard provider.kind != .iCloudDrive else { return nil }
        let prefix = Self.normalized(provider.id.split(separator: "-", maxSplits: 1).first.map(String.init) ?? provider.id)
        return await extensions().first { ext in ext.appName.map(Self.normalized) == prefix }
    }

    /// The alert for an operation on items of `provider`, `nil` when no rule matches.
    public func alert(for context: FileProviderInteractionContext, provider: CloudProvider, language: String? = nil) async -> FileProviderAlert? {
        guard let ext = await extensionFor(provider), let template = Self.matchingAlert(in: ext.rules, context: context) else { return nil }
        let effectiveLanguage = language ?? LocalizationOverride.effectiveLanguage
        return await queue.perform {
            Self.alert(for: template, bundleURL: ext.bundleURL, context: context, language: effectiveLanguage)
        }
    }

    // MARK: Pure parts

    /// The `.appex` paths of `pluginkit -m -v` output (the last tab-separated field).
    static func parsePluginKitOutput(_ output: String) -> [URL] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            guard let field = line.split(separator: "\t").last?.trimmingCharacters(in: .whitespaces), field.hasSuffix(".appex") else {
                return nil
            }
            return URL(fileURLWithPath: field, isDirectory: true)
        }
    }

    /// The containing app's name of an extension path.
    static func appName(of bundleURL: URL) -> String? {
        bundleURL.pathComponents.first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }

    static func normalized(_ name: String) -> String {
        name.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }

    /// Parses `NSExtension ▸ NSFileProviderUserInteractions`.
    public static func parseRules(infoPlist: [String: Any]) -> [FileProviderInteractionRule] {
        guard let ext = infoPlist["NSExtension"] as? [String: Any],
              let entries = ext["NSFileProviderUserInteractions"] as? [[String: Any]] else { return [] }
        return parseRules(entries)
    }

    static func parseRules(_ entries: [[String: Any]]) -> [FileProviderInteractionRule] {
        entries.compactMap { entry in
            guard let rule = (entry["ActivationRule"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            let lower = rule.lowercased()
            return FileProviderInteractionRule(
                activationRule: rule, predicate: ProviderPredicate.parse(rule), usesUserInfo: lower.contains("userinfo"),
                alert: (entry["Alert"] as? [String: Any]).map(parseAlert),
                subInteractions: parseRules(entry["SubInteractions"] as? [[String: Any]] ?? [])
            )
        }
    }

    static func parseAlert(_ alert: [String: Any]) -> FileProviderInteractionRule.AlertTemplate {
        func text(_ value: Any?) -> FileProviderInteractionRule.Text? {
            if let key = value as? String { return .init(key: key, formatValues: []) }
            if let dictionary = value as? [String: Any], let key = dictionary["NSStringFormat"] as? String {
                return .init(key: key, formatValues: dictionary["NSStringFormatValues"] as? [String] ?? [])
            }
            return nil
        }
        func bool(_ value: Any?) -> Bool? { (value as? Bool) ?? (value as? NSNumber)?.boolValue }
        let labels = alert["LocalizedRecoveryOptions"] as? [String: Any] ?? [:]
        let options = alert["RecoveryOptions"] as? [String: Any] ?? [:]
        let continueKey = labels["Continue"] as? String
        let allowsContinue = bool(options["Continue"]) ?? (continueKey != nil || bool(options["Destructive"]) == true)
        return .init(title: text(alert["LocalizedTitle"]), message: text(alert["LocalizedSubTitle"]), allowsContinue: allowsContinue,
                     isDestructive: bool(options["Destructive"]) ?? false, continueKey: continueKey, cancelKey: labels["Cancel"] as? String)
    }

    /// The key paths a rule may use.
    static let knownKeyPaths: Set<String> = [
        "action", "sourceItemsCount", "sourceItem.filename", "sourceItem.contentType", "sourceItem.contentType.identifier",
        "sourceItem.isFolder", "destinationItem.filename", "destinationItem.contentType", "destinationItem.contentType.identifier",
        "destinationItem.isFolder",
    ]

    /// The values of the known key paths for one source item.
    static func values(_ context: FileProviderInteractionContext, item: FileProviderItemInfo?) -> [String: ProviderPredicate.Value] {
        var values: [String: ProviderPredicate.Value] = [
            "action": .string(context.action.rawValue), "sourceItemsCount": .number(Double(context.sourceItems.count)),
        ]
        if let item {
            values["sourceItem.filename"] = .string(item.filename)
            values["sourceItem.contentType"] = .string(item.contentType)
            values["sourceItem.contentType.identifier"] = .string(item.contentType)
            values["sourceItem.isFolder"] = .bool(item.isFolder)
        }
        if let destination = context.destinationItem {
            values["destinationItem.filename"] = .string(destination.filename)
            values["destinationItem.contentType"] = .string(destination.contentType)
            values["destinationItem.contentType.identifier"] = .string(destination.contentType)
            values["destinationItem.isFolder"] = .bool(destination.isFolder)
        }
        return values
    }

    /// Whether a single rule's own predicate matches (`nil`: it cannot be evaluated).
    static func evaluate(_ rule: FileProviderInteractionRule, _ values: [String: ProviderPredicate.Value]) -> Bool? {
        guard rule.isEvaluable, let predicate = rule.predicate, predicate.keyPaths.isSubset(of: knownKeyPaths) else { return nil }
        return predicate.evaluate(values)
    }

    /// The first alert of a rule tree that matches for one item; rules that cannot be
    /// evaluated are skipped with their sub-rules.
    static func matchingAlert(in rules: [FileProviderInteractionRule], values: [String: ProviderPredicate.Value])
        -> FileProviderInteractionRule.AlertTemplate? {
        for rule in rules {
            guard evaluate(rule, values) == true else { continue }
            if let alert = rule.alert { return alert }
            if let alert = matchingAlert(in: rule.subInteractions, values: values) { return alert }
        }
        return nil
    }

    /// The first matching alert for an operation (evaluated per source item).
    public static func matchingAlert(in rules: [FileProviderInteractionRule], context: FileProviderInteractionContext)
        -> FileProviderInteractionRule.AlertTemplate? {
        let items = context.sourceItems.isEmpty ? [nil] : context.sourceItems.map(Optional.some)
        for item in items {
            if let alert = matchingAlert(in: rules, values: values(context, item: item)) { return alert }
        }
        return nil
    }

    /// Whether any rule of the tree matches (tests, diagnostics).
    public static func matches(_ rule: FileProviderInteractionRule, _ context: FileProviderInteractionContext) -> Bool {
        matchingAlert(in: [rule], context: context) != nil
    }

    /// The alert with strings from the extension's `InfoPlist` table, falling back to
    /// `Localizable` (Google Drive keeps them there).
    static func alert(for template: FileProviderInteractionRule.AlertTemplate, bundleURL: URL, context: FileProviderInteractionContext,
                      language: String?) -> FileProviderAlert {
        let bundle = localizedBundle(Bundle(url: bundleURL), language: language)
        let values = values(context, item: context.sourceItems.first)
        func lookup(_ key: String) -> String {
            guard let bundle else { return key }
            let infoPlist = bundle.localizedString(forKey: key, value: key, table: "InfoPlist")
            if infoPlist != key { return infoPlist }
            return bundle.localizedString(forKey: key, value: key, table: "Localizable")
        }
        func render(_ text: FileProviderInteractionRule.Text?) -> String? {
            guard let text, !text.key.isEmpty else { return nil }
            let format = lookup(text.key)
            let arguments = text.formatValues.map { path -> String in
                switch values[path] {
                case .string(let value)?: return value
                case .number(let value)?: return value == value.rounded() ? String(Int(value)) : String(value)
                case .bool(let value)?: return value ? "YES" : "NO"
                default: return ""
                }
            }
            return arguments.isEmpty ? format : safeFormat(format, arguments)
        }
        let continueButtons = template.allowsContinue ? [template.continueKey.map(lookup) ?? loc("provider.alert.continue")] : []
        let dismiss = template.allowsContinue ? (template.cancelKey.map(lookup) ?? loc("provider.alert.cancel")) : loc("provider.alert.ok")
        return FileProviderAlert(title: render(template.title) ?? loc("provider.alert.defaultTitle"), message: render(template.message),
                                 continueButtons: continueButtons, dismissButton: dismiss, isDestructive: template.isDestructive)
    }

    /// Substitutes `%@`, `%d`, `%ld`, `%lu`, `%lld`, `%i` and positional `%n$…` specifiers with
    /// string arguments without `String(format:)`, which would read mismatched arguments from
    /// third-party formats unsafely.
    static func safeFormat(_ format: String, _ arguments: [String]) -> String {
        var result = ""
        var index = format.startIndex
        var next = 0
        while index < format.endIndex {
            let character = format[index]
            guard character == "%" else {
                result.append(character)
                index = format.index(after: index)
                continue
            }
            var cursor = format.index(after: index)
            guard cursor < format.endIndex else { result.append("%"); break }
            if format[cursor] == "%" {
                result.append("%")
                index = format.index(after: cursor)
                continue
            }
            var position: Int?
            var digits = ""
            var scan = cursor
            while scan < format.endIndex, format[scan].isNumber { digits.append(format[scan]); scan = format.index(after: scan) }
            if !digits.isEmpty, scan < format.endIndex, format[scan] == "$" {
                position = Int(digits).map { $0 - 1 }
                cursor = format.index(after: scan)
            }
            var specifierEnd = cursor
            while specifierEnd < format.endIndex, "lhqzjt".contains(format[specifierEnd]) { specifierEnd = format.index(after: specifierEnd) }
            guard specifierEnd < format.endIndex, "@diuxXs".contains(format[specifierEnd]) else {
                result.append(character)
                index = format.index(after: index)
                continue
            }
            let argumentIndex = position ?? next
            if position == nil { next += 1 }
            result += argumentIndex >= 0 && argumentIndex < arguments.count ? arguments[argumentIndex] : ""
            index = format.index(after: specifierEnd)
        }
        return result
    }

    /// The `.lproj` bundle of the forced language (the provider's localization otherwise).
    private static func localizedBundle(_ bundle: Bundle?, language: String?) -> Bundle? {
        guard let bundle else { return nil }
        let preferred = language ?? LocalizationOverride.effectiveLanguage
        guard let preferred else { return bundle }
        let choice = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: [preferred]).first
        guard let choice, let path = bundle.path(forResource: choice, ofType: "lproj"), let sub = Bundle(path: path) else { return bundle }
        return sub
    }
}
