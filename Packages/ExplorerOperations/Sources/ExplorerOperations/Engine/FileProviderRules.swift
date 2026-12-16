import ExplorerCore
import Foundation

// MARK: - Declared rules of File Provider domains (MAC-G045)

/// The interactions a File Provider extension can declare rules for
/// (`NSFileProviderUserInteractions ▸ ActivationRule`, key path `action`).
public enum FileProviderRuleAction: String, Hashable, Sendable, CaseIterable {
    /// A move within the domain.
    case move = "Move"
    /// A move out of the domain.
    case moveOut = "MoveOut"
    /// A move into the domain.
    case moveIn = "MoveIn"
    /// A copy of items of the domain.
    case copy = "Copy"
    /// A copy into the domain.
    case copyIn = "CopyIn"
    case create = "Create"
    case rename = "Rename"
    case trash = "Trash"
    case delete = "Delete"
}

/// One item of an interaction (`sourceItem` / `destinationItem` of the rules).
public struct FileProviderRuleItem: Hashable, Sendable {
    /// The item (for `sourceItem.filename` the evaluator uses its POSIX name).
    public var url: URL
    public var isFolder: Bool

    public init(url: URL, isFolder: Bool) {
        self.url = url
        self.isFolder = isFolder
    }
}

/// An operation as the rules of one domain see it.
public struct FileProviderRuleInteraction: Hashable, Sendable {
    public var action: FileProviderRuleAction
    /// The items of the operation that the rule is evaluated for.
    public var sourceItems: [FileProviderRuleItem]
    /// The destination folder of moves, copies and new items.
    public var destination: FileProviderRuleItem?

    public init(action: FileProviderRuleAction, sourceItems: [FileProviderRuleItem], destination: FileProviderRuleItem? = nil) {
        self.action = action
        self.sourceItems = sourceItems
        self.destination = destination
    }
}

/// The alert of a matching rule, in the provider's own words and localization.
public struct FileProviderRuleAlert: Hashable, Sendable {
    /// The provider's title.
    public var title: String
    /// The provider's informative text.
    public var message: String?
    /// The provider's button that continues the operation; `nil` when the rule has no recovery
    /// option, which blocks the operation with a single [OK].
    public var continueTitle: String?
    /// [Cancel] (or the provider's label) when the operation can continue, [OK] when blocked.
    public var dismissTitle: String
    /// The continue button is destructive.
    public var isDestructive: Bool

    public init(title: String, message: String? = nil, continueTitle: String?, dismissTitle: String, isDestructive: Bool = false) {
        self.title = title
        self.message = message
        self.continueTitle = continueTitle
        self.dismissTitle = dismissTitle
        self.isDestructive = isDestructive
    }

    /// Whether the rule blocks the operation (no recovery option).
    public var blocksAction: Bool { continueTitle == nil }
}

/// Evaluates the declared user-interaction rules of third-party File Provider domains.
/// The composition root adapts ExplorerSystem's `FileProviderRuleEvaluator` (pluginkit
/// discovery, predicates, the provider's strings); tests inject fixed rules.
public protocol FileProviderRuleEvaluating: Sendable {
    /// The identifier of the third-party File Provider domain that holds `url` (the
    /// `~/Library/CloudStorage/<Provider>-<account>` folder name); `nil` for local items and
    /// iCloud Drive (MacExplorer's own warnings cover it, MAC-G041 … MAC-G044). Pure.
    func domain(containing url: URL) -> String?
    /// The alert the domain's rules declare for an interaction; `nil` when no rule matches or
    /// a rule can't be evaluated (the provider may still reject the operation itself).
    func alert(for interaction: FileProviderRuleInteraction, inDomain domain: String) async -> FileProviderRuleAlert?
}

/// The planner hook of MAC-G045: which rule interactions an operation triggers in which
/// domains, evaluated once per operation before any item changes.
public enum FileProviderRuleCheck {
    /// The operation being checked.
    public enum Operation: Hashable, Sendable {
        /// Moving items into `destination` (Move within a domain, MoveOut of the sources'
        /// domain, MoveIn to the destination's).
        case move(destination: URL)
        /// Copying items into `destination` (Copy of the sources' domain, CopyIn to the
        /// destination's).
        case copy(destination: URL)
        /// Creating the items (`sourceItems`) in `folder`.
        case create(in: URL)
        case rename
        case trash
        case delete
    }

    /// One evaluation: an interaction in a domain.
    public struct Evaluation: Hashable, Sendable {
        public var domain: String
        public var interaction: FileProviderRuleInteraction
    }

