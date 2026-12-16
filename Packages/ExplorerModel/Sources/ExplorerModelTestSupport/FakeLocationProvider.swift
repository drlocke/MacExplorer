import ExplorerCore
import ExplorerModel
import Foundation

/// A scriptable ``LocationSession`` (test-support API): it records the calls it receives and
/// delivers the events the test sends.
public final class FakeLocationSession: LocationSession {
    /// The location.
    public let location: Location
    /// The configuration it was created with.
    public let configuration: LocationLoadConfiguration
    /// The calls received ("start", "stop", "stopLoading", "reload", "reloadInvalidating").
    public private(set) var calls: [String] = []
    /// The activities set, in order.
    public private(set) var activities: [LocationActivity] = []
    /// Whether the session runs.
    public private(set) var isRunning = false
    private var handler: ((LocationEvent) -> Void)?
    /// Events delivered as soon as the session starts (the provider's scripted listing).
    public var eventsOnStart: [LocationEvent]
    /// Events delivered on reload.
    public var eventsOnReload: [LocationEvent]

    /// A session.
    public init(location: Location, configuration: LocationLoadConfiguration, eventsOnStart: [LocationEvent] = [], eventsOnReload: [LocationEvent] = []) {
        self.location = location
        self.configuration = configuration
        self.eventsOnStart = eventsOnStart
        self.eventsOnReload = eventsOnReload
    }

    public func start(_ handler: @escaping (LocationEvent) -> Void) {
        calls.append("start")
        isRunning = true
        self.handler = handler
        for event in eventsOnStart { handler(event) }
    }

    public func stop() {
        calls.append("stop")
        isRunning = false
        handler = nil
    }

    public func stopLoading() { calls.append("stopLoading") }

    public func reload(invalidatingCaches: Bool) {
        calls.append(invalidatingCaches ? "reloadInvalidating" : "reload")
        for event in eventsOnReload { handler?(event) }
    }

    public func setActivity(_ activity: LocationActivity) {
        activities.append(activity)
    }

    /// Delivers an event (no effect after ``stop()``).
    public func send(_ event: LocationEvent) {
        handler?(event)
    }

    /// Delivers items as one complete batch.
    public func sendItems(_ items: [FileItem]) {
        send(.batch(LocationBatch(items: items, isFirst: true, isFinal: true)))
    }
}

/// A scriptable ``LocationProvider`` (test-support API and the documented example of the
/// extension point): it serves the locations its predicate accepts with fixed capabilities and
/// creates ``FakeLocationSession``s whose start events come from ``itemsByLocation``.
public final class FakeLocationProvider: LocationProvider {
    public let identifier: String
    /// Which locations the provider serves.
    public var accepts: (Location) -> Bool
    /// The capabilities of every served location.
    public var locationCapabilities: LocationCapabilities
    /// The items delivered when a session of a location starts (by identity key).
    public var itemsByLocation: [String: [FileItem]] = [:]
    /// The sections delivered when a session starts (by identity key).
    public var sectionsByLocation: [String: [LocationSection]] = [:]
    /// A failure delivered instead of items (by identity key).
    public var failuresByLocation: [String: LocationFailure] = [:]
    /// Whether sessions deliver their items at once (else the test sends them).
    public var deliversOnStart = true
    /// Every session created, in order.
    public private(set) var sessions: [FakeLocationSession] = []

    /// A provider.
    public init(identifier: String = "fake", capabilities: LocationCapabilities = LocationCapabilities(), accepts: @escaping (Location) -> Bool) {
        self.identifier = identifier
        locationCapabilities = capabilities
        self.accepts = accepts
    }

    public func handles(_ location: Location) -> Bool { accepts(location) }

    public func capabilities(for location: Location) -> LocationCapabilities { locationCapabilities }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        let key = location.identityKey
        var events: [LocationEvent] = []
        if deliversOnStart {
            if let sections = sectionsByLocation[key] { events.append(.sections(sections)) }
            if let failure = failuresByLocation[key] {
                events.append(.failed(failure))
            } else {
                events.append(.batch(LocationBatch(items: itemsByLocation[key] ?? [], isFirst: true, isFinal: true)))
            }
        }
        let reload: [LocationEvent] = [.reset(itemsByLocation[key] ?? [], isCatchUp: false)]
        let session = FakeLocationSession(location: location, configuration: configuration, eventsOnStart: events, eventsOnReload: reload)
        sessions.append(session)
        return session
    }

    /// The latest session of a location.
    public func session(for location: Location) -> FakeLocationSession? {
        sessions.last { $0.location.isSameLocation(as: location) }
    }
}
