import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// A folder session over the fake file system and watcher, recording its events.
@MainActor
private final class FolderHarness {
    let fileSystem: FakeFileSystem
    let watcher: FakeFolderWatcher
    let scheduler: ManualScheduler
    let folder = "/data/A"
    var url: URL { URL(filePath: folder, directoryHint: .isDirectory) }
    private(set) var events: [String] = []
    private(set) var session: (any LocationSession)?
    let provider: FolderLocationProvider

    init() {
        let fileSystem = FakeFileSystem()
        let watcher = FakeFolderWatcher()
        let scheduler = ManualScheduler()
        let lookup = VolumeLookupBox()
        self.fileSystem = fileSystem
        self.watcher = watcher
        self.scheduler = scheduler
        provider = FolderLocationProvider(dependencies: FolderLocationProvider.Dependencies(
            lister: fileSystem, watcher: watcher, fileSystem: fileSystem, scheduler: scheduler, volumeLookup: { _ in lookup.record }))
        lookupBox = lookup
        fileSystem.addFolder("/data")
        fileSystem.addFolder(folder)
        fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/", directoryHint: .isDirectory), name: "Macintosh HD", fileSystemType: "apfs"))
    }

    private let lookupBox: VolumeLookupBox

    func setVolumeRecord(_ record: VolumeRecord?) { lookupBox.record = record }

    func start(firstBatchSize: Int = 500, tier: TabActivityTier = .foreground, isInKeyWindow: Bool = true) async {
        // In this test runner, unstructured tasks created before a main-actor test's first
        // suspension point did not run; the session's listing task is one, so suspend first.
        await Task.yield()
        let configuration = LocationLoadConfiguration(firstBatchSize: firstBatchSize, batchSize: 2)
        let session = provider.makeSession(for: .folderLocation(url), configuration: configuration)
        self.session = session
        session.start { [weak self] event in self?.record(event) }
        session.setActivity(LocationActivity(tier: tier, isInKeyWindow: isInKeyWindow))
    }

    private func record(_ event: LocationEvent) {
        switch event {
        case .batch(let batch): events.append("batch \(batch.items.count)\(batch.isFirst ? " first" : "")\(batch.isFinal ? " final" : "")")
        case .changes(let changes):
            events.append("changes +\(changes.added.map(\.name).sorted().joined(separator: ",")) ~\(changes.updated.count) -\(changes.removed.count)\(changes.isCatchUp ? " catchUp" : "")")
        case .reset(let items, let isCatchUp): events.append("reset \(items.count)\(isCatchUp ? " catchUp" : "")")
        case .sections: events.append("sections")
        case .status(let status):
            switch status {
            case .loading: events.append("loading")
            case .loaded: events.append("loaded")
            case .slow(.connecting(let server)): events.append("slow connecting \(server)")
            case .slow(.wakingDisk(let name)): events.append("slow waking \(name)")
            }
        case .progress: events.append("progress")
        case .identity(.moved(let location)): events.append("moved \(location.folderURL?.lastPathComponent ?? "")")
        case .identity(.deleted): events.append("deleted")
        case .identity(.volumeUnmounted): events.append("unmounted")
        case .failed(let failure):
            switch failure.kind {
            case .unavailable(let remount): events.append("failed unavailable \(remount?.absoluteString ?? "-")")
            case .serverNotResponding(let host, _): events.append("failed notResponding \(host)")
            case .accessDenied: events.append("failed accessDenied")
            case .ancestorDenied(let url): events.append("failed ancestorDenied \(url.lastPathComponent)")
            case .privacyDenied: events.append("failed privacyDenied")
            case .unsupported: events.append("failed unsupported")
            case .other: events.append("failed other")
            }
        }
    }

    func setActivity(_ tier: TabActivityTier, isInKeyWindow: Bool = true) {
        session?.setActivity(LocationActivity(tier: tier, isInKeyWindow: isInKeyWindow))
    }

    func waitForEvent(_ event: String) async throws {
        try await eventuallyOnMain("event \(event), got \(events)") { self.events.contains(event) }
    }

    func waitForWatch(tier: FolderWatchTier? = nil) async throws {
        try await eventuallyOnMain("content watch") {
            self.watcher.contentSubscriptionCount(for: self.folder) == 1 && (tier.map { self.watcher.tiers(for: self.folder) == [$0] } ?? true)
        }
    }

