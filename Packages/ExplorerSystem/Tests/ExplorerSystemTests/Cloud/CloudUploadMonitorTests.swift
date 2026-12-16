import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// OPS-G025: post-copy upload monitoring with a manual clock.
@Suite(.timeLimit(.minutes(3)))
struct CloudUploadMonitorTests {
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    static let root = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    static let report = root.appendingPathComponent("Report.docx")
    static let photos = root.appendingPathComponent("Photos", isDirectory: true)

    struct Harness {
        let access = DeviceFakeCloudAccess()
        let clock = DeviceManualClock()
        let monitor: CloudUploadMonitor

        init() {
            monitor = CloudUploadMonitor(access: access, detector: CloudProviderDetector(homeDirectory: CloudUploadMonitorTests.home), clock: clock)
            access.set(CloudResourceSnapshot(name: "Report.docx", isUploaded: false, isUploading: true), at: CloudUploadMonitorTests.report)
            access.set(CloudResourceSnapshot(name: "Photos", isUploaded: false, isUploading: true), at: CloudUploadMonitorTests.photos)
        }

        /// Advances the clock to the next poll and waits until it ran.
        func poll(after interval: Duration, events: DeviceStreamCollector<CloudUploadEvent>) async throws {
            let before = events.elements.count
            try await clock.waitForSleepers()
            clock.advance(by: interval)
            try await eventually { events.elements.count > before }
        }
    }

