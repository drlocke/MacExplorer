import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// Large-folder budgets of VIEW-205 (plan §4.9) with generated fixtures; the Debug tolerance
/// factor is `TestFiles.timeFactor`. `MACEXPLORER_SKIP_LARGE_FIXTURES` skips the 100 000-item
/// fixture (creating and deleting it takes about 25 s).
@Suite(.timeLimit(.minutes(3)), .tags(.performance))
struct DirectoryListerPerformanceTests {
    static let runsLargeFixtures = ProcessInfo.processInfo.environment["MACEXPLORER_SKIP_LARGE_FIXTURES"] == nil

    struct Timing {
        var firstRows: Duration
        var complete: Duration
        var finalOrder: Duration
        var count: Int
    }

    /// Lists `folder` like the model does: first batch painted, then the rest, then sorted.
    static func measure(_ folder: URL) async throws -> Timing {
        let start = ContinuousClock.now
        var firstRows: Duration?
        var items: [FileItem] = []
        for try await batch in DirectoryLister().list(folder) {
            if firstRows == nil { firstRows = ContinuousClock.now - start }
            items += batch.items
        }
        let complete = ContinuousClock.now - start
        let sorted = ItemSorter().sorted(items)
        let finalOrder = ContinuousClock.now - start
        return Timing(firstRows: firstRows ?? complete, complete: complete, finalOrder: finalOrder, count: sorted.count)
    }

    @Test func tenThousandItemsShowFirstRowsIn150AndTheirOrderIn300Milliseconds() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 10_000, in: directory.url)
        let timing = try await Self.measure(directory.url)
        #expect(timing.count == 10_000)
        #expect(timing.firstRows < .milliseconds(150) * TestFiles.timeFactor, "first rows after \(timing.firstRows)")
        #expect(timing.finalOrder < .milliseconds(300) * TestFiles.timeFactor, "final order after \(timing.finalOrder)")
    }

    @Test(.enabled(if: DirectoryListerPerformanceTests.runsLargeFixtures))
    func hundredThousandItemsAreCompleteInOneSecondWithoutBlockingTheMainThread() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 100_000, in: directory.url)
        // Hang detector: the main actor must stay responsive while the listing runs.
        let detector = Task { @MainActor () -> Duration in
            var last = ContinuousClock.now
            var longest = Duration.zero
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                let now = ContinuousClock.now
                longest = max(longest, now - last)
                last = now
            }
            return longest
        }
        let timing = try await Self.measure(directory.url)
        detector.cancel()
        let longestMainThreadGap = await detector.value
        #expect(timing.count == 100_000)
        #expect(timing.complete < .seconds(1) * TestFiles.timeFactor, "complete after \(timing.complete)")
        #expect(longestMainThreadGap < .milliseconds(50) * TestFiles.timeFactor, "main thread blocked for \(longestMainThreadGap)")
    }
}

extension Tag {
    /// The suites the Performance test plan selects (Swift Testing ignores a plan's
    /// selectedTests, so the plan selects by tag, VIEWS-G286).
    @Tag static var performance: Self
}
