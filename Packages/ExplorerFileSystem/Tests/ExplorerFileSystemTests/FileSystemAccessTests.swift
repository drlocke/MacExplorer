import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// The `FileSystemAccess` layer: the production service, the latency-injecting shim and the
/// main-thread guard (VIEWS-G271, VIEWS-G275).
@Suite(.timeLimit(.minutes(3)))
struct FileSystemAccessTests {
    // MARK: VIEWS-G275 budgets

    @Test func fiveThousandItemsAt200MillisecondsRoundTripTime() async throws {
        let directory = try TemporaryDirectory()
        TestFiles.createFiles(count: 5_000, in: directory.url)
        let rtt = Duration.milliseconds(200)
        let shim = LatencyInjectingFileSystem(volumes: [directory.url.path: .init(name: "slowNAS", roundTripTime: rtt)])
        let options = DirectoryEnumerationOptions()
        let start = ContinuousClock.now
        var firstBatchAt: ContinuousClock.Instant?
        var perItemCallsBeforeFirstPaint = -1
        var total = 0
        for try await batch in shim.enumerate(directory.url, options: options) {
            if firstBatchAt == nil {
                firstBatchAt = .now
                perItemCallsBeforeFirstPaint = shim.count(.stat) + shim.count(.extendedAttribute) + shim.count(.readBytes)
                    + shim.count(.resolveAlias) + shim.count(.readLink)
            }
            total += batch.count
        }
        #expect(total == 5_000)
        let directoryCalls = shim.count(.directory, volume: "slowNAS")
        #expect(directoryCalls <= Int((5_000.0 / Double(options.firstBatchSize)).rounded(.up)) + 2)
        #expect(perItemCallsBeforeFirstPaint == 0)
        let firstRows = try #require(firstBatchAt) - start
        #expect(firstRows < (rtt * 3 + .milliseconds(100)) * TestFiles.timeFactor, "first rows after \(firstRows)")
        #expect(shim.callsPerItem(.stat).isEmpty)
    }

