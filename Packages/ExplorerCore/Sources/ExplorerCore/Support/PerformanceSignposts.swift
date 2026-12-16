import Foundation
import os

/// Signpost instrumentation of the performance budgets (VIEWS-G285, plan §4.9).
///
/// Intervals and events are recorded with `OSSignposter(subsystem: "de.macexplorer",
/// category: "Performance")`; they cost nothing while no tool records them. Names are
/// `StaticString`s so `XCTOSSignpostMetric` and Instruments can match them.
///
/// ```swift
/// let result = PerformanceSignposts.measure(.sort, "\(items.count) items by \(key)") { sorter.sorted(items) }
/// ```
public enum PerformanceSignposts {
    /// The signpost category.
    public static let category = "Performance"

    /// The signposter of the Performance category.
    public static let signposter = OSSignposter(subsystem: Log.subsystem, category: category)

    /// A signposter for Instruments' Points of Interest.
    public static let pointsOfInterest = OSSignposter(subsystem: Log.subsystem, category: .pointsOfInterest)

    private static let logger = Logger(subsystem: Log.subsystem, category: category)

    /// The measured intervals of VIEWS-G285.
    public enum Interval: String, Sendable, CaseIterable {
        /// Process start to the first drawn window.
        case launch = "Launch"
        /// Opening a browser window.
        case windowOpen = "WindowOpen"
        /// Opening or reactivating a tab.
        case tabOpen = "TabOpen"
        /// A navigation until the final order is shown.
        case navigate = "Navigate"
        /// Listing a folder.
        case enumerate = "Enumerate"
        /// Sorting a folder's items.
        case sort = "Sort"
        /// Applying a sorted snapshot to the view.
        case snapshotApply = "SnapshotApply"
        /// Expanding a folder in the Details view or the navigation pane.
        case expandFolder = "ExpandFolder"
        /// Loading extended properties for visible items.
        case metadataJob = "MetadataJob"
        /// Generating a thumbnail.
        case thumbnailJob = "ThumbnailJob"
        /// Refreshing the capacities of This Mac.
        case volumeCapacityRefresh = "VolumeCapacityRefresh"
        /// Writing the view settings store.
        case viewStateStoreFlush = "ViewStateStoreFlush"
    }

    /// The events of VIEWS-G285.
    public enum Event: String, Sendable, CaseIterable {
        /// The system reported memory pressure.
        case memoryPressure = "MemoryPressure"
        /// A background tab released its views.
        case tabViewReleased = "TabViewReleased"
        /// A background tab discarded its folder model.
        case tabModelDiscarded = "TabModelDiscarded"
        /// A background job was cancelled.
        case jobCancelled = "JobCancelled"
        /// A performance budget of §4.9 was exceeded.
        case budgetExceeded = "BudgetExceeded"
    }

    /// An interval in progress; end it with ``end(_:_:)``.
    public struct IntervalToken: Sendable {
        /// The measured interval.
        public let interval: Interval
        let state: OSSignpostIntervalState
    }

    /// Whether a tool records the Performance category.
    public static var isEnabled: Bool { signposter.isEnabled }

    /// Begins an interval with an optional public message (counts, keys, volume classes).
    public static func begin(_ interval: Interval, _ message: String = "") -> IntervalToken {
        let id = signposter.makeSignpostID()
        let state: OSSignpostIntervalState
        switch interval {
        case .launch: state = signposter.beginInterval("Launch", id: id, "\(message, privacy: .public)")
        case .windowOpen: state = signposter.beginInterval("WindowOpen", id: id, "\(message, privacy: .public)")
        case .tabOpen: state = signposter.beginInterval("TabOpen", id: id, "\(message, privacy: .public)")
        case .navigate: state = signposter.beginInterval("Navigate", id: id, "\(message, privacy: .public)")
        case .enumerate: state = signposter.beginInterval("Enumerate", id: id, "\(message, privacy: .public)")
        case .sort: state = signposter.beginInterval("Sort", id: id, "\(message, privacy: .public)")
        case .snapshotApply: state = signposter.beginInterval("SnapshotApply", id: id, "\(message, privacy: .public)")
        case .expandFolder: state = signposter.beginInterval("ExpandFolder", id: id, "\(message, privacy: .public)")
        case .metadataJob: state = signposter.beginInterval("MetadataJob", id: id, "\(message, privacy: .public)")
        case .thumbnailJob: state = signposter.beginInterval("ThumbnailJob", id: id, "\(message, privacy: .public)")
        case .volumeCapacityRefresh: state = signposter.beginInterval("VolumeCapacityRefresh", id: id, "\(message, privacy: .public)")
        case .viewStateStoreFlush: state = signposter.beginInterval("ViewStateStoreFlush", id: id, "\(message, privacy: .public)")
        }
        return IntervalToken(interval: interval, state: state)
    }