    func settle() async {
        for _ in 0..<10 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(30))
        for _ in 0..<10 { await Task.yield() }
    }

    func clearEvents() { events.removeAll() }
}

/// Holds the volume record the provider's lookup returns (the closure outlives the init).
private final class VolumeLookupBox: @unchecked Sendable {
    // @unchecked: set and read on the main actor only (tests).
    var record: VolumeRecord?
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct FolderLocationProviderTests {
    @Test func handlesFoldersOnlyAndReadOnlyVolumes() {
        let harness = FolderHarness()
        #expect(harness.provider.handles(.folderLocation(harness.url)))
        #expect(!harness.provider.handles(.thisMac))
        #expect(harness.provider.capabilities(for: .folderLocation(harness.url)).canCreateItems)
        harness.setVolumeRecord(FakeVolumeEvents.volume(name: "CD", mountPoint: "/data", kind: .optical, isReadOnly: true))
        #expect(!harness.provider.capabilities(for: .folderLocation(harness.url)).canCreateItems)
        #expect(harness.provider.capabilities(for: .thisMac) == .none)
    }

    @Test func listingArrivesInBatches() async throws {
        let harness = FolderHarness()
        for name in ["a", "b", "c", "d", "e"] { harness.fileSystem.addFile(harness.folder + "/" + name + ".txt") }
        await harness.start(firstBatchSize: 2)
        try await harness.waitForEvent("batch 1 final")
        #expect(harness.events.prefix(4) == ["loading", "batch 2 first", "batch 2", "batch 1 final"])
    }

    // MARK: Folders that are only in the cloud (DEV-067)

    @Test func aCloudOnlyFolderIsLoadedForTheTabTheUserLooksAt() async throws {
        let harness = FolderHarness()
        harness.fileSystem.addCloudOnlyFolder(harness.folder)
        harness.fileSystem.addFile(harness.folder + "/a.txt")
        await harness.start()
        try await harness.waitForEvent("batch 1 first final")
        #expect(!harness.events.contains("failed other"))
        #expect(harness.fileSystem.loadedCloudFolderPaths == [harness.folder])
    }

    @Test func aCloudOnlyFolderInABackgroundTabWaitsUntilTheTabIsShown() async throws {
        let harness = FolderHarness()
        harness.fileSystem.addCloudOnlyFolder(harness.folder)
        harness.fileSystem.addFile(harness.folder + "/a.txt")
        await harness.start(tier: .warm)
        try await harness.waitForEvent("failed other")
        await harness.settle()
        #expect(harness.fileSystem.isCloudOnly(harness.folder))
        harness.setActivity(.foreground)
        try await harness.waitForEvent("batch 1 first final")
        #expect(harness.fileSystem.loadedCloudFolderPaths == [harness.folder])
    }

    // MARK: Watching from the listing (no gap between listing and watch)

    @Test func theContentWatchStartsFromTheListingsEventAnchor() async throws {
        let harness = FolderHarness()
        harness.fileSystem.addFile(harness.folder + "/a.txt")
        await harness.start()
        try await harness.waitForEvent("batch 1 first final")
        try await harness.waitForWatch(tier: .foreground)
        let anchor = try #require(harness.fileSystem.lastListingAnchor(of: harness.folder))
        #expect(harness.watcher.contentAnchors(for: harness.folder) == [anchor])
    }

    @Test func aWatchStartedOnPromotionCatchesUpWithAListingInstead() async throws {
        let harness = FolderHarness()
        await harness.start(tier: .cold)
        try await harness.waitForEvent("batch 0 first final")
        await harness.settle()
        #expect(harness.watcher.contentSubscriptionCount(for: harness.folder) == 0, "cold tabs do not watch")
        harness.setActivity(.foreground)
        try await harness.waitForWatch(tier: .foreground)
        #expect(harness.watcher.contentAnchors(for: harness.folder) == [nil])
    }

    // MARK: TABS-G13

    @Test func foregroundChangesApplyAtOnce() async throws {
        let harness = FolderHarness()
        await harness.start()
        try await harness.waitForEvent("batch 0 first final")
        try await harness.waitForWatch(tier: .foreground)
        let item = harness.fileSystem.addFile(harness.folder + "/new.txt")
        let elsewhere = harness.fileSystem.addFile("/data/other.txt")
        harness.watcher.sendChanges(DirectoryChangeSet(added: [item.url, elsewhere.url]), in: harness.folder)
        try await harness.waitForEvent("changes +new.txt ~0 -0")
        harness.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: harness.folder + "/vanished.txt")]), in: harness.folder)
        try await harness.waitForEvent("changes + ~0 -1")
    }

    @Test func warmTabsAccumulateAndCatchUpOnPromotion() async throws {
        let harness = FolderHarness()
        await harness.start(tier: .warm, isInKeyWindow: false)
        try await harness.waitForEvent("batch 0 first final")
        try await harness.waitForWatch(tier: .warm)
        let item = harness.fileSystem.addFile(harness.folder + "/late.txt")
        harness.watcher.sendChanges(DirectoryChangeSet(added: [item.url]), in: harness.folder)
        await harness.settle()
        #expect(!harness.events.contains { $0.hasPrefix("changes") }, "warm tabs do not apply changes")
        harness.setActivity(.foreground)
        try await harness.waitForEvent("changes +late.txt ~0 -0 catchUp")
        #expect(harness.watcher.tiers(for: harness.folder).last == .foreground)
    }

    @Test func coldTabsStopWatchingAndReloadOnPromotion() async throws {
        let harness = FolderHarness()
        await harness.start()
        try await harness.waitForEvent("batch 0 first final")
        try await harness.waitForWatch()
        harness.setActivity(.cold, isInKeyWindow: false)
        try await eventuallyOnMain { harness.watcher.contentSubscriptionCount(for: harness.folder) == 0 }
        harness.fileSystem.addFile(harness.folder + "/while-cold.txt")
        harness.setActivity(.foreground)
        try await harness.waitForEvent("reset 1 catchUp")
        try await harness.waitForWatch(tier: .foreground)
    }

    // MARK: TAB-022, NAV-152, NAV-153

    @Test func identityChangesFollowTheFolder() async throws {
        let harness = FolderHarness()
        await harness.start()
        try await harness.waitForEvent("batch 0 first final")
        try await eventuallyOnMain { harness.watcher.identitySubscriptionCount(for: harness.folder) == 1 }
        harness.fileSystem.addFolder("/data/Renamed")
        harness.watcher.sendIdentity(.renamed(URL(filePath: "/data/Renamed", directoryHint: .isDirectory)), for: harness.folder)
        try await harness.waitForEvent("moved Renamed")
        try await harness.waitForEvent("reset 0")
        harness.watcher.sendIdentity(.deleted, for: harness.folder)
        try await harness.waitForEvent("deleted")
        harness.watcher.sendIdentity(.volumeUnmounted, for: harness.folder)
        try await harness.waitForEvent("unmounted")
    }

    @Test func stopReleasesTheSubscriptions() async throws {
        let harness = FolderHarness()
        await harness.start()
        try await harness.waitForEvent("batch 0 first final")
        try await harness.waitForWatch()
        try await eventuallyOnMain { harness.watcher.identitySubscriptionCount(for: harness.folder) == 1 }
        harness.session?.stop()
        try await eventuallyOnMain {
            harness.watcher.contentSubscriptionCount(for: harness.folder) == 0 && harness.watcher.identitySubscriptionCount(for: harness.folder) == 0
        }
    }

    // MARK: VIEWS-G263, NAV-154

    @Test func slowNetworkFoldersSayConnectingAndTimeOut() async throws {
        // NAV-154: a network folder whose stat does not answer times out after 10 s.
        let harness = FolderHarness()
        harness.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/data", directoryHint: .isDirectory), name: "share", fileSystemType: "smbfs",
                                                isLocal: false, volumeClass: .network))
        harness.setVolumeRecord(FakeVolumeEvents.volume(name: "share", mountPoint: "/data", kind: .network, fileSystemType: "smbfs",
                                                        remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network))
        let stat = harness.fileSystem.holdVolumeInfo()
        harness.fileSystem.holdListing(of: harness.folder)
        await harness.start()
        await harness.settle()
        harness.scheduler.advance(by: LocationLoadConfiguration().slowThreshold)
        #expect(harness.events.contains("slow connecting nas.local"))
        harness.scheduler.advance(by: LocationLoadConfiguration().networkTimeout)
        #expect(harness.events.last == "failed unavailable smb://nas.local/share")
        stat.open()
        harness.fileSystem.releaseHold(of: harness.folder)
    }

    @Test func aNetworkListingThatNeverReturnsIsAServerThatStoppedResponding() async throws {
        // DEV-052: the folder answered its stat, but the listing does not come within 15 s.
        let harness = FolderHarness()
        harness.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/data", directoryHint: .isDirectory), name: "share", fileSystemType: "smbfs",
                                                isLocal: false, volumeClass: .network))
        harness.setVolumeRecord(FakeVolumeEvents.volume(name: "share", mountPoint: "/data", kind: .network, fileSystemType: "smbfs",
                                                        remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network))
        harness.fileSystem.holdListing(of: harness.folder)
        await harness.start()
        try await eventuallyOnMain("the stat answers") { harness.fileSystem.callCount("volumeInfo") > 0 }
        await harness.settle()
        harness.scheduler.advance(by: LocationLoadConfiguration().networkTimeout + 1)
        #expect(!harness.events.contains { $0.hasPrefix("failed") }, "the folder answered: no 10 s timeout")
        harness.scheduler.advance(by: LocationLoadConfiguration().listingTimeout - LocationLoadConfiguration().networkTimeout)
        #expect(harness.events.last == "failed notResponding nas.local")
        harness.fileSystem.releaseHold(of: harness.folder)
    }

    @Test func rotationalDisksSayWaking() async throws {
        let harness = FolderHarness()
        harness.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/data", directoryHint: .isDirectory), name: "Backup", fileSystemType: "hfs",
                                                volumeClass: .localRotational))
        harness.fileSystem.holdListing(of: harness.folder)
        await harness.start()
        await harness.settle()
        harness.scheduler.advance(by: LocationLoadConfiguration().networkTimeout + 1)
        #expect(harness.events.contains("slow waking Backup"))
        #expect(!harness.events.contains { $0.hasPrefix("failed") }, "local disks never time out")
        harness.fileSystem.releaseHold(of: harness.folder)
        try await harness.waitForEvent("batch 0 first final")
    }

    @Test func failuresAreClassified() async throws {
        let cases: [(ExplorerError.Kind, String)] = [(.privacyDenied, "failed privacyDenied"), (.notFound, "failed unavailable -"),
                                                     (.unsupported, "failed unsupported"), (.accessDenied, "failed accessDenied")]
        for (kind, expected) in cases {
            let harness = FolderHarness()
            harness.fileSystem.setListingError(ExplorerError(kind), for: harness.folder)
            await harness.start()
            try await harness.waitForEvent(expected)
        }
    }

    @Test func blockedAncestorsAreNamed() async throws {
        let harness = FolderHarness()
        harness.fileSystem.setListingError(ExplorerError(.accessDenied), for: harness.folder)
        harness.fileSystem.setItemError(ExplorerError(.accessDenied), for: harness.folder)
        await harness.start()
        try await harness.waitForEvent("failed ancestorDenied data")
    }

    // MARK: VIEWS-G260

    @Test func networkFoldersArePolledOnlyInTheKeyWindowsForeground() async throws {
        let harness = FolderHarness()
        harness.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/data", directoryHint: .isDirectory), name: "share", fileSystemType: "smbfs",
                                                isLocal: false, volumeClass: .network))
        await harness.start()
        try await harness.waitForEvent("batch 0 first final")
        await harness.settle()
        harness.setActivity(.foreground, isInKeyWindow: false)
        harness.setActivity(.foreground, isInKeyWindow: true)
        try await eventuallyOnMain { harness.fileSystem.listedFolderPaths.count >= 2 }
        await harness.settle()
        let afterStart = harness.fileSystem.listedFolderPaths.count
        harness.scheduler.advance(by: 5)
        try await eventuallyOnMain { harness.fileSystem.listedFolderPaths.count == afterStart + 1 }
        try await harness.waitForEvent("reset 0 catchUp")

        await harness.settle()
        harness.setActivity(.foreground, isInKeyWindow: false)
        await harness.settle()
        let stopped = harness.fileSystem.listedFolderPaths.count
        harness.scheduler.advance(by: 20)
        await harness.settle()
        #expect(harness.fileSystem.listedFolderPaths.count == stopped, "no polling outside the key window")
    }
}
