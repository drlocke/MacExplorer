import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-062, DEV-066, MAC-G051: file progress published by a File Provider (here: by the test).
@Suite(.timeLimit(.minutes(3)))
struct CloudTransferProgressMonitorTests {
    @Test func kindsOfPublishedOperations() {
        #expect(TransferRegistryKind.kind(.downloading) == .downloading)
        #expect(TransferRegistryKind.kind(.receiving) == .downloading)
        #expect(TransferRegistryKind.kind(.uploading) == .uploading)
        #expect(TransferRegistryKind.kind(.copying) == .copying)
        #expect(TransferRegistryKind.kind(.duplicating) == .copying)
        #expect(TransferRegistryKind.kind(nil) == .other)
        #expect(CloudTransferProgressMonitor.minimumUpdateInterval == .milliseconds(100))
    }

    @Test func publishedProgressIsObservedUntilItEnds() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Movie.mov", size: 16)
        let monitor = CloudTransferProgressMonitor()
        let events = DeviceStreamCollector(monitor.observe(directory.url))
        let progress = Progress(totalUnitCount: 100)
        progress.kind = .file
        progress.fileOperationKind = .downloading
        progress.fileURL = file
        progress.isCancellable = true
        progress.publish()
        progress.completedUnitCount = 50
        try await eventually(timeout: .seconds(10)) {
            events.elements.contains { if case .updated(let transfer) = $0 { transfer.kind == .downloading } else { false } }
        }
        try await Task.sleep(for: .milliseconds(150))
        progress.completedUnitCount = 100
        try await eventually(timeout: .seconds(10)) {
            events.elements.contains { if case .updated(let transfer) = $0 { transfer.fractionCompleted == 1 } else { false } }
        }
        monitor.cancel(file)
        try await eventually { progress.isCancelled }
        progress.unpublish()
        try await eventually(timeout: .seconds(10)) {
            events.elements.contains { if case .ended(let url) = $0 { url.lastPathComponent == "Movie.mov" } else { false } }
        }
        events.cancel()
    }
}

/// Access to the private kind mapping for the tests.
enum TransferRegistryKind {
    static func kind(_ operation: Progress.FileOperationKind?) -> CloudTransferProgress.Kind {
        CloudTransferProgressMonitor.transferKind(of: operation)
    }
}