    /// Ends an interval with an optional public message (for example "first rows" / "complete").
    public static func end(_ token: IntervalToken, _ message: String = "") {
        switch token.interval {
        case .launch: signposter.endInterval("Launch", token.state, "\(message, privacy: .public)")
        case .windowOpen: signposter.endInterval("WindowOpen", token.state, "\(message, privacy: .public)")
        case .tabOpen: signposter.endInterval("TabOpen", token.state, "\(message, privacy: .public)")
        case .navigate: signposter.endInterval("Navigate", token.state, "\(message, privacy: .public)")
        case .enumerate: signposter.endInterval("Enumerate", token.state, "\(message, privacy: .public)")
        case .sort: signposter.endInterval("Sort", token.state, "\(message, privacy: .public)")
        case .snapshotApply: signposter.endInterval("SnapshotApply", token.state, "\(message, privacy: .public)")
        case .expandFolder: signposter.endInterval("ExpandFolder", token.state, "\(message, privacy: .public)")
        case .metadataJob: signposter.endInterval("MetadataJob", token.state, "\(message, privacy: .public)")
        case .thumbnailJob: signposter.endInterval("ThumbnailJob", token.state, "\(message, privacy: .public)")
        case .volumeCapacityRefresh: signposter.endInterval("VolumeCapacityRefresh", token.state, "\(message, privacy: .public)")
        case .viewStateStoreFlush: signposter.endInterval("ViewStateStoreFlush", token.state, "\(message, privacy: .public)")
        }
    }

    /// Measures `body` as one interval.
    public static func measure<T, E: Error>(_ interval: Interval, _ message: String = "", _ body: () throws(E) -> T) throws(E) -> T {
        let token = begin(interval, message)
        defer { end(token) }
        return try body()
    }

    /// Emits an event with an optional public message.
    public static func emit(_ event: Event, _ message: String = "") {
        switch event {
        case .memoryPressure: signposter.emitEvent("MemoryPressure", "\(message, privacy: .public)")
        case .tabViewReleased: signposter.emitEvent("TabViewReleased", "\(message, privacy: .public)")
        case .tabModelDiscarded: signposter.emitEvent("TabModelDiscarded", "\(message, privacy: .public)")
        case .jobCancelled: signposter.emitEvent("JobCancelled", "\(message, privacy: .public)")
        case .budgetExceeded: signposter.emitEvent("BudgetExceeded", "\(message, privacy: .public)")
        }
    }

    /// Checks a measured value against its budget (§4.9). Exceeding it emits `BudgetExceeded`
    /// and, in Debug builds, logs a fault. Returns whether the value is within the budget.
    @discardableResult
    public static func checkBudget(_ name: String, value: Double, limit: Double) -> Bool {
        guard value > limit else { return true }
        emit(.budgetExceeded, "\(name) \(value) > \(limit)")
        #if DEBUG
        logger.fault("Budget exceeded: \(name, privacy: .public) = \(value, privacy: .public) (limit \(limit, privacy: .public))")
        #endif
        return false
    }

    /// The budget multiplier `MACEXPLORER_PERF_TOLERANCE` (1.0 on the reference machine,
    /// 1.5 elsewhere, VIEWS-G286); 1.0 when unset or invalid.
    public static func tolerance(environment: [String: String] = ProcessInfo.processInfo.environment) -> Double {
        guard let text = environment["MACEXPLORER_PERF_TOLERANCE"], let value = Double(text), value > 0 else { return 1.0 }
        return value
    }
}
