import AppKit
import CryptoKit
import Darwin
import ExplorerCore
import ExplorerDialogsUI
import ExplorerFileSystem
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import OSLog
import Synchronization
import Testing
@testable import MacExplorer

/// Samples the process's open descriptors every 100 ms on a private queue (OPS-G022).
nonisolated final class DescriptorSampler: Sendable {
    private struct State {
        var peak = 0
        var samples = 0
        var breakdownAtPeak: [String: Int] = [:]
    }

    private let state = Mutex(State())
    private let timer: any DispatchSourceTimer

    init() {
        timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "de.macexplorer.tests.descriptorSampler"))
    }

    /// Starts sampling.
    func start() {
        // The handler holds the sampler until `stop()` cancels the timer.
        timer.setEventHandler { [self] in
            let count = DescriptorLimit.openDescriptorCount()
            let isPeak = self.state.withLock { value in
                value.samples += 1
                guard count > value.peak else { return false }
                value.peak = count
                return true
            }
            if isPeak {
                let breakdown = DescriptorBreakdown.current()
                self.state.withLock { $0.breakdownAtPeak = breakdown }
            }
        }
        timer.schedule(deadline: .now(), repeating: .milliseconds(100))
        timer.resume()
    }

    /// Stops sampling; returns the highest count, the number of samples and what the
    /// descriptors were at the peak.
    func stop() -> (peak: Int, samples: Int, breakdown: [String: Int]) {
        timer.cancel()
        return state.withLock { ($0.peak, $0.samples, $0.breakdownAtPeak) }
    }
}

/// What the process's descriptors are: vnodes grouped by folder (the volume roots of the test
/// are shortened), kqueues, pipes, sockets and others — the evidence for the owners of a
/// descriptor overrun.
nonisolated enum DescriptorBreakdown {
    static func current() -> [String: Int] {
        var result: [String: Int] = [:]
        let paths = OpenDescriptors.paths()
        for descriptor in DescriptorLimit.openDescriptors() {
            let kind: String
            if let path = paths[descriptor], !path.isEmpty {
                let folder = (path as NSString).deletingLastPathComponent
                kind = "vnode …/" + folder.split(separator: "/").suffix(3).joined(separator: "/")
            } else {
                kind = Self.kind(of: descriptor)
            }
            result[kind, default: 0] += 1
        }
        return result
    }

    /// The kind of a descriptor without a path.
    static func kind(of descriptor: Int32) -> String {
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { return "kqueue or other" }
        switch status.st_mode & S_IFMT {
        case S_IFIFO: return "pipe"
        case S_IFSOCK: return "socket"
        case S_IFCHR: return "character device"
        case S_IFDIR, S_IFREG: return "vnode without path"
        default: return "other"
        }
    }

    /// The largest groups, for an issue message.
    static func summary(_ breakdown: [String: Int], top: Int = 12) -> String {
        breakdown.sorted { $0.value > $1.value }.prefix(top).map { "\($0.value) × \($0.key)" }.joined(separator: "; ")
    }
}

/// The SHA-256 digests of the regular files below folders, keyed by their path relative to
/// their folder.
nonisolated enum TreeDigests {
    /// The digest of one file.
    static func digest(of url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return Data(SHA256.hash(data: data))
    }

    /// The digests of the files below `root` (relative paths; AppleDouble `._` files of FAT
    /// volumes are left out).
    static func digests(below root: URL) -> [String: Data] {
        var result: [String: Data] = [:]
        let base = root.path(percentEncoded: false).replacingOccurrences(of: "/$", with: "", options: .regularExpression)
        guard let enumerator = FileManager.default.enumerator(atPath: base) else { return result }
        while let relative = enumerator.nextObject() as? String {
            guard !(relative as NSString).lastPathComponent.hasPrefix("._"),
                  (enumerator.fileAttributes?[.type] as? FileAttributeType) == .typeRegular,
                  let digest = digest(of: URL(fileURLWithPath: base + "/" + relative)) else { continue }
            result[relative] = digest
        }
        return result
    }
}

