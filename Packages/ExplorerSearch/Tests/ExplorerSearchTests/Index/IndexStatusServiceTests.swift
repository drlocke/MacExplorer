import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// Spotlight index facts (SRCH-022, SRCH-100, SRCH-101, SRCH-103).
@Suite(.timeLimit(.minutes(3)))
struct IndexStatusServiceTests {
    static let outputs: [(String, IndexStatus)] = [
        ("/:\n\tIndexing enabled. \n", .enabled),
        ("/Volumes/USB:\n\tIndexing disabled.\n", .disabled),
        ("/Volumes/USB:\n\tIndexing and searching disabled.\n", .disabled),
        ("/Volumes/Image:\n\tNo index.\n", .disabled),
        ("/Volumes/Share:\n\tServer search enabled.\n", .serverSearch),
        ("/Users/alex/Dev:\n\tError: unknown indexing state.\n", .unknown),
        ("", .unknown),
    ]

    @Test(arguments: outputs)
    func parsesMdutilOutput(_ output: String, _ expected: IndexStatus) {
        #expect(IndexStatusService.parseMdutilStatus(output) == expected)
    }

    @Test func statusIsCachedPerVolumeAndInvalidated() async throws {
        let runner = FakeProcessRunner { request in
            ProcessResult(exitStatus: 0, standardOutput: Data("\(request.arguments.last ?? ""):\n\tIndexing enabled.\n".utf8))
        }
        let service = IndexStatusService(runner: runner, spotlight: FakeSpotlightRunner())
        let volume = try TemporaryDirectory()
        #expect(await service.status(ofVolumeAt: volume.url) == .enabled)
        #expect(await service.status(ofVolumeAt: volume.url) == .enabled)
        #expect(runner.requests.count == 1)
        #expect(runner.requests.first?.executable.path == "/usr/bin/mdutil")
        #expect(runner.requests.first?.arguments == ["-s", SearchPaths.path(of: volume.url)])
        await service.invalidate(volumeAt: volume.url)
        _ = await service.status(ofVolumeAt: volume.url)
        #expect(runner.requests.count == 2)
        await service.invalidateAll()
        _ = await service.status(ofVolumeAt: volume.url)
        #expect(runner.requests.count == 3)
    }

    @Test func neverIndexMarkerDisablesAVolume() async throws {
        let volume = try TemporaryDirectory()
        try volume.createFile(".metadata_never_index")
        let runner = FakeProcessRunner { _ in ProcessResult(exitStatus: 0, standardOutput: Data("Indexing enabled.".utf8)) }
        let service = IndexStatusService(runner: runner, spotlight: FakeSpotlightRunner())
        #expect(await service.status(ofVolumeAt: volume.url) == .disabled)
        #expect(runner.requests.isEmpty)
    }

    @Test func toolFailuresAreUnknown() async throws {
        let failing = FakeProcessRunner { _ in ProcessResult(exitStatus: 1, standardError: Data("mdutil: unknown".utf8)) }
        #expect(await IndexStatusService(runner: failing, spotlight: FakeSpotlightRunner()).status(ofVolumeAt: URL(fileURLWithPath: "/nonexistent")) == .unknown)
    }

