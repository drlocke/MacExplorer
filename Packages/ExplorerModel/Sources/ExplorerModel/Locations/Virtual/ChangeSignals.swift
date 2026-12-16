import ExplorerCore
import Foundation

// Helpers that turn the change sources of the stores and services (AsyncStreams, folder
// watchers) into ``ObserverToken``s, the currency of ``ComputedLocationSession/Observe`` and the
// location models.

extension ObserverToken {
    /// Runs `handler` on the main actor for every element of `stream` until the token is
    /// cancelled or released.
    ///
    /// - Parameter skipsFirst: ignores the first element (store streams start with the current
    ///   value).
    public static func observing<Element: Sendable>(_ stream: AsyncStream<Element>, skipsFirst: Bool = false,
                                                    _ handler: @escaping @MainActor (Element) -> Void) -> ObserverToken {
        let task = Task { @MainActor in
            var isFirst = true
            for await element in stream {
                if isFirst, skipsFirst {
                    isFirst = false
                    continue
                }
                isFirst = false
                handler(element)
            }
        }
        return ObserverToken { task.cancel() }
    }

    /// Like ``observing(_:skipsFirst:_:)`` for a stream that is created asynchronously
    /// (`TrashInventory.changes()`).
    public static func observing<Element: Sendable>(making makeStream: @escaping @Sendable () async -> AsyncStream<Element>,
                                                    _ handler: @escaping @MainActor (Element) -> Void) -> ObserverToken {
        let task = Task { @MainActor in
            let stream = await makeStream()
            for await element in stream { handler(element) }
        }
        return ObserverToken { task.cancel() }
    }

    /// Watches the direct children of a folder and calls `changed` for every change set (the
    /// subscription is released when the token is cancelled).
    public static func watchingContents(of folder: URL, watcher: any FolderWatching, tier: FolderWatchTier = .foreground,
                                        _ changed: @escaping @MainActor (DirectoryChangeSet) -> Void) -> ObserverToken {
        let task = Task { @MainActor in
            let subscription = await watcher.watchContents(of: folder, tier: tier)
            for await changes in subscription.changes { changed(changes) }
            await watcher.release(subscription)
        }
        return ObserverToken { task.cancel() }
    }
}