    @Test func sleepingDisksWakeOnceAndUnreachableServersFail() async throws {
        let directory = try TemporaryDirectory()
        let sleeping = try directory.createFolder("HDD")
        let unreachable = try directory.createFolder("NAS")
        try directory.createFile("HDD/a.txt", contents: "a")
        let clock = RecordingSleepClock()
        let shim = LatencyInjectingFileSystem(
            volumes: [
                sleeping.path: .init(name: "sleepingHDD", firstCallDelay: .seconds(3)),
                unreachable.path: .init(name: "unreachableNAS", isUnreachable: true, unreachableTimeout: .seconds(30)),
            ],
            clock: clock
        )
        _ = try await shim.item(at: sleeping.appendingPathComponent("a.txt"))
        _ = try await shim.item(at: sleeping.appendingPathComponent("a.txt"))
        #expect(clock.sleeps == [.seconds(3)])
        shim.sendToSleep("sleepingHDD")
        _ = try await shim.volumeInfo(for: sleeping)
        #expect(clock.sleeps == [.seconds(3), .seconds(3)])
        do {
            _ = try await shim.item(at: unreachable)
            Issue.record("An unreachable server fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .network(.unreachable))
        }
        #expect(clock.sleeps.last == .seconds(30))
        #expect(shim.count(volume: "unreachableNAS") == 1)
        #expect(shim.count(volume: "sleepingHDD") == 3)
    }

    @Test func callsAreCountedPerClassVolumeItemAndThread() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "abc")
        try directory.createSymlink("link", to: "a.txt")
        let shim = LatencyInjectingFileSystem(volumes: [directory.url.path: .init(name: "test")])
        _ = try await shim.item(at: file)
        _ = try await shim.item(at: file)
        _ = try await shim.extendedAttribute("com.example.none", of: file)
        _ = try await shim.extendedAttributeNames(of: file)
        #expect(try await shim.readBytes(of: file, in: 0..<2) == Data("ab".utf8))
        #expect(try await shim.destinationOfSymbolicLink(at: directory.url("link")) == "a.txt")
        _ = try await shim.capacity(of: directory.url)
        #expect(shim.count(.stat) == 2)
        #expect(shim.count(.extendedAttribute) == 2)
        #expect(shim.count(.readBytes) == 1)
        #expect(shim.count(.readLink) == 1)
        #expect(shim.count(.capacity) == 1)
        #expect(shim.callsPerItem(.stat) == [Location.normalizedPath(file.path): 2])
        let report = shim.report()
        #expect(report.calls(toVolume: "test") == 7)
        #expect(report.mainThreadCalls == 0)
        #expect(report.description.contains("test stat background: 2"))
        let since = ContinuousClock.now
        #expect(shim.report(since: since).isEmpty)
        shim.resetRecords()
        #expect(shim.records.isEmpty)
        #expect(IOAuditReport(counts: [:]).description == "No file-system calls")
    }

    // MARK: Production service

    @Test func productionServiceAnswersEveryCall() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Data.txt", contents: "0123456789")
        try TestFiles.setXattr("de.macexplorer.test", Data("v".utf8), at: file)
        try directory.createSymlink("link", to: "Data.txt")
        let target = try directory.createFolder("Target")
        let alias = try directory.createAlias("Alias", to: target)
        let service = FileSystemService()
        let item = try await service.item(at: file)
        #expect(item.name == "Data.txt")
        #expect(item.size == 10)
        #expect(try await service.extendedAttribute("de.macexplorer.test", of: file) == Data("v".utf8))
        #expect(try await service.extendedAttribute("de.macexplorer.missing", of: file) == nil)
        #expect(try await service.extendedAttributeNames(of: file).contains("de.macexplorer.test"))
        #expect(try await service.readBytes(of: file, in: 2..<5) == Data("234".utf8))
        #expect(try await service.readBytes(of: file, in: 8..<100) == Data("89".utf8))
        #expect(try await service.readBytes(of: file, in: 5..<5).isEmpty)
        #expect(try await service.destinationOfSymbolicLink(at: directory.url("link")) == "Data.txt")
        #expect(PathInfo().comparisonPath(try await service.resolveAlias(at: alias, allowsMounting: false).path)
            == PathInfo().comparisonPath(target.path))
        let volume = try await service.volumeInfo(for: file)
        #expect(volume.mountPoint.path == "/" || volume.mountPoint.path.hasPrefix("/Volumes"))
        let capacity = try await service.capacity(of: file)
        #expect(capacity.total > 0)
        var names: [String] = []
        for try await batch in service.enumerate(directory.url, options: DirectoryEnumerationOptions()) { names += batch.map(\.name) }
        #expect(Set(names) == ["Data.txt", "link", "Target", "Alias"])
        let details = try await service.details(of: item, keys: [.extendedAttributes])
        #expect(details.customAttributeNames == ["de.macexplorer.test"])
        let full = try await service.item(at: file, details: [.extendedAttributes])
        #expect(full.flags.contains(.hasExtendedAttributes))
        await #expect(throws: ExplorerError.self) { _ = try await service.item(at: directory.url("missing")) }
    }

    @Test func watchingThroughTheServiceReportsChanges() async throws {
        let directory = try TemporaryDirectory()
        let service = FileSystemService()
        let changes = Collector<DirectoryChangeSet>()
        let task = Task {
            for await set in service.watch(directory.url) { changes.append(set) }
        }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(200))
        try directory.createFile("new.txt")
        try await eventually(timeout: .seconds(5)) {
            changes.values.contains { $0.added.contains { $0.lastPathComponent == "new.txt" } || $0.requiresRescan }
        }
    }

    // MARK: Main thread (VIEWS-G275: "Debug builds trap on any call from the main thread")

    @MainActor
    @Test func blockingCallsOnTheMainThreadAreReported() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt")
        let link = try directory.createSymlink("link", to: "a.txt")
        let violations = Collector<String>()
        try BlockingCallGuard.$handler.withValue({ violations.append($0) }) {
            _ = try FileItemFactory().item(at: file, details: [])
            _ = PathInfo().isPackage(directory.url)
            _ = try LinkResolver.destinationOfSymbolicLink(at: link)
        }
        let names = violations.values
        #expect(names.contains { $0.hasPrefix("item(at:") })
        #expect(names.contains { $0.hasPrefix("isPackage") })
        #expect(names.contains { $0.hasPrefix("destinationOfSymbolicLink") })
    }

    @MainActor
    @Test func serviceCallsFromTheMainActorRunOffTheMainThread() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "x")
        let violations = Collector<String>()
        let service = FileSystemService()
        try await BlockingCallGuard.$handler.withValue({ violations.append($0) }) {
            _ = try await service.item(at: file)
            _ = try await service.readBytes(of: file, in: 0..<1)
            _ = try await service.volumeInfo(for: file)
            _ = try await service.extendedAttributeNames(of: file)
        }
        #expect(violations.count == 0)
        let shim = LatencyInjectingFileSystem(base: service, volumes: [directory.url.path: .init(name: "main")])
        _ = try await shim.item(at: file)
        #expect(shim.report().mainThreadCalls == 0)
    }

    // MARK: Layering (VIEWS-G275: no direct file-system I/O in the model and UI packages)

    /// The calls the layering lint forbids outside the service packages.
    static let forbiddenFileSystemCalls = [
        "FileManager.default", "FileManager()", ".resourceValues(forKeys", ".setResourceValue", "contentsOfDirectory(",
        "attributesOfItem(", "fileExists(atPath", "Data(contentsOf:", "getattrlist", "opendir(", "lstat(", "getxattr(",
    ]

    /// The forbidden calls in one source line. Type names (`FileManager`, `Data`) only count as
    /// whole identifiers, so `makeDefaultFileManager()` or `MyData(contentsOf:)` are not
    /// findings; the C calls also match their `f`/`l` variants (`fgetxattr(`, `lgetxattr(`).
    static func fileSystemCalls(in line: some StringProtocol) -> [String] {
        forbiddenFileSystemCalls.filter { pattern in
            guard let first = pattern.first, first.isUppercase else { return line.contains(pattern) }
            var searchStart = line.startIndex
            while let range = line[searchStart...].range(of: pattern) {
                let isWholeIdentifier = range.lowerBound == line.startIndex
                    || !line[line.index(before: range.lowerBound)].isIdentifierCharacter
                if isWholeIdentifier { return true }
                searchStart = range.upperBound
            }
            return false
        }
    }

    @Test func theLayeringLintMatchesWholeTypeNamesOnly() {
        #expect(Self.fileSystemCalls(in: "let manager = FileManager()") == ["FileManager()"])
        #expect(Self.fileSystemCalls(in: "try FileManager.default.removeItem(at: url)") == ["FileManager.default"])
        #expect(Self.fileSystemCalls(in: "(FileManager.default)") == ["FileManager.default"])
        #expect(Self.fileSystemCalls(in: "let data = try Data(contentsOf: url)") == ["Data(contentsOf:"])
        #expect(Self.fileSystemCalls(in: "try await environment.system.makeDefaultFileManager()").isEmpty)
        #expect(Self.fileSystemCalls(in: "func defaultFileManagerStatus() async -> Status").isEmpty)
        #expect(Self.fileSystemCalls(in: "let value = MetaData(contentsOf: url)").isEmpty)
        #expect(Self.fileSystemCalls(in: "_ = fgetxattr(fd, name, nil, 0, 0, 0)") == ["getxattr("])
        #expect(Self.fileSystemCalls(in: "let values = try url.resourceValues(forKeys: [.nameKey])") == [".resourceValues(forKeys"])
    }

    @Test func modelAndUIPackagesDoNotAccessTheFileSystemDirectly() throws {
        let packages = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let checked = ["ExplorerModel", "ExplorerBrowserUI", "ExplorerChromeUI", "ExplorerDialogsUI", "ExplorerDesign"]
        var findings: [String] = []
        var scannedFiles = 0
        for package in checked {
            let sources = packages.appending(components: package, "Sources")
            guard let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                scannedFiles += 1
                let text = try String(contentsOf: url, encoding: .utf8)
                for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                where !line.contains("lint:allow") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                    for pattern in Self.fileSystemCalls(in: line) {
                        findings.append("\(package)/\(url.lastPathComponent):\(number + 1): \(pattern)")
                    }
                }
            }
        }
        #expect(scannedFiles > 0)
        #expect(findings.isEmpty, "Direct file-system access outside FileSystemAccess: \(findings.joined(separator: "; "))")
    }
}

private extension Character {
    /// Whether the character can be part of a Swift identifier (letters, digits, `_`).
    var isIdentifierCharacter: Bool { isLetter || isNumber || self == "_" }
}

/// A clock that records the requested sleeps and returns at once.
final class RecordingSleepClock: SleepingClock, Sendable {
    private let state = Mutex<[Duration]>([])

    var sleeps: [Duration] { state.withLock { $0 } }

    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        state.withLock { $0.append(duration) }
        await Task.yield()
    }
}
