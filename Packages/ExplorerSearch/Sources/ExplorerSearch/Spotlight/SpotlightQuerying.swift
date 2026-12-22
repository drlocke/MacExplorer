import ExplorerCore
import Foundation
import Synchronization

/// A Spotlight attribute value copied out of an `NSMetadataItem` (Sendable).
public enum SpotlightValue: Sendable, Hashable {
    case string(String)
    case strings([String])
    case number(Double)
    case date(Date)

    /// The value from an `NSMetadataItem` attribute (`String`, `[String]`, `NSNumber`, `Date`, `[NSNumber]`).
    init?(_ raw: Any) {
        switch raw {
        case let string as String: self = .string(string)
        case let strings as [String]: self = .strings(strings)
        case let date as Date: self = .date(date)
        case let number as NSNumber: self = .number(number.doubleValue)
        case let numbers as [NSNumber]:
            guard let first = numbers.first else { return nil }
            self = .number(first.doubleValue)
        case let values as [Any]:
            let strings = values.compactMap { $0 as? String }
            guard !strings.isEmpty else { return nil }
            self = .strings(strings)
        default:
            return nil
        }
    }

    var strings: [String] {
        switch self {
        case .string(let string): [string]
        case .strings(let strings): strings
        case .number, .date: []
        }
    }

    var string: String? { strings.first }

    var number: Double? {
        if case .number(let number) = self { return number }
        return nil
    }

    var date: Date? {
        if case .date(let date) = self { return date }
        return nil
    }

    static func format(_ number: Double) -> String {
        number.rounded() == number && abs(number) < 1e15 ? String(Int64(number)) : String(number)
    }
}

/// A Spotlight predicate that can cross concurrency domains; `NSPredicate` is built by the
/// query runner (it is not `Sendable`).
public indirect enum SpotlightPredicate: Sendable, Hashable {
    /// A metadata query string (`NSPredicate(fromMetadataQueryString:)`).
    case queryString(String)
    /// `%K ==[cd] %@` with a literal value (no escaping needed; tag names, SEARCH-G007).
    case equalsIgnoringCaseAndDiacritics(attribute: String, value: String)
    case and([SpotlightPredicate])
    case or([SpotlightPredicate])

    /// The `NSPredicate`, `nil` when a query string does not parse.
    public func makePredicate() -> NSPredicate? {
        switch self {
        case .queryString(let string):
            return NSPredicate(fromMetadataQueryString: string)
        case .equalsIgnoringCaseAndDiacritics(let attribute, let value):
            return NSPredicate(format: "%K ==[cd] %@", attribute, value)
        case .and(let operands):
            let predicates = operands.compactMap { $0.makePredicate() }
            guard predicates.count == operands.count else { return nil }
            return predicates.count == 1 ? predicates[0] : NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        case .or(let operands):
            let predicates = operands.compactMap { $0.makePredicate() }
            guard predicates.count == operands.count else { return nil }
            return predicates.count == 1 ? predicates[0] : NSCompoundPredicate(orPredicateWithSubpredicates: predicates)
        }
    }
}

/// One Spotlight query.
public struct SpotlightQueryRequest: Sendable, Hashable {
    /// The query predicate.
    public var predicate: SpotlightPredicate
    /// The search scopes (folders or the predefined Spotlight scopes).
    public var scopes: [SpotlightScope]
    /// The attributes copied from every result (`kMDItemPath` is always included).
    public var attributes: [String]
    /// Sort the results by this attribute (SRCH-088: `kMDItemLastUsedDate` descending).
    public var sortAttribute: String?
    /// The direction of ``sortAttribute``.
    public var sortAscending: Bool
    /// Deliver at most this many results (suggestions), then stop.
    public var limit: Int?
    /// Keep the query running after gathering and report changes (SRCH-028, SEARCH-G014).
    public var isLive: Bool
    /// Attributes whose value lists (value + count) are reported after gathering (SEARCH-G017).
    public var valueListAttributes: [String]
    /// `notificationBatchingInterval` (0.2 s, SRCH-020).
    public var batchingInterval: Double
    /// How long this query may gather without reporting anything, when that is shorter than the
    /// runner's own bound; `nil` uses the runner's bound.
    public var stallTimeout: Duration?
    /// A stalled query fails instead of counting as gathered, so the caller can answer the
    /// search another way (folder searches crawl, SRCH-099).
    public var failsWhenStalled: Bool

