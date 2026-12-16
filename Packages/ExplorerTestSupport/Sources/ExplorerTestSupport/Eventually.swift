import Foundation

/// Error thrown by ``eventually(timeout:interval:_:)`` when the condition never became true.
public struct EventuallyTimeoutError: Error, CustomStringConvertible {
    public let timeout: Duration
    public let description: String

    public init(timeout: Duration, message: String) {
        self.timeout = timeout
        self.description = "Condition not met within \(timeout): \(message)"
    }
}

/// Polls `condition` until it returns `true` or `timeout` elapses.
///
/// Use it for asynchronous effects without a completion signal (file system events, directory
/// watchers, background loading). Prefer awaiting a real completion when one exists.
///
/// ```swift
/// try await eventually { model.items.count == 3 }
/// ```
public func eventually(
    timeout: Duration = .seconds(5),
    interval: Duration = .milliseconds(20),
    _ message: @autoclosure () -> String = "",
    _ condition: () async throws -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if try await condition() { return }
        try await Task.sleep(for: interval)
    }
    if try await condition() { return }
    throw EventuallyTimeoutError(timeout: timeout, message: message())
}

/// Main-actor variant of ``eventually(timeout:interval:_:_:)`` for UI and model state.
@MainActor
public func eventuallyOnMain(
    timeout: Duration = .seconds(5),
    interval: Duration = .milliseconds(20),
    _ message: @autoclosure () -> String = "",
    _ condition: @MainActor () throws -> Bool
) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if try condition() { return }
        try await Task.sleep(for: interval)
    }
    if try condition() { return }
    throw EventuallyTimeoutError(timeout: timeout, message: message())
}