    @Test func folderProbe() async throws {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        let found = FakeSpotlightRunner { request in
            .init(results: [SpotlightResult(url: URL(fileURLWithPath: "/Users/alex/Documents"))])
        }
        let service = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: found)
        #expect(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Documents"), homeDirectory: home))
        #expect(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Documents"), homeDirectory: home))
        #expect(found.requests.count == 1)
        // The index cannot compare kMDItemPath (SpotlightIntegrationTests): the name in the parent.
        if case .queryString(let query)? = found.requests.first?.predicate { #expect(query == #"kMDItemFSName == "Documents""#) }
        #expect(found.requests.first?.scopes == [.folder(URL(fileURLWithPath: "/Users/alex", isDirectory: true))])
        // A same-named folder deeper in the parent does not count.
        let deeper = FakeSpotlightRunner { _ in .init(results: [SpotlightResult(url: URL(fileURLWithPath: "/Users/alex/Projects/Documents"))]) }
        let deeperService = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: deeper)
        #expect(!(await deeperService.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Documents"), homeDirectory: home)))
        #expect(!(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Library/Mail"), homeDirectory: home)))
        #expect(!(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Build.noindex"), homeDirectory: home)))
        let missing = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: FakeSpotlightRunner())
        #expect(!(await missing.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Excluded"), homeDirectory: home)))
    }

    @Test func temporaryFoldersAreNeverIndexed() async {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        let found = FakeSpotlightRunner { _ in .init(results: [SpotlightResult(url: URL(fileURLWithPath: "/tmp/x"))]) }
        let service = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: found)
        for path in ["/private/var/folders/y7/abc/T/Documents", "/var/folders/y7/abc/T", "/tmp/build", "/private/tmp", "/var/tmp/cache"] {
            #expect(!(await service.isFolderIndexed(URL(fileURLWithPath: path), homeDirectory: home)), "\(path)")
        }
        #expect(found.requests.isEmpty, "temporary folders need no query")
        #expect(!SearchPaths.isTemporary("/private/variables"))
        #expect(!SearchPaths.isTemporary("/Users/alex/tmp"))
    }

    @Test func aStuckFolderProbeCountsAsNotIndexedAndIsAskedAgain() async throws {
        let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
        let silent = SilentSpotlightRunner()
        let service = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: silent,
                                         folderProbeTimeout: .milliseconds(200))
        let start = ContinuousClock.now
        #expect(!(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Documents"), homeDirectory: home)))
        #expect(ContinuousClock.now - start < .seconds(10))
        #expect(!(await service.isFolderIndexed(URL(fileURLWithPath: "/Users/alex/Documents"), homeDirectory: home)))
        #expect(silent.requests.count == 2, "a timed-out probe is not cached")
    }

    @Test func indexingProbe() async throws {
        // SRCH-100: the hint appears when the probe file is not found in time (fake query).
        let directory = try TemporaryDirectory()
        let appears = FakeSpotlightRunner { request in
            .init(results: [SpotlightResult(url: directory.url("probe.txt"))])
        }
        let upToDate = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: appears, probeDirectory: directory.url("Probe"), probeTimeout: .seconds(5))
        #expect(await upToDate.probeIndexing() == .upToDate)
        let never = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: FakeSpotlightRunner(), probeDirectory: directory.url("Probe2"), probeTimeout: .milliseconds(200))
        #expect(await never.probeIndexing() == .mayStillBeIndexing)
        // The probe file is removed again.
        #expect((try? FileManager.default.contentsOfDirectory(atPath: directory.url("Probe2").path))?.isEmpty == true)
        let unwritable = IndexStatusService(runner: FakeProcessRunner { _ in ProcessResult(exitStatus: 0) }, spotlight: FakeSpotlightRunner(), probeDirectory: URL(fileURLWithPath: "/System/IndexProbe"))
        #expect(await unwritable.probeIndexing() == .unavailable)
        #expect(IndexStatusService.defaultProbeDirectory.path.hasSuffix("Library/Caches/de.macexplorer.MacExplorer/IndexProbe"))
    }

    @Test func privilegedRequests() {
        // SRCH-022, SRCH-103: run by ExplorerOperations' PrivilegedExecutor after confirmation.
        let volume = URL(fileURLWithPath: "/Volumes/USB", isDirectory: true)
        #expect(IndexStatusService.turnOnIndexingRequest(for: volume).arguments == ["-i", "on", "/Volumes/USB"])
        #expect(IndexStatusService.rebuildIndexRequest(for: volume).arguments == ["-E", "/Volumes/USB"])
        #expect(IndexStatusService.rebuildIndexRequest(for: volume).executable.path == "/usr/bin/mdutil")
    }

    @Test func localizedTexts() {
        LocalizationOverride.withLanguage("en") {
            #expect(IndexStatus.enabled.localizedTitle == "Indexing on")
            #expect(IndexStatus.disabled.localizedTitle == "Indexing off")
            #expect(IndexStatus.serverSearch.localizedTitle == "Server search")
            #expect(IndexStatus.unknown.localizedTitle == "Unknown")
            let confirmation = IndexStatusService.rebuildConfirmation(volumeName: "USB")
            #expect(confirmation.message == "Rebuilding the index can take a long time. Searches might be incomplete until it finishes.")
            #expect(confirmation.confirmTitle == "Rebuild")
            #expect(confirmation.title == "Rebuild the Spotlight index for “USB”?")
            #expect(IndexStatusService.mayStillBeIndexingHint == "Spotlight may still be indexing; results can be incomplete.")
            #expect(IndexStatusService.indexingModelExplanation.contains("Spotlight"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(IndexStatus.enabled.localizedTitle == "Indizierung ein")
            #expect(IndexStatus.disabled.localizedTitle == "Indizierung aus")
            #expect(IndexStatus.serverSearch.localizedTitle == "Serversuche")
            #expect(IndexStatus.unknown.localizedTitle == "Unbekannt")
            let confirmation = IndexStatusService.rebuildConfirmation(volumeName: "USB")
            #expect(confirmation.message == "Das Neuerstellen des Index kann lange dauern. Bis dahin sind Suchergebnisse möglicherweise unvollständig.")
            #expect(confirmation.cancelTitle == "Abbrechen")
            #expect(IndexStatusService.mayStillBeIndexingHint == "Spotlight indiziert möglicherweise noch; Ergebnisse können unvollständig sein.")
            #expect(IndexStatusService.indexingModelExplanation.contains("Windows-Suche"))
        }
    }

    @Test func mountedVolumesOfThisMac() async {
        let runner = FakeProcessRunner { _ in ProcessResult(exitStatus: 0, standardOutput: Data("Indexing enabled.".utf8)) }
        let volumes = await MountedVolumeProvider(indexStatus: IndexStatusService(runner: runner, spotlight: FakeSpotlightRunner())).volumes()
        #expect(volumes.contains { $0.isBootVolume })
        #expect(!volumes.contains { $0.isSystemVolumeGroupMember })
    }
}