    /// Creates a request; the defaults gather once with the base attributes.
    public init(
        predicate: SpotlightPredicate, scopes: [SpotlightScope], attributes: [String] = SpotlightItemFactory.baseAttributes,
        sortAttribute: String? = nil, sortAscending: Bool = true, limit: Int? = nil, isLive: Bool = false,
        valueListAttributes: [String] = [], batchingInterval: Double = 0.2,
        stallTimeout: Duration? = nil, failsWhenStalled: Bool = false
    ) {
        self.predicate = predicate
        self.scopes = scopes
        self.attributes = attributes
        self.sortAttribute = sortAttribute
        self.sortAscending = sortAscending
        self.limit = limit
        self.isLive = isLive
        self.valueListAttributes = valueListAttributes
        self.batchingInterval = batchingInterval
        self.stallTimeout = stallTimeout
        self.failsWhenStalled = failsWhenStalled
    }
}

/// One result of a Spotlight query.
public struct SpotlightResult: Sendable, Hashable {
    /// The item's file URL.
    public var url: URL
    /// The requested attributes that had a value.
    public var attributes: [String: SpotlightValue]
    /// `NSMetadataQueryResultContentRelevanceAttribute` (content queries), 0–1.
    public var relevance: Double?

    /// Creates a result.
    public init(url: URL, attributes: [String: SpotlightValue] = [:], relevance: Double? = nil) {
        self.url = url
        self.attributes = attributes
        self.relevance = relevance
    }
}

/// A value of an attribute value list with its item count (`NSMetadataQueryAttributeValueTuple`).
public struct SpotlightValueCount: Sendable, Hashable {
    /// The attribute value.
    public var value: String
    /// The number of items with the value.
    public var count: Int

    /// Creates a value count.
    public init(value: String, count: Int) {
        self.value = value
        self.count = count
    }
}

/// The events of a Spotlight query.
public enum SpotlightEvent: Sendable {
    /// Results found while gathering (incremental).
    case results([SpotlightResult])
    /// Gathering finished; the value lists of ``SpotlightQueryRequest/valueListAttributes``.
    case finishedGathering(valueLists: [String: [SpotlightValueCount]])
    /// Changes after gathering (live queries).
    case changes(added: [SpotlightResult], removed: [URL], changed: [SpotlightResult])
}

/// Pauses and resumes the updates of running live queries (hidden background tabs, TABS-G12).
public final class SpotlightQueryControl: Sendable {
    private struct State {
        var isPaused = false
        var handlers: [UUID: @Sendable (Bool) -> Void] = [:]
    }

    private let state = Mutex(State())

    /// Creates a control whose queries are not paused.
    public init() {}

    /// Whether updates are paused.
    public var isPaused: Bool { state.withLock { $0.isPaused } }

    /// `disableUpdates()` on every running query.
    public func pauseUpdates() { set(paused: true) }

    /// `enableUpdates()` on every running query.
    public func resumeUpdates() { set(paused: false) }

    private func set(paused: Bool) {
        let handlers = state.withLock { state -> [@Sendable (Bool) -> Void] in
            state.isPaused = paused
            return Array(state.handlers.values)
        }
        for handler in handlers { handler(paused) }
    }

    /// Registers a query's pause handler; returns the token to unregister it.
    func register(_ handler: @escaping @Sendable (Bool) -> Void) -> UUID {
        let token = UUID()
        let paused = state.withLock { state -> Bool in
            state.handlers[token] = handler
            return state.isPaused
        }
        if paused { handler(true) }
        return token
    }

    func unregister(_ token: UUID) {
        _ = state.withLock { $0.handlers.removeValue(forKey: token) }
    }
}

/// Runs Spotlight queries (production: ``MetadataQueryRunner``; tests inject fakes).
///
/// The stream ends after ``SpotlightEvent/finishedGathering(valueLists:)`` unless the request is
/// live; cancelling the consuming task stops the query.
public protocol SpotlightQuerying: Sendable {
    func run(_ request: SpotlightQueryRequest, control: SpotlightQueryControl?) -> AsyncThrowingStream<SpotlightEvent, any Error>
}
