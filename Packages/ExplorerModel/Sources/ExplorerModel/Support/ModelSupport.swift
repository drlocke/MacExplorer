import ExplorerCore
import Foundation
import os

/// Loggers of the model for categories that ExplorerCore's ``Log`` does not define:
/// `resources` (TABS-G15, VIEWS-G284 transitions) and `accessibility` (A11Y-G020 posts, read
/// by hosted UI tests).
public nonisolated enum ModelLog {
    /// Resource policy transitions (memory pressure, thermal state, Low Power Mode).
    public static let resources = Logger(subsystem: Log.subsystem, category: "resources")
    /// Every posted VoiceOver announcement.
    public static let accessibility = Logger(subsystem: Log.subsystem, category: "accessibility")
}

/// A registration returned by the `addObserver` methods of model objects; the observer stays
/// registered until ``cancel()`` is called or the token is released.
///
/// The class is explicitly `@MainActor`: its `isolated deinit` needs an actor-isolated class,
/// and the package's default isolation is not serialized into the module interface that
/// optimized (whole-module) builds of importing packages read.
@MainActor
public final class ObserverToken {
    private var onCancel: (() -> Void)?

    /// A token that runs `onCancel` once.
    public init(onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    /// Removes the observer.
    public func cancel() {
        onCancel?()
        onCancel = nil
    }

    isolated deinit {
        onCancel?()
    }
}

/// A list of main-actor observers with removal tokens (model-to-model notifications that must
/// not wait for SwiftUI's Observation tracking).
public final class ObserverList<Event> {
    private var handlers: [UUID: (Event) -> Void] = [:]
    private var order: [UUID] = []

    /// An empty list.
    public init() {}

    /// Adds `handler`; it is called until the returned token is cancelled or released.
    public func add(_ handler: @escaping (Event) -> Void) -> ObserverToken {
        let id = UUID()
        handlers[id] = handler
        order.append(id)
        return ObserverToken { [weak self] in
            self?.handlers[id] = nil
            self?.order.removeAll { $0 == id }
        }
    }

    /// Calls every handler in registration order.
    public func send(_ event: Event) {
        for id in order {
            handlers[id]?(event)
        }
    }

    /// Whether no observer is registered.
    public var isEmpty: Bool { handlers.isEmpty }
}

/// A weak reference (for registries that must not keep models alive).
public struct WeakReference<Object: AnyObject> {
    /// The object while it is alive.
    public weak var object: Object?

    /// A weak reference to `object`.
    public init(_ object: Object) {
        self.object = object
    }
}

extension URL {
    /// The standardized POSIX path without a trailing slash (the comparison form of the model).
    nonisolated var modelPath: String {
        Location.normalizedPath(standardizedFileURL.path(percentEncoded: false))
    }
}

extension Location {
    /// A folder location for a POSIX path.
    nonisolated static func folderLocation(_ url: URL) -> Location {
        .folder(URL(filePath: url.modelPath, directoryHint: .isDirectory))
    }
}

extension Error {
    /// The error as an ``ExplorerError`` (mapped through `ExplorerError(_:url:context:)` when it
    /// is another error type), for messages shown to the user.
    public nonisolated var asExplorerError: ExplorerError { (self as? ExplorerError) ?? ExplorerError(self) }
}