/// Background work pauses (SRCH-105).
@Suite(.timeLimit(.minutes(3)))
struct BackgroundWorkSchedulerTests {
    @Test func pauseRules() {
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState()) == nil)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(isLowPowerModeEnabled: true)) == .lowPowerMode)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(isOnBattery: true, batteryLevel: 0.19)) == .lowBattery)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(isOnBattery: true, batteryLevel: 0.2)) == nil)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(isOnBattery: false, batteryLevel: 0.05)) == nil)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(thermalState: .serious)) == .thermalPressure)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(thermalState: .critical)) == .thermalPressure)
        #expect(BackgroundWorkScheduler.pauseReason(for: PowerState(thermalState: .fair)) == nil)
    }

    @Test func waitsUntilConditionsClear() async throws {
        let provider = FakePowerStateProvider(PowerState(isLowPowerModeEnabled: true))
        let scheduler = BackgroundWorkScheduler(provider: provider, pollInterval: .milliseconds(20))
        #expect(!scheduler.isAllowed)
        let clock = ContinuousClock()
        let start = clock.now
        let task = Task { try await scheduler.waitUntilAllowed() }
        try await Task.sleep(for: .milliseconds(100))
        provider.set(PowerState())
        try await task.value
        #expect(clock.now - start >= .milliseconds(100))
        #expect(scheduler.isAllowed)
    }

    @Test func cancellationEndsTheWait() async throws {
        let scheduler = BackgroundWorkScheduler(provider: FakePowerStateProvider(PowerState(thermalState: .critical)), pollInterval: .milliseconds(20))
        let task = Task { try await scheduler.waitUntilAllowed() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func systemStateIsReadable() {
        let state = SystemPowerStateProvider().currentState()
        #expect(state.batteryLevel.map { (0...1).contains($0) } ?? true)
    }
}
