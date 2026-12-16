import CoreGraphics
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// VIEW-100, VIEW-157, VIEW-158, VIEWS-G284: scheduling, de-duplication, cancellation,
/// priorities, concurrency, policy.
@Suite(.timeLimit(.minutes(3)))
struct ThumbnailServiceTests {
    static func service(_ generator: FakeThumbnailGenerator, local: Int = 4, network: Int = 2, pause: Duration = .milliseconds(150),
                        conditions: PreviewSystemConditions = .testing(), policy: ThumbnailPolicy = ThumbnailPolicy()) -> ThumbnailService {
        ThumbnailService(
            configuration: ThumbnailService.Configuration(cacheByteLimit: 64 << 20, localConcurrency: local, networkConcurrencyPerVolume: network,
                                                          liveScrollPause: pause, sizeRetirementDelay: .milliseconds(200)),
            generator: generator, conditions: conditions, policy: policy
        )
    }

    static func request(_ index: Int, priority: ThumbnailPriority = .visible, volume: VolumeClass = .localFast, volumeID: String? = nil,
                        pointSize: CGFloat = 48, modified: Double = 0) -> ThumbnailRequest {
        ThumbnailRequest(url: URL(fileURLWithPath: "/tmp/fixture-\(index).jpg"), contentType: .jpeg,
                         modificationDate: Date(timeIntervalSince1970: modified), fileSize: 100, pointSize: pointSize, scale: 2,
                         priority: priority, volumeClass: volume, volumeID: volumeID)
    }

    @Test func producesAThumbnailAndCachesIt() async {
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        let outcome = await service.thumbnail(for: Self.request(1))
        #expect(outcome.image?.cgImage.width == 96)
        let again = await service.thumbnail(for: Self.request(1))
        #expect(again.image != nil)
        #expect(generator.callCount == 1)
        let stats = await service.statistics
        #expect(stats.cacheHits == 1)
        #expect(service.cachedThumbnail(for: Self.request(1)) != nil)
    }

    @Test func concurrentRequestsForTheSameKeyShareOneJob() async {
        let generator = FakeThumbnailGenerator(delay: .milliseconds(100))
        let service = Self.service(generator)
        async let first = service.thumbnail(for: Self.request(7))
        async let second = service.thumbnail(for: Self.request(7))
        async let third = service.thumbnail(for: Self.request(7))
        let results = await [first, second, third]
        #expect(results.allSatisfy { $0.image != nil })
        #expect(generator.callCount == 1)
        #expect(await service.statistics.joined == 2)
    }