    @Test func pollsEveryFiveSecondsBackingOffToSixty() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.monitor.events())
        let job = await harness.monitor.watch([Self.report, Self.photos])
        #expect(await harness.monitor.watchedJobs == [job])
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .seconds(4))
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.access.reads.isEmpty, "the first poll comes after 5 s")
        harness.clock.advance(by: .seconds(1))
        try await eventually { events.elements.count == 1 }
        #expect(events.elements.first == .pending(job: job, items: [Self.report, Self.photos]))
        #expect(harness.access.reads.count == 2, "only the top-level items are polled")
        for interval in [10, 20, 40, 60, 60] {
            try await harness.clock.waitForSleepers()
            harness.clock.advance(by: .seconds(interval - 1))
            try await Task.sleep(for: .milliseconds(20))
            let count = events.elements.count
            harness.clock.advance(by: .seconds(1))
            try await eventually { events.elements.count == count + 1 }
        }
        await harness.monitor.stop(job)
    }

    @Test func stopsWhenEverythingIsUploaded() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.monitor.events())
        let job = await harness.monitor.watch([Self.report, Self.photos])
        try await harness.poll(after: .seconds(5), events: events)
        harness.access.update(Self.report) { $0.isUploaded = true; $0.isUploading = false }
        try await harness.poll(after: .seconds(10), events: events)
        #expect(events.elements.last == .pending(job: job, items: [Self.photos]))
        harness.access.update(Self.photos) { $0.isUploaded = true; $0.isUploading = false }
        try await harness.poll(after: .seconds(20), events: events)
        #expect(events.elements.last == .finished(job: job, allUploaded: true))
        #expect(await harness.monitor.watchedJobs.isEmpty)
        try await eventually { harness.clock.sleeperCount == 0 }
    }

    @Test func stopsAfterThirtyMinutes() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.monitor.events())
        let job = await harness.monitor.watch([Self.report])
        var elapsed: Duration = .zero
        var interval: Duration = .seconds(5)
        while elapsed < .seconds(30 * 60) {
            try await harness.poll(after: interval, events: events)
            elapsed += interval
            interval = min(interval * 2, .seconds(60))
            if case .finished = events.elements.last { break }
        }
        #expect(events.elements.last == .finished(job: job, allUploaded: false))
        #expect(elapsed >= CloudUploadMonitor.maximumDuration)
        #expect(elapsed < CloudUploadMonitor.maximumDuration + .seconds(61))
    }

    @Test func stopAllEndsEveryWatchAtQuit() async throws {
        let harness = Harness()
        let events = DeviceStreamCollector(harness.monitor.events())
        let first = await harness.monitor.watch([Self.report])
        let second = await harness.monitor.watch([Self.photos])
        await harness.monitor.stopAll()
        #expect(await harness.monitor.watchedJobs.isEmpty)
        try await eventually { events.elements.count == 2 }
        #expect(Set(events.elements) == [.finished(job: first, allUploaded: false), .finished(job: second, allUploaded: false)])
        await harness.monitor.stop(UUID())
    }

    @Test func itemsOutsideCloudFoldersAreNotWatched() async {
        let harness = Harness()
        let job = await harness.monitor.watch([URL(fileURLWithPath: "/Users/alex/Desktop/a.txt")])
        #expect(await harness.monitor.watchedJobs.isEmpty)
        #expect(!job.uuidString.isEmpty)
    }

    @Test func aQuotaErrorIsReportedOnceWithManageStorage() async throws {
        let harness = Harness()
        harness.access.update(Self.report) {
            $0.uploadingError = "Your iCloud storage is full."
            $0.uploadingErrorCode = CloudUploadMonitor.iCloudQuotaErrorCode
        }
        let events = DeviceStreamCollector(harness.monitor.events())
        let job = await harness.monitor.watch([Self.report, Self.photos])
        try await harness.poll(after: .seconds(5), events: events)
        let failure = CloudUploadFailure(url: Self.report, message: "Your iCloud storage is full.", isQuotaExceeded: true)
        #expect(events.elements.contains(.failed(job: job, failures: [failure])))
        try await harness.poll(after: .seconds(10), events: events)
        #expect(events.elements.filter { if case .failed = $0 { true } else { false } }.count == 1, "a failure is reported once")
        harness.access.update(Self.photos) { $0.isUploaded = true; $0.isUploading = false }
        try await harness.poll(after: .seconds(20), events: events)
        #expect(events.elements.last == .finished(job: job, allUploaded: false), "the job finished with a failed item")

        let notification = LocalizationOverride.withLanguage("en") {
            CloudUploadMonitor.failureNotification(job: job, failures: [failure], providerName: "iCloud Drive")
        }
        #expect(notification.title == "1 item couldn’t be uploaded")
        #expect(notification.body == "iCloud Drive reported an error while uploading.")
        #expect(notification.actions.map(\.title) == ["Show", "Manage Storage…"])
        let german = LocalizationOverride.withLanguage("de") {
            CloudUploadMonitor.failureNotification(job: job, failures: [failure, failure], providerName: "iCloud Drive")
        }
        #expect(german.title == "2 Objekte konnten nicht hochgeladen werden")
        #expect(german.actions.map(\.title) == ["Anzeigen", "Speicher verwalten\u{00A0}…"])
        let other = CloudUploadFailure(url: Self.report, message: "Server error", isQuotaExceeded: false)
        #expect(CloudUploadMonitor.failureNotification(job: job, failures: [other], providerName: "OneDrive").actions.count == 1)
    }

    @Test func excludedItemsAreNotWaitedFor() async throws {
        let harness = Harness()
        harness.access.update(Self.report) { $0.isExcludedFromSync = true }
        harness.access.update(Self.photos) { $0.isUploaded = true; $0.isUploading = false }
        let events = DeviceStreamCollector(harness.monitor.events())
        let job = await harness.monitor.watch([Self.report, Self.photos])
        try await harness.poll(after: .seconds(5), events: events)
        #expect(events.elements.last == .finished(job: job, allUploaded: true))
    }

    @Test func fileProviderQuotaErrorsCount() {
        #expect(CloudUploadMonitor.fileProviderQuotaErrorCode == -1003)
        #expect(CloudUploadMonitor.iCloudQuotaErrorCode == 4354)
        #expect(LocalizationOverride.withLanguage("en") { CloudUploadMonitor.failureSummary(count: 3) } == "3 items couldn’t be uploaded")
    }
}