extension AppE2E {
    /// The descriptor stress test of OPS-G022 at the forced default limit of 256 descriptors and at
    /// the raised limit, at full scale and under the combined load of §6.4: 50 tabs on 50 distinct
    /// folders 3–12 levels deep (30 on the home volume, 10 on a mounted APFS image, 10 on a
    /// mounted FAT32 image), the preview pane on a PDF and 5 browsed zip archives; while they
    /// stay open, 10 000 small files are copied to the APFS image, a 400-level-deep tree to the
    /// FAT32 image and 2 000 files are moved from the APFS image to the home volume, concurrently,
    /// and meanwhile 5 folders shown by background tabs are renamed from outside.
    ///
    /// Asserted: no `EMFILE`/`ENFILE` is shown (no dialog, no failure of a job), announced or
    /// logged at error level; all 12 000 items arrive with matching SHA-256 checksums (and the
    /// bottom of the tree); the process's descriptor count, sampled every 100 ms, stays at or
    /// below the limit − 10 %; the background tabs show the renames within 2 s of activation;
    /// both images detach without force afterwards.
    ///
    /// The FAT32 driver of macOS 26/27 (FSKit) writes only about 4–20 small files a second on a
    /// disk image (fewer while 10 tabs watch it), so the 10 000 small files go to the APFS image
    /// and the FAT32 image gets the deep tree; one run still takes minutes, and the suite has a
    /// time limit of its own for that. The
    /// forced limit is set on this (hosted) process with `setrlimit`, exactly as
    /// `-MXTestForceNOFILE 256` does at launch (the test host has fewer than 10 descriptors open
    /// before), and the app environment's descriptor budget is built for it as `main.swift`
    /// builds it.
    @Suite(.timeLimit(.minutes(20))) struct DescriptorStressE2ETests {
        /// One run: the forced limit, or `nil` for the raised limit of the process.
        nonisolated struct Run: Sendable, CustomTestStringConvertible {
            let forcedLimit: Int?
            var testDescription: String { forcedLimit.map { "forced \($0)" } ?? "raised limit" }
        }

        nonisolated static let runs = [Run(forcedLimit: 256), Run(forcedLimit: nil)]

        /// The copied small files: 100 folders of 100 files (10 000).
        static let sourceFolders = 100
        static let filesPerFolder = 100
        /// The moved files: 20 folders of 100 files (2 000).
        static let movedFolders = 20
        /// The depth of the deep tree.
        static let treeDepth = 400
        /// How long the transfers may take.
        static let transferBudget = Duration.seconds(12 * 60)

        /// The messages that mean a descriptor shortage.
        nonisolated static let shortageMarkers = ["EMFILE", "ENFILE", "Too many open files", "too many files open", "Error 24", "Error 23"]

        /// Writes `folders` × `files` small files below `root` (off the main thread).
        static func writeFiles(below root: URL, folders: Int, files: Int, prefix: String) async throws {
            try await Task.detached(priority: .userInitiated) {
                for folder in 0..<folders {
                    let directory = root.appending(component: "\(prefix) \(folder)", directoryHint: .isDirectory)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    for file in 0..<files {
                        try Data("\(prefix) \(folder)/\(file) \(UUID().uuidString)".utf8).write(to: directory.appending(component: "item \(file).txt"))
                    }
                }
            }.value
        }

        /// Creates a folder `depth` levels below `root` (`n/n/…/n`) with a leaf file; returns the
        /// top folder of the tree.
        static func writeDeepTree(below root: URL, depth: Int) throws -> URL {
            let top = root.appending(component: "Deep", directoryHint: .isDirectory)
            var leaf = top
            for _ in 1..<depth { leaf = leaf.appending(component: "n", directoryHint: .isDirectory) }
            try FileManager.default.createDirectory(at: leaf, withIntermediateDirectories: true)
            try Data("the bottom of the tree".utf8).write(to: leaf.appending(component: "leaf.txt"))
            return top
        }

        /// A folder `depth` levels below `root`, created.
        static func nestedFolder(below root: URL, name: String, depth: Int) throws -> URL {
            var url = root
            for level in 1..<depth { url = url.appending(component: "\(name) \(level)", directoryHint: .isDirectory) }
            url = url.appending(component: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(name.utf8).write(to: url.appending(component: "inside.txt"))
            return url
        }

        /// The error-level log messages of this process since `date` that report a descriptor
        /// shortage.
        static func shortageLogs(since date: Date) async -> [String] {
            await Task.detached(priority: .utility) {
                guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return [] }
                // The store filters by message (reading every entry of a hosted run takes seconds).
                let clauses = shortageMarkers.map { _ in "composedMessage CONTAINS[c] %@" }.joined(separator: " OR ")
                let predicate = NSPredicate(format: clauses, argumentArray: shortageMarkers)
                guard let entries = try? store.getEntries(at: store.position(date: date), matching: predicate) else { return [] }
                // The position is approximate: entries before `date` (an earlier run) are left out.
                return entries.compactMap { $0 as? OSLogEntryLog }
                    .filter { $0.date >= date && ($0.level == .error || $0.level == .fault) }
                    .map(\.composedMessage)
            }.value
        }

        /// The phases of a run with their durations (in issue messages and the log).
        @MainActor final class Phases {
            private let start = ContinuousClock.now
            private var last = ContinuousClock.now
            private(set) var lines: [String] = []
            private let logger = Logger(subsystem: "de.macexplorer", category: "tests")

            func mark(_ name: String) {
                let now = ContinuousClock.now
                let line = "\(name): \(Self.seconds(now - last)) s (total \(Self.seconds(now - start)) s)"
                last = now
                lines.append(line)
                logger.notice("Descriptor stress: \(line, privacy: .public)")
            }

            /// The time since the start.
            var elapsed: Duration { ContinuousClock.now - start }

            static func seconds(_ duration: Duration) -> String {
                String(format: "%.1f", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18)
            }
        }

        /// Waits until `condition` holds (up to `timeout`); returns whether it did, without
        /// throwing, so a run that starves goes on to report everything it found.
        static func wait(_ timeout: Duration, _ condition: () -> Bool) async -> Bool {
            let deadline = ContinuousClock.now + timeout
            while !condition() {
                guard ContinuousClock.now < deadline else { return false }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return true
        }

        /// What a run found; every finding fails, at the forced limit as at the raised one.
        @MainActor final class Findings {
            private(set) var shortages: [String] = []
            private(set) var failures: [String] = []

            /// A finding caused by the descriptor shortage (EMFILE, starving listings, jobs or
            /// watchers).
            func shortage(_ text: String) { shortages.append(text) }

            /// A finding that is wrong at any limit.
            func failure(_ text: String) { failures.append(text) }
        }

        /// The copy and move of a run, started together.
        @MainActor struct Transfers {
            let source: URL
            let moveSource: URL
            let deep: URL
            let copied: URL
            let moved: URL
            let sourceDigests: [String: Data]
            let moveDigests: [String: Data]
            let completions: [Task<OperationJobState?, Never>]
        }

        @Test(arguments: runs)
        func fiftyTabsArchivesPreviewAndTransfersStayWithinTheLimit(_ run: Run) async throws {
            let started = Date()
            var original = rlimit()
            try #require(getrlimit(RLIMIT_NOFILE, &original) == 0)
            // The hosted process already has the test runner's descriptors open; the forced run
            // needs room for the app's own ones below 256.
            let baseline = DescriptorLimit.openDescriptorCount()
            if let forced = run.forcedLimit {
                try #require(baseline < forced / 2, "the test host has \(baseline) descriptors open before the forced limit of \(forced)")
                var lowered = original
                lowered.rlim_cur = rlim_t(forced)
                try #require(setrlimit(RLIMIT_NOFILE, &lowered) == 0)
            }
            defer {
                var restored = original
                setrlimit(RLIMIT_NOFILE, &restored)
            }
            let limit = Int(clamping: DescriptorLimit.current()?.soft ?? original.rlim_cur)

            let images = try TemporaryDirectory(prefix: "MacExplorerStress")
            let apfs = try await DiskImageFixture.make(.apfs, name: "STRESSAPFS", megabytes: 512, in: images.url)
            let fat = try await DiskImageFixture.make(.fat32, name: "STRESSFAT", megabytes: 64, in: images.url)
            let phases = Phases()
            let findings = Findings()
            var failure: (any Error)?
            do {
                try await scenario(limit: limit, apfs: apfs, fat: fat, started: started, phases: phases, findings: findings)
            } catch {
                failure = error
            }
            // The images go away in any case (forced when the scenario failed half-way).
            await apfs.detach(force: true)
            await fat.detach(force: true)
            phases.mark("images detached")
            let timeline = phases.lines.joined(separator: "\n")
            for text in findings.failures { Issue.record(Comment(rawValue: "\(text)\n\(timeline)")) }
            // OPS-G022: a shortage fails at the forced default limit of 256 as at the raised limit.
            if !findings.shortages.isEmpty {
                let report = findings.shortages.joined(separator: "\n")
                let place = run.forcedLimit != nil ? "at the limit of \(limit) descriptors (\(baseline) open in the test host before)"
                    : "at the raised limit of \(limit) descriptors"
                Issue.record(Comment(rawValue: "\(place):\n\(report)\n\(timeline)"))
            }
            if let failure { throw failure }
        }

        /// The whole scenario at `limit` descriptors.
        func scenario(limit: Int, apfs: DiskImageFixture, fat: DiskImageFixture, started: Date, phases: Phases, findings: Findings) async throws {
            let host = RecordingDialogHost()
            let presenter = RecordingWindowPresenter()
            let fixture = try await AppTestFixture.make { configuration in
                configuration.descriptorBudget = DescriptorBudget(limit: limit, baseline: DescriptorLimit.openDescriptorCount())
                configuration.makeDialogs = { environment in DialogPresenterFactory.make(for: environment, host: host, windowPresenter: presenter) }
            }
            var tornDown = false
            defer { if !tornDown { fixture.tearDown() } }
            try fixture.prepareKeyboard()
            phases.mark("environment")

            // The content: 50 tab folders 3–12 levels deep, 30 on the home volume and 10 on each
            // image; the PDF; the 5 archives; the files to copy and to move and the deep tree.
            let stress = try fixture.folder("Documents/Stress")
            var tabFolders: [URL] = []
            for index in 0..<30 {
                tabFolders.append(try Self.nestedFolder(below: fixture.home.appending(component: "Documents", directoryHint: .isDirectory),
                                                        name: "Home \(index)", depth: 3 + index % 10))
            }
            for index in 0..<10 { tabFolders.append(try Self.nestedFolder(below: apfs.mountPoint, name: "Disk \(index)", depth: 3 + index)) }
            for index in 0..<10 { tabFolders.append(try Self.nestedFolder(below: fat.mountPoint, name: "Fat \(index)", depth: 3 + index)) }
            let pdf = try fixture.pdf("Documents/Stress/Preview/paper.pdf")
            var archives: [URL] = []
            for index in 0..<5 {
                let content = try fixture.folder("Documents/Stress/Zip \(index)")
                for file in 0..<20 { try fixture.file("Documents/Stress/Zip \(index)/entry \(file).txt", contents: "zip \(index) \(file)") }
                archives.append(try fixture.zip(content, to: stress.appending(component: "Archive \(index).zip")))
            }
            let source = stress.appending(component: "Source", directoryHint: .isDirectory)
            try await Self.writeFiles(below: source, folders: Self.sourceFolders, files: Self.filesPerFolder, prefix: "Batch")
            let moveSource = apfs.mountPoint.appending(component: "Move", directoryHint: .isDirectory)
            try await Self.writeFiles(below: moveSource, folders: Self.movedFolders, files: Self.filesPerFolder, prefix: "Moving")
            let deep = try Self.writeDeepTree(below: stress, depth: Self.treeDepth)
            try #require(deep.path.count + 2 * Self.treeDepth + 32 < Int(PATH_MAX), "the deep tree fits PATH_MAX on the image too")
            let sourceDigests = await Task.detached { TreeDigests.digests(below: source) }.value
            let moveDigests = await Task.detached { TreeDigests.digests(below: moveSource) }.value
            #expect(sourceDigests.count == Self.sourceFolders * Self.filesPerFolder, "10 000 files to copy")
            #expect(moveDigests.count == Self.movedFolders * Self.filesPerFolder, "2 000 files to move")
            phases.mark("50 tab folders, the PDF, 5 archives, 12 000 files and the deep tree")

            // The descriptor count is sampled from the first window on.
            let sampler = DescriptorSampler()
            sampler.start()
            var stopped: (peak: Int, samples: Int, breakdown: [String: Int])?
            defer { if stopped == nil { _ = sampler.stop() } }

            // The window: the preview pane on the PDF, the 50 folder tabs and the 5 archives.
            let (window, previewTab) = try await fixture.openKeyWindow(at: pdf.deletingLastPathComponent())
            let rightPane = try fixture.assembly(of: window).controller.panes.rightPane
            if !rightPane.mode.showsPreview {
                try await fixture.press("p", keyCode: KeyCode.p, modifiers: [.command, .shift], in: window)
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the preview pane is shown") { rightPane.mode.showsPreview && rightPane.preview != nil }
            try await fixture.select([pdf], in: previewTab)
            let pane = try #require(try PreviewE2ETests.previewPane(of: window, fixture: fixture))
            if !(await Self.wait(.seconds(10)) { PreviewE2ETests.shownProvider(pane) == .pdf }) {
                findings.shortage("the PDF was not previewed (\(String(describing: pane.state)))")
            }
            var folderTabs: [TabModel] = []
            for folder in tabFolders {
                let tab = window.openTab(at: .appFolder(folder), activate: true)
                if !(await Self.wait(.seconds(5)) { tab.contents.snapshot.contains(ItemID(url: folder.appending(component: "inside.txt"))) }) {
                    findings.shortage("the tab on …/\(folder.lastPathComponent) did not list its folder")
                }
                folderTabs.append(tab)
            }
            phases.mark("\(tabFolders.count) folder tabs")
            for archive in archives {
                let tab = window.openTab(at: .archive(archiveURL: archive, innerPath: ""), activate: true)
                // The archive holds its folder ("Zip n" with 20 entries).
                if !(await Self.wait(.seconds(5)) { tab.contents.snapshot.count > 0 }) {
                    findings.shortage("\(archive.lastPathComponent) was not browsed")
                }
            }
            window.select(previewTab)
            #expect(window.tabs.count == 56, "the preview tab, 50 folder tabs and 5 archive tabs")
            phases.mark("5 archive tabs")

            // The transfers start, all three at once, while every tab stays open; meanwhile the 5
            // background folders are renamed from outside.
            let transfers = try await startTransfers(fixture: fixture, source: source, moveSource: moveSource, deep: deep, apfs: apfs, fat: fat,
                                                     sourceDigests: sourceDigests, moveDigests: moveDigests)
            phases.mark("3 transfers started")
            try await renameBackgroundFolders(window: window, previewTab: previewTab, folderTabs: folderTabs, findings: findings)
            phases.mark("renames followed")
            try await finishTransfers(transfers, fixture: fixture, fat: fat, phases: phases, findings: findings)

            // The descriptor count stayed at or below the limit − 10 %.
            let sampled = sampler.stop()
            stopped = sampled
            #expect(sampled.samples > 10, "the count was sampled (\(sampled.samples) samples)")
            if Double(sampled.peak) > Double(limit) * 0.9 {
                findings.shortage("peak \(sampled.peak) descriptors with the limit \(limit): \(DescriptorBreakdown.summary(sampled.breakdown))")
            }
            // No shortage was shown, announced or logged at error level.
            if !host.presentations.isEmpty {
                findings.shortage("dialogs appeared: \(host.presentations.map { $0.window.title })")
            }
            let announced = fixture.app.announcements.log.map(\.text).filter { text in Self.shortageMarkers.contains { text.localizedCaseInsensitiveContains($0) } }
            if !announced.isEmpty { findings.shortage("announced: \(announced.prefix(3))") }
            let logged = await Self.shortageLogs(since: started)
            if !logged.isEmpty { findings.shortage("logged \(logged.count) times, e.g. \(logged.prefix(3))") }
            phases.mark("logs")

            // The images eject: nothing of MacExplorer keeps a file of them open.
            fixture.tearDown()
            tornDown = true
            for image in [apfs, fat] {
                let released = await Self.wait(.seconds(10)) { OpenDescriptors.count(inside: image.mountPoint) == 0 }
                if !released { findings.failure("\(OpenDescriptors.count(inside: image.mountPoint)) descriptors stay open on the \(image.format.rawValue) image after the windows closed") }
                let status = await image.detach(force: false)
                if status != 0 { findings.failure("the \(image.format.rawValue) image does not detach without force (hdiutil \(status))") }
            }
            phases.mark("eject")
        }

        /// Starts the three concurrent jobs: the 10 000 small files are copied to the APFS image,
        /// the 400-level-deep tree to the FAT32 image, and the 2 000 files are moved from the APFS
        /// image to the home volume.
        func startTransfers(fixture: AppTestFixture, source: URL, moveSource: URL, deep: URL, apfs: DiskImageFixture, fat: DiskImageFixture,
                            sourceDigests: [String: Data], moveDigests: [String: Data]) async throws -> Transfers {
            let copied = apfs.mountPoint.appending(component: "Copied", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: copied, withIntermediateDirectories: true)
            let moved = try fixture.folder("Documents/Stress/Moved")
            let intents: [FileOperationIntent] = [
                .copy(sources: (0..<Self.sourceFolders).map { source.appending(component: "Batch \($0)", directoryHint: .isDirectory) }, destination: copied),
                .copy(sources: [deep], destination: fat.mountPoint),
                .move(sources: (0..<Self.movedFolders).map { moveSource.appending(component: "Moving \($0)", directoryHint: .isDirectory) }, destination: moved),
            ]
            var completions: [Task<OperationJobState?, Never>] = []
            let operations = fixture.app.operations
            for intent in intents {
                let id = try #require(await operations.submit(intent, origin: .none), "the job starts: \(intent)")
                completions.append(Task { await operations.completion(of: id) })
            }
            return Transfers(source: source, moveSource: moveSource, deep: deep, copied: copied, moved: moved, sourceDigests: sourceDigests,
                             moveDigests: moveDigests, completions: completions)
        }

        /// 5 folders shown by background tabs are renamed from outside while the transfers run;
        /// each tab shows its folder's new name within 2 s of its activation.
        func renameBackgroundFolders(window: WindowModel, previewTab: TabModel, folderTabs: [TabModel], findings: Findings) async throws {
            let renamed = Array(folderTabs.prefix(5))
            var newNames: [UUID: URL] = [:]
            for (index, tab) in renamed.enumerated() {
                let folder = try #require(tab.location.folderURL)
                let target = folder.deletingLastPathComponent().appending(component: "Renamed \(index)", directoryHint: .isDirectory)
                try FileManager.default.moveItem(at: folder, to: target)
                newNames[tab.id] = target
            }
            await settle(500)
            for tab in renamed {
                window.select(tab)
                let target = try #require(newNames[tab.id])
                let follows = await Self.wait(.seconds(2)) {
                    tab.location.folderURL.map { $0.resolvingSymlinksInPath().path } == target.resolvingSymlinksInPath().path
                }
                if !follows { findings.shortage("the tab did not follow its folder renamed to \(target.lastPathComponent): \(String(describing: tab.location.folderURL?.path))") }
            }
            window.select(previewTab)
        }

        /// Waits for the three jobs and compares every item with its checksum.
        func finishTransfers(_ transfers: Transfers, fixture: AppTestFixture, fat: DiskImageFixture, phases: Phases, findings: Findings) async throws {
            let operations = fixture.app.operations
            if !(await Self.wait(Self.transferBudget) { !operations.hasActiveJobs }) {
                findings.shortage("the transfers did not finish within \(Phases.seconds(Self.transferBudget)) s; cancelled")
                operations.cancelAll()
                _ = await Self.wait(.seconds(10)) { !operations.hasActiveJobs }
            }
            var states: [OperationJobState] = []
            for completion in transfers.completions {
                if let state = await completion.value { states.append(state) }
            }
            phases.mark("transfers")
            #expect(states.count == 3, "every job reported its end")
            for state in states {
                if let failure = state.failure { findings.shortage("a job failed: \(failure)") }
                if let outcome = state.outcome, !outcome.failures.isEmpty { findings.shortage("a job skipped \(outcome.failures.count) failures: \(outcome.failures.prefix(3))") }
            }

            // Every item arrived with its checksum: 10 000 copied, 2 000 moved, the tree's leaf.
            let copiedDigests = await Task.detached { TreeDigests.digests(below: transfers.copied) }.value
            let movedDigests = await Task.detached { TreeDigests.digests(below: transfers.moved) }.value
            if copiedDigests != transfers.sourceDigests {
                findings.shortage("copied: \(copiedDigests.filter { transfers.sourceDigests[$0.key] == $0.value }.count) of \(transfers.sourceDigests.count) files arrived intact")
            }
            if movedDigests != transfers.moveDigests {
                findings.shortage("moved: \(movedDigests.filter { transfers.moveDigests[$0.key] == $0.value }.count) of \(transfers.moveDigests.count) files arrived intact")
            } else if !TreeDigests.digests(below: transfers.moveSource).isEmpty {
                findings.failure("the moved files are still on the image")
            }
            var leaf = fat.mountPoint.appending(component: "Deep", directoryHint: .isDirectory)
            for _ in 1..<Self.treeDepth { leaf = leaf.appending(component: "n", directoryHint: .isDirectory) }
            let leafDigest = TreeDigests.digest(of: transfers.deep.appending(path: String(repeating: "n/", count: Self.treeDepth - 1) + "leaf.txt"))
            if TreeDigests.digest(of: leaf.appending(component: "leaf.txt")) != leafDigest {
                findings.shortage("the bottom of the \(Self.treeDepth)-level tree did not arrive on the FAT32 image")
            }
            #expect(copiedDigests.count + movedDigests.count == 12_000, "12 000 items verified by checksum (\(copiedDigests.count) copied, \(movedDigests.count) moved)")
            phases.mark("checksums")
        }
    }
}
