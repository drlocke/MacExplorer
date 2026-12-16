import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct MetadataSchedulerTests {
    private func setup(count: Int, network: Bool = false) async throws -> (ModelFixture, TabModel, [ItemID]) {
        let fixture = try await ModelFixture.make { fakes, root in
            guard network else { return }
            // The app's volume list decides the loading policy, the listing reports the network flag.
            let share = FakeVolumeEvents.volume(name: "server", mountPoint: root + "/Users/alex/Pictures", kind: .network, fileSystemType: "smbfs",
                                                remountURL: URL(string: "smb://server/share"), volumeClass: .network)
            fakes.volumes.send(.volumesChanged(VolumeList(volumes: [share])))
        }
        let names = (0..<count).map { String(format: "photo%04d.jpg", $0) }
        fixture.files(names, in: "Pictures")
        if network {
            fixture.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: fixture.home + "/Pictures", directoryHint: .isDirectory), name: "server",
                                                    fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        }
        let window = try await fixture.openWindow(at: "Pictures")
        let tab = try #require(window.activeTab)
        return (fixture, tab, names.map { fixture.id("Pictures/" + $0) })
    }

    private func loadedPaths(_ fixture: ModelFixture) -> Set<String> {
        Set(fixture.fakes.metadata.loadCalls.map(\.path))
    }

    // MARK: VIEWS-G272

    @Test func visibleRowsAndThePrefetchWindowAreRead() async throws {
        let (fixture, tab, ids) = try await setup(count: 30)
        fixture.fakes.metadata.setValues([.dimensions: .dimensions(width: 4_000, height: 3_000)], for: fixture.home + "/Pictures/photo0000.jpg")
        let scheduler = tab.metadata
        scheduler.update(visible: Array(ids[0..<3]), prefetch: Array(ids[3..<6]))
        #expect(scheduler.loadsStarted == 0, "no column needs extended values yet")
        scheduler.setColumns([.name, .dimensions])
        #expect(scheduler.valueKeys == [.dimensions])
        #expect(scheduler.loadsStarted == 6)
        #expect(scheduler.inFlightCount == 6)
        try await eventuallyOnMain { scheduler.inFlightCount == 0 }
        #expect(loadedPaths(fixture) == Set(ids[0..<6].map(\.rawValue)))
        let directory = try #require(tab.directory)
        #expect(directory.extendedValues.loadedKeys(of: ids[0]).contains(.dimensions))
        #expect(directory.extendedValues.loadedKeys(of: ids[1]).contains(.dimensions), "missing values are stored as known-absent")

        scheduler.refresh()
        #expect(scheduler.loadsStarted == 6, "loaded values are not read again")
    }

    @Test func concurrencyIsLimitedAndTheRestFollows() async throws {
        let (fixture, tab, ids) = try await setup(count: 30)
        let scheduler = tab.metadata
        scheduler.setColumns([.dimensions])
        scheduler.update(visible: Array(ids[0..<20]))
        #expect(scheduler.loadsStarted == 8, "min(4, resources) × 2 jobs at once")
        try await eventuallyOnMain { scheduler.loadsStarted == 20 && scheduler.inFlightCount == 0 }
        #expect(loadedPaths(fixture) == Set(ids[0..<20].map(\.rawValue)))
    }

    @Test func prefetchPausesUnderResourcePressure() async throws {
        let (fixture, tab, ids) = try await setup(count: 10)
        fixture.app.resources.handle(lowPowerMode: true)
        let scheduler = tab.metadata
        scheduler.setColumns([.dimensions])
        scheduler.update(visible: [ids[0]], prefetch: Array(ids[1..<5]))
        #expect(scheduler.loadsStarted == 1)
        fixture.app.resources.handle(lowPowerMode: false)
        scheduler.refresh()
        #expect(scheduler.loadsStarted == 5)
    }

    @Test func networkFoldersWaitForTheScrollPauseAndSkipThePrefetch() async throws {
        let (fixture, tab, ids) = try await setup(count: 10, network: true)
        let scheduler = tab.metadata
        #expect(tab.directory?.usesNetworkPolicy == true)
        scheduler.setLiveScrolling(true)
        scheduler.setColumns([.dimensions])
        scheduler.update(visible: Array(ids[0..<2]), prefetch: Array(ids[2..<6]))
        #expect(scheduler.loadsStarted == 0)
        scheduler.setLiveScrolling(false)
        fixture.scheduler.advance(by: 0.1)
        #expect(scheduler.loadsStarted == 0)
        fixture.scheduler.advance(by: 0.1)
        #expect(scheduler.loadsStarted == 2)
    }

    @Test func networkFoldersSkipContentColumnsWhenTheSettingIsOff() async throws {
        let (fixture, tab, _) = try await setup(count: 2, network: true)
        try await fixture.set(false, for: AppSettings.Keys.viewNetworkReadContentsForColumns)
        tab.metadata.setColumns([.dimensions, .tags])
        #expect(tab.metadata.valueKeys.isEmpty)
        #expect(tab.metadata.detailKeys.contains(.tags))
    }

    @Test func detailColumnsReadT2Details() async throws {
        let (fixture, tab, ids) = try await setup(count: 3)
        fixture.fileSystem.resetCounters()
        tab.metadata.setColumns([.tags])
        tab.metadata.update(visible: ids)
        try await eventuallyOnMain { tab.metadata.inFlightCount == 0 && tab.metadata.loadsStarted == 3 }
        #expect(fixture.fileSystem.callCount("details") == 3)
        tab.metadata.refresh()
        #expect(tab.metadata.loadsStarted == 3)
        tab.metadata.invalidate([ids[0]])
        tab.metadata.refresh()
        #expect(tab.metadata.loadsStarted == 4, "changed items are read again")
    }

    // MARK: Arrangements

    @Test func arrangementsReadEveryItemWithProgress() async throws {
        let (fixture, tab, ids) = try await setup(count: 450)
        let scheduler = tab.metadata
        #expect(await scheduler.prepareArrangement(by: .dimensions))
        #expect(scheduler.readingProgress == nil)
        let directory = try #require(tab.directory)
        #expect(ids.allSatisfy { directory.extendedValues.loadedKeys(of: $0).contains(.dimensions) })
        #expect(fixture.dialogs.calls.isEmpty, "local folders never ask")
        #expect(await scheduler.prepareArrangement(by: .name), "basic properties need no read")
    }

    @Test func largeNetworkFoldersAskFirst() async throws {
        let (fixture, tab, _) = try await setup(count: MetadataScheduler.confirmationThreshold + 1, network: true)
        fixture.dialogs.metadataReadConfirmed = false
        #expect(await tab.metadata.prepareArrangement(by: .dimensions) == false)
        guard case .confirmMetadataRead(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation, got \(fixture.dialogs.callNames)")
            return
        }
        #expect(request.itemCount == 1_001)
        #expect(request.volumeName == "server")
        #expect(fixture.fakes.metadata.loadCalls.isEmpty)
    }

    @Test func progressTexts() {
        let progress = MetadataReadingProgress(property: .dimensions, completed: 1_200, total: 4_812)
        #expect(abs(progress.fraction - 1_200.0 / 4_812.0) < 0.000_1)
        #expect(MetadataReadingProgress(property: .dimensions, completed: 0, total: 0).fraction == 1)
        LocalizationOverride.withLanguage("en") {
            #expect(progress.text == "Reading details for 4,812 items…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(progress.text == "Details für 4.812 Objekte werden gelesen\u{00A0}…")
        }
    }
}
