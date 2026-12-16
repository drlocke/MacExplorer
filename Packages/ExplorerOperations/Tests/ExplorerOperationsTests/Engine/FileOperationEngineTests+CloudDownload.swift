import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerOperations

extension FileOperationEngineTests {
    /// DEV-066 and OPS-058: copying a cloud-only file out of the cloud first downloads it and
    /// shows the phase "Downloading 1 item from iCloud Drive…" / „1 Objekt wird aus iCloud Drive
    /// geladen …“, then copies it.
    @Suite(.timeLimit(.minutes(3)))
    struct CloudDownloadPhase {
        @Test func copyingACloudOnlyFileShowsTheDownloadPhaseBeforeCopying() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            let file = try harness.file("iCloud Drive/Report.pdf", "report")
            harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isDataless: true, providerName: "iCloud Drive"), for: file)
            try harness.folder("Desktop")
            let recorder = UpdateRecorder(harness.engine.updates())
            let id = await harness.submit(harness.copyJob(["iCloud Drive/Report.pdf"], to: "Desktop"))
            let outcome = try await harness.outcome(of: id)
            #expect(outcome.failures.isEmpty)
            #expect(harness.contents("Desktop/Report.pdf") == "report")
            #expect(harness.ubiquity.downloaded == [file.path])
            try await eventually(timeout: .seconds(30)) { recorder.details(of: id).contains { $0 == .downloading(itemCount: 1, providerName: "iCloud Drive") } }
            // The download phase comes before the item is counted as copied, and ends with it.
            func snapshot() -> [(progress: OperationProgress, detail: OperationStatusDetail?)] {
                recorder.all.compactMap { update in
                    if case .progress(let progress, let detail) = update, progress.id == id { return (progress, detail) }
                    return nil
                }
            }
            let downloading = try #require(snapshot().first { $0.detail == .downloading(itemCount: 1, providerName: "iCloud Drive") })
            #expect(downloading.progress.completedItems == 0)
            let phase = OperationStatusDetail.downloading(itemCount: 1, providerName: "iCloud Drive")
            try await eventually(timeout: .seconds(30)) {
                snapshot().drop { $0.detail != phase }.contains { $0.detail == nil }
            }
            let text = texts { OperationStatusDetail.downloading(itemCount: 1, providerName: "iCloud Drive").text }
            #expect(text.en == "Downloading 1 item from iCloud Drive…")
            #expect(text.de == "1 Objekt wird aus iCloud Drive geladen\u{00A0}…")
        }

        /// The download counts at the first data write of the copy phase.
        final class Probe: Sendable {
            private let value = Mutex<Int?>(nil)
            var downloadsAtFirstWrite: Int? { value.withLock { $0 } }
            func record(_ count: Int) { value.withLock { if $0 == nil { $0 = count } } }
        }

        @Test func severalCloudOnlyFilesAreDownloadedInOnePhaseBeforeTheFirstIsCopied() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            var files: [URL] = []
            for name in ["a.pdf", "b.pdf", "c.pdf"] {
                let file = try harness.file("iCloud Drive/" + name, name)
                harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isDataless: true, providerName: "iCloud Drive"), for: file)
                files.append(file)
            }
            try harness.file("iCloud Drive/local.txt", "local")
            try harness.folder("Desktop")
            let probe = Probe()
            let ubiquity = harness.ubiquity
            harness.hooks.before(.write) { _ in probe.record(ubiquity.downloaded.count) }
            let recorder = UpdateRecorder(harness.engine.updates())
            let id = await harness.submit(harness.copyJob(["iCloud Drive/a.pdf", "iCloud Drive/b.pdf", "iCloud Drive/local.txt", "iCloud Drive/c.pdf"],
                                                          to: "Desktop"))
            let outcome = try await harness.outcome(of: id)
            #expect(outcome.failures.isEmpty)
            #expect(harness.names("Desktop") == ["a.pdf", "b.pdf", "c.pdf", "local.txt"])
            let expected = files.map { $0.path }
            #expect(harness.ubiquity.downloaded == expected, "each cloud-only file once, the local one never")
            #expect(probe.downloadsAtFirstWrite == 3, "the downloads come before the copy phase")
            let phase = OperationStatusDetail.downloading(itemCount: 3, providerName: "iCloud Drive")
            try await eventually(timeout: .seconds(30)) { recorder.details(of: id).contains { $0 == phase } }
            #expect(!recorder.details(of: id).contains { $0 == .downloading(itemCount: 1, providerName: "iCloud Drive") }, "no second download")
            let text = texts { phase.text }
            #expect(text.en == "Downloading 3 items from iCloud Drive…")
            #expect(text.de == "3 Objekte werden aus iCloud Drive geladen\u{00A0}…")
        }

        @Test func aLocalFileIsCopiedWithoutADownloadPhase() async throws {
            let harness = try EngineHarness(adjust: withoutClones)
            try harness.file("Local/notes.txt", "notes")
            try harness.folder("Desktop")
            let recorder = UpdateRecorder(harness.engine.updates())
            let id = await harness.submit(harness.copyJob(["Local/notes.txt"], to: "Desktop"))
            _ = try await harness.outcome(of: id)
            #expect(harness.ubiquity.downloaded.isEmpty)
            #expect(!recorder.details(of: id).contains { if case .downloading? = $0 { true } else { false } })
        }
    }
}