    /// The interactions of an operation in evaluation order: the sources' domains first, then
    /// the destination's.
    public static func evaluations(for items: [FileProviderRuleItem], operation: Operation, evaluator: any FileProviderRuleEvaluating) -> [Evaluation] {
        guard !items.isEmpty else { return [] }
        var evaluations: [Evaluation] = []
        /// The items grouped by their domain, in first-seen order.
        func groupedByDomain(_ items: [FileProviderRuleItem]) -> [(domain: String, items: [FileProviderRuleItem])] {
            var order: [String] = []
            var groups: [String: [FileProviderRuleItem]] = [:]
            for item in items {
                guard let domain = evaluator.domain(containing: item.url) else { continue }
                if groups[domain] == nil { order.append(domain) }
                groups[domain, default: []].append(item)
            }
            return order.map { ($0, groups[$0] ?? []) }
        }
        switch operation {
        case .move(let destination), .copy(let destination):
            let isMove = if case .move = operation { true } else { false }
            let destinationDomain = evaluator.domain(containing: destination)
            let destinationItem = FileProviderRuleItem(url: destination, isFolder: true)
            for group in groupedByDomain(items) {
                let action: FileProviderRuleAction = isMove ? (group.domain == destinationDomain ? .move : .moveOut) : .copy
                evaluations.append(Evaluation(domain: group.domain, interaction: FileProviderRuleInteraction(
                    action: action, sourceItems: group.items, destination: destinationItem
                )))
            }
            if let destinationDomain {
                let incoming = items.filter { evaluator.domain(containing: $0.url) != destinationDomain }
                if !incoming.isEmpty {
                    evaluations.append(Evaluation(domain: destinationDomain, interaction: FileProviderRuleInteraction(
                        action: isMove ? .moveIn : .copyIn, sourceItems: incoming, destination: destinationItem
                    )))
                }
            }
        case .create(let folder):
            guard let domain = evaluator.domain(containing: folder) else { return [] }
            evaluations.append(Evaluation(domain: domain, interaction: FileProviderRuleInteraction(
                action: .create, sourceItems: items, destination: FileProviderRuleItem(url: folder, isFolder: true)
            )))
        case .rename, .trash, .delete:
            let action: FileProviderRuleAction = switch operation {
            case .rename: .rename
            case .trash: .trash
            default: .delete
            }
            for group in groupedByDomain(items) {
                evaluations.append(Evaluation(domain: group.domain, interaction: FileProviderRuleInteraction(action: action, sourceItems: group.items)))
            }
        }
        return evaluations
    }

    /// The first alert the operation triggers, `nil` when no rule matches.
    public static func firstAlert(for items: [FileProviderRuleItem], operation: Operation, evaluator: any FileProviderRuleEvaluating) async -> FileProviderRuleAlert? {
        for evaluation in evaluations(for: items, operation: operation, evaluator: evaluator) {
            if let alert = await evaluator.alert(for: evaluation.interaction, inDomain: evaluation.domain) { return alert }
        }
        return nil
    }
}

extension JobRuntime {
    /// Evaluates the declared rules of the domains an operation touches (MAC-G045) and shows
    /// the first matching alert: [Continue] goes on, [Cancel] cancels, and a rule without
    /// recovery options blocks the operation with a single [OK]. Nothing has changed yet when
    /// this throws `CancellationError`.
    func checkProviderRules(_ operation: FileProviderRuleCheck.Operation, items: [FileProviderRuleItem]) throws {
        guard let evaluator = services.providerRules, !items.isEmpty else { return }
        let alert = try waitFor { await FileProviderRuleCheck.firstAlert(for: items, operation: operation, evaluator: evaluator) }
        guard let alert else { return }
        let answer = try ask(OperationQuestion(.providerRule(alert), items: items.map(\.url)))
        guard !alert.blocksAction, answer.choice == .continue else { throw CancellationError() }
    }

    /// ``checkProviderRules(_:items:)`` for URLs; the items are only inspected when an
    /// evaluator is installed.
    func checkProviderRules(_ operation: FileProviderRuleCheck.Operation, urls: [URL]) throws {
        guard services.providerRules != nil, !urls.isEmpty else { return }
        try checkProviderRules(operation, items: providerRuleItems(urls))
    }

    /// The rule items of URLs (folders by `lstat`; packages count as files).
    func providerRuleItems(_ urls: [URL]) -> [FileProviderRuleItem] {
        urls.map { url in
            let info = try? posix.status(path: url.path)
            return FileProviderRuleItem(url: url, isFolder: info?.isDirectory == true && !Self.isPackage(url))
        }
    }

    private static func isPackage(_ url: URL) -> Bool {
        var fresh = url
        defer { fresh.removeAllCachedResourceValues() }
        return (try? fresh.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }
}
