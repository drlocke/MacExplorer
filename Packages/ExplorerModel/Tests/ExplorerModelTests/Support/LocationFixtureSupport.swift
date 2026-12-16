import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

extension ModelFixture {
    /// Opens a window at a location and waits until the tab shows it (for search-backed
    /// locations, until the results page appears: their queries keep gathering).
    func open(_ location: Location, untilFinal: Bool = true) async throws -> TabModel {
        await Task.yield()
        let window = await app.openWindow(at: location)
        let tab = try #require(window.activeTab)
        if untilFinal {
            try await waitUntilLoaded(tab)
        } else {
            try await eventuallyOnMain("results page of \(location)") { tab.directory?.hasDeliveredBatch == true && !tab.isNavigating }
        }
        return tab
    }

    /// The items a tab's directory model holds.
    func items(of tab: TabModel) -> [FileItem] { tab.directory?.table.items ?? [] }

    /// The display names of a tab's items, sorted.
    func names(of tab: TabModel) -> [String] { items(of: tab).map(\.displayName).sorted() }

    /// Waits until a tab's items satisfy `condition`.
    func waitForItems(of tab: TabModel, _ message: String = "items", _ condition: @escaping ([FileItem]) -> Bool) async throws {
        try await eventuallyOnMain(message) { condition(self.items(of: tab)) }
    }

    /// Advances the manual clock in small steps until `condition` holds (debounced model work
    /// that is scheduled after asynchronous deliveries).
    func advance(until message: String, step: TimeInterval = 0.1, _ condition: @escaping () -> Bool) async throws {
        try await eventuallyOnMain(message) {
            if condition() { return true }
            self.scheduler.advance(by: step)
            return condition()
        }
    }

    /// Replaces the mounted volumes (the fake volume monitor publishes them).
    func setVolumes(_ volumes: [VolumeRecord], unmounted: [UnmountedDisk] = []) async throws {
        let list = VolumeList(volumes: volumes, unmountedDisks: unmounted)
        fakes.volumes.send(.volumesChanged(list))
        try await eventuallyOnMain("volumes propagate") { self.app.volumes == list }
    }

    /// Creates a folder in the fake file system and on disk (bookmark-based stores resolve on disk).
    @discardableResult
    func realFolder(_ relativePath: String) throws -> URL {
        let url = URL(filePath: home + "/" + relativePath, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        fileSystem.addFolder(url.modelPath)
        return url
    }

    /// Creates a file in the fake file system and on disk.
    @discardableResult
    func realFile(_ relativePath: String, size: Int64 = 10, modified: Date? = nil) throws -> URL {
        let url = URL(filePath: home + "/" + relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: Int(size)).write(to: url)
        fileSystem.addFolder(url.deletingLastPathComponent().modelPath)
        fileSystem.addFile(url.modelPath, size: size, modified: modified)
        return url
    }
}

/// Records the events of a location session in a compact text form.
@MainActor
final class SessionRecorder {
    private(set) var events: [String] = []
    private(set) var lastItems: [FileItem] = []
    private(set) var lastSections: [LocationSection] = []

    func record(_ event: LocationEvent) {
        switch event {
        case .batch(let batch):
            lastItems = batch.isFirst ? batch.items : lastItems + batch.items
            events.append("batch \(batch.items.count)\(batch.isFirst ? " first" : "")\(batch.isFinal ? " final" : "")")
        case .changes(let changes):
            events.append("changes +\(changes.added.count) ~\(changes.updated.count) -\(changes.removed.count)")
        case .reset(let items, _):
            lastItems = items
            events.append("reset \(items.count)")
        case .sections(let sections):
            lastSections = sections
            events.append("sections \(sections.count)")
        case .status(let status):
            switch status {
            case .loading: events.append("loading")
            case .loaded: events.append("loaded")
            case .slow: events.append("slow")
            }
        case .progress: events.append("progress")
        case .identity: events.append("identity")
        case .failed: events.append("failed")
        }
    }

    func clear() { events.removeAll() }
}