    @Test func alwaysShowIconsIssuesNoRequests() async {
        // VIEW-100: 0 thumbnail requests while the setting is on.
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator, policy: ThumbnailPolicy(alwaysShowIcons: true))
        for index in 0..<500 {
            let outcome = await service.thumbnail(for: Self.request(index))
            #expect(outcome == .unavailable(.alwaysShowIcons))
        }
        #expect(generator.callCount == 0)
        #expect(await service.statistics.vetoed == 500)
        #expect(service.cachedThumbnail(for: Self.request(1)) == nil)
    }

    @Test func networkThumbnailsOffShowsIconsOnlyThere() async {
        // VIEW-158: "Show thumbnails" off for network volumes; local folders keep thumbnails.
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator, policy: ThumbnailPolicy(networkThumbnails: false))
        let network = await service.thumbnail(for: Self.request(1, volume: .network, volumeID: "/Volumes/share"))
        let local = await service.thumbnail(for: Self.request(2))
        #expect(network == .unavailable(.networkThumbnailsOff))
        #expect(local.image != nil)
        #expect(generator.callCount == 1)
    }

    @Test func turningOnAlwaysShowIconsCancelsQueuedJobs() async throws {
        let generator = FakeThumbnailGenerator(delay: .milliseconds(300))
        let service = Self.service(generator, local: 1)
        let tasks = (0..<5).map { index in Task { await service.thumbnail(for: Self.request(index)) } }
        try await eventually { await service.pendingJobCount == 5 }
        await service.setPolicy(ThumbnailPolicy(alwaysShowIcons: true))
        var cancelled = 0
        for task in tasks where await task.value == .unavailable(.cancelled) { cancelled += 1 }
        #expect(cancelled == 5)
    }

    @Test func visibleRequestsRunBeforePrefetch() async throws {
        let generator = FakeThumbnailGenerator(delay: .milliseconds(400))
        let service = Self.service(generator, local: 1)
        let blocker = Task { await service.thumbnail(for: Self.request(0)) }
        try await eventually { generator.callCount == 1 }
        let prefetch = Task { await service.thumbnail(for: Self.request(1, priority: .prefetch)) }
        try await eventually { await service.pendingJobCount >= 2 }
        let visible = Task { await service.thumbnail(for: Self.request(2, priority: .visible)) }
        try await eventually { await service.pendingJobCount >= 3 }
        _ = await [blocker.value, prefetch.value, visible.value]
        let order = generator.calls.map(\.url.lastPathComponent)
        #expect(order == ["fixture-0.jpg", "fixture-2.jpg", "fixture-1.jpg"])
    }

    @Test func cancellingTheRequesterCancelsTheJob() async throws {
        let generator = FakeThumbnailGenerator(delay: .seconds(5))
        let service = Self.service(generator)
        let task = Task { await service.thumbnail(for: Self.request(1)) }
        try await eventually { generator.callCount == 1 }
        task.cancel()
        #expect(await task.value == .unavailable(.cancelled))
        try await eventually { await service.pendingJobCount == 0 }
        #expect(await service.statistics.cancelled == 1)
    }

    @Test func scrollingPastItemsCancelsRowsThatLeftTheWindow() async throws {
        // VIEW-157: cancellation counter > 0, completed ≤ visible + prefetch.
        let generator = FakeThumbnailGenerator(delay: .milliseconds(20))
        let service = Self.service(generator, local: 2)
        let tasks = (0..<1_000).map { index in Task { await service.thumbnail(for: Self.request(index, priority: index < 20 ? .visible : .prefetch)) } }
        try await eventually { await service.pendingJobCount >= 900 }
        let visible = Set((990..<1_000).map { Self.request($0).itemID })
        let prefetch = Set((980..<990).map { Self.request($0).itemID })
        await service.reprioritize(visible: visible, prefetch: prefetch)
        for task in tasks { _ = await task.value }
        let stats = await service.statistics
        #expect(stats.cancelled > 0)
        #expect(stats.completed <= 20 + 20 + 2 + 2)
    }

    @Test func localConcurrencyFollowsTheConfiguration() async {
        let generator = FakeThumbnailGenerator(delay: .milliseconds(20))
        let service = Self.service(generator, local: 3)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<30 { group.addTask { _ = await service.thumbnail(for: Self.request(index)) } }
        }
        #expect(generator.peakConcurrency <= 3)
        #expect(await service.statistics.peakConcurrency == generator.peakConcurrency)
    }

    @Test func networkVolumesRunAtMostTwoJobsPerVolume() async {
        // VIEW-158: at most 2 concurrent jobs per network volume.
        let generator = FakeThumbnailGenerator(delay: .milliseconds(20))
        let service = Self.service(generator, local: 8)
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask { _ = await service.thumbnail(for: Self.request(index, volume: .network, volumeID: "/Volumes/A")) }
                group.addTask { _ = await service.thumbnail(for: Self.request(100 + index, volume: .network, volumeID: "/Volumes/B")) }
            }
        }
        #expect(generator.peak(forVolume: "/Volumes/A") <= 2)
        #expect(generator.peak(forVolume: "/Volumes/B") <= 2)
        #expect(await service.statistics.peakNetworkConcurrencyPerVolume <= 2)
    }

    @Test func networkJobsWaitUntilScrollingPaused() async throws {
        // VIEW-158: none starts during live scrolling until 150 ms after it stops.
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator, pause: .milliseconds(150))
        await service.setLiveScrolling(true)
        let task = Task { await service.thumbnail(for: Self.request(1, volume: .network, volumeID: "/Volumes/A")) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(generator.callCount == 0)
        let stopped = ContinuousClock.now
        await service.setLiveScrolling(false)
        _ = await task.value
        #expect(generator.callCount == 1)
        #expect(ContinuousClock.now - stopped >= .milliseconds(140))
        // Local volumes are not delayed by scrolling.
        await service.setLiveScrolling(true)
        _ = await service.thumbnail(for: Self.request(2))
        #expect(generator.callCount == 2)
    }

    @Test func networkVolumesGenerateOnlyVisibleItems() async throws {
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        let prefetch = Task { await service.thumbnail(for: Self.request(1, priority: .prefetch, volume: .network, volumeID: "/Volumes/A")) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(generator.callCount == 0)
        prefetch.cancel()
        #expect(await prefetch.value == .unavailable(.cancelled))
    }

    @Test func thermalPressureDropsConcurrencyToOne() async {
        // VIEWS-G284: thermal state serious or above → concurrency 1.
        let generator = FakeThumbnailGenerator(delay: .milliseconds(10))
        let service = Self.service(generator, local: 8, conditions: .testing(thermal: .serious))
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<10 { group.addTask { _ = await service.thumbnail(for: Self.request(index)) } }
        }
        #expect(generator.peakConcurrency == 1)
    }

    @Test func changedFilesGetANewThumbnail() async {
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        _ = await service.thumbnail(for: Self.request(1, modified: 1))
        _ = await service.thumbnail(for: Self.request(1, modified: 2))
        #expect(generator.callCount == 2)
        await service.invalidate(Self.request(1).url)
        #expect(service.cache.keys(for: Self.request(1).itemID).isEmpty)
        _ = await service.thumbnail(for: Self.request(1, modified: 2))
        #expect(generator.callCount == 3)
    }

    @Test func formatsWithoutThumbnailsAreRememberedNotRetried() async {
        let generator = FakeThumbnailGenerator { _ in throw ThumbnailGenerationError.noThumbnail }
        let service = Self.service(generator)
        #expect(await service.thumbnail(for: Self.request(1)) == .unavailable(.noThumbnail))
        #expect(await service.thumbnail(for: Self.request(1)) == .unavailable(.noThumbnail))
        #expect(generator.callCount == 1)
        #expect(await service.statistics.negativeHits == 1)
    }

    @Test func cloudOnlyOutcomeAsksForTheCloudBadge() async {
        let generator = FakeThumbnailGenerator { _ in throw ThumbnailGenerationError.cloudOnly }
        let service = Self.service(generator)
        let outcome = await service.thumbnail(for: Self.request(1))
        #expect(outcome.showsCloudBadge)
    }

    @Test func clearCacheReportsZeroUse() async {
        // VIEW-157: [Clear Thumbnail Cache] sets the reported use to 0.
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        for index in 0..<10 { _ = await service.thumbnail(for: Self.request(index)) }
        #expect(service.cacheUsage.bytes > 0)
        await service.clearCache()
        #expect(service.cacheUsage.bytes == 0)
        #expect(service.cacheUsage.count == 0)
    }

    @Test func memoryPressureTrimsTheCache() async {
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        for index in 0..<20 { _ = await service.thumbnail(for: Self.request(index, pointSize: 256)) }
        let before = service.cacheUsage.bytes
        await service.handleMemoryPressure(.warning)
        #expect(service.cacheUsage.bytes <= service.cacheUsage.limit / 2)
        #expect(service.cacheUsage.bytes <= before)
        await service.handleMemoryPressure(.critical, visibleItems: [Self.request(3).itemID])
        #expect(service.cacheUsage.count <= 1)
    }

    @Test func zoomChangeDropsTheOtherSizeAfterTheDelay() async throws {
        // VIEWS-G282: zooming from 96 to 256 pt drops the 96 pt entries after the delay.
        let generator = FakeThumbnailGenerator()
        let service = Self.service(generator)
        _ = await service.thumbnail(for: Self.request(1, pointSize: 96))
        _ = await service.thumbnail(for: Self.request(1, pointSize: 256))
        try await eventually(timeout: .seconds(3)) { service.cache.keys(for: Self.request(1).itemID).map(\.pixelSize) == [512] }
    }

    @Test func policyVetoesFolderPreviewsOnNetworkVolumes() {
        let policy = ThumbnailPolicy()
        #expect(policy.allowsFolderPreviews(on: .localFast))
        #expect(!policy.allowsFolderPreviews(on: .network))
        #expect(!policy.allowsFolderPreviews(on: .localSlow))
        #expect(ThumbnailPolicy(networkFolderPreviews: true).allowsFolderPreviews(on: .network))
        #expect(!ThumbnailPolicy(alwaysShowIcons: true).allowsFolderPreviews(on: .localFast))
        #expect(!ThumbnailPolicy(folderContentPreviews: false).allowsFolderPreviews(on: .localFast))
    }

    @Test func policyFromSettingsUsesTheDefaults() {
        let policy = ThumbnailPolicy(settings: AppSettings())
        #expect(!policy.alwaysShowIcons)
        #expect(policy.networkThumbnails)
        #expect(policy.folderContentPreviews)
        #expect(!policy.networkFolderPreviews)
    }

    @Test func requestFromAFileItemCarriesTheCacheIdentity() {
        let item = FileItem(url: URL(fileURLWithPath: "/tmp/a.png"), kind: .file, contentType: .png, size: 10,
                            dateModified: Date(timeIntervalSince1970: 5), flags: [.dataless])
        let request = ThumbnailRequest(item: item, pointSize: 96, scale: 2)
        #expect(request.isDataless)
        #expect(request.pixelSize == 192)
        #expect(request.key.itemID == item.id)
        #expect(request.key.modificationDate == item.dateModified)
        #expect(request.key.fileSize == 10)
        #expect(request.key.style == .bare)
        let volume = VolumeInfo(mountPoint: URL(fileURLWithPath: "/Volumes/nas"), name: "nas", fileSystemType: "smbfs", isLocal: false, volumeClass: .network)
        let networkRequest = ThumbnailRequest(item: item, pointSize: 96, scale: 2, volume: volume)
        #expect(networkRequest.usesNetworkPolicy)
        #expect(networkRequest.volumeID == "/Volumes/nas")
    }

    @Test func stylesFollowTheContentType() {
        #expect(ThumbnailStyle.automatic.resolved(for: .jpeg) == .bare)
        #expect(ThumbnailStyle.automatic.resolved(for: .mpeg4Movie) == .bare)
        #expect(ThumbnailStyle.automatic.resolved(for: .pdf) == .document)
        #expect(ThumbnailStyle.automatic.resolved(for: .plainText) == .document)
        #expect(ThumbnailStyle.document.resolved(for: .jpeg) == .document)
    }

    @Test(arguments: [(5.0, "0:05"), (192.0, "3:12"), (3723.0, "1:02:03"), (0.0, "0:00"), (59.6, "1:00")])
    func durationBadgeText(seconds: Double, text: String) {
        #expect(MediaDurationFormatter.string(seconds: seconds) == text)
    }
}
