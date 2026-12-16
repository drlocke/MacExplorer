import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSearch

/// MacExplorer's name index (SRCH-104, SRCH-105, SRCH-106).
@Suite(.timeLimit(.minutes(3)))
struct NameIndexTests {
    func makeIndex(_ storage: TemporaryDirectory, enumerator: any DirectoryEnumerating = FileManagerDirectoryEnumerator(), scheduler: BackgroundWorkScheduler? = nil) -> NameIndex {
        NameIndex(directory: storage.url("NameIndex"), enumerator: enumerator, scheduler: scheduler)
    }

    func names(_ items: [FileItem]) -> [String] { items.map(\.name).sorted() }

    @Test func buildsAndAnswersNameQueries() async throws {
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("Photos/beach report.jpg")
        try volume.createFile("Photos/2024/Résumé.pdf")
        try volume.createFile("Docs/notes.txt")
        try volume.createFile(".hidden-report.txt")
        let index = makeIndex(storage)
        try await index.addLocation(volume.url)
        await index.waitUntilIdle()
        #expect(index.readyLocations().map(\.path) == [SearchPaths.path(of: volume.url)])
        #expect(index.locations().first?.itemCount == 7)
        #expect(index.locations().first?.state == .ready)
        let report = try await index.candidates(under: volume.url, recursive: true, query: TestSupport.parse("report"), includesHiddenItems: false)
        #expect(names(report) == ["beach report.jpg"])
        let hidden = try await index.candidates(under: volume.url, recursive: true, query: TestSupport.parse("report"), includesHiddenItems: true)
        #expect(names(hidden) == [".hidden-report.txt", "beach report.jpg"])
        let resume = try await index.candidates(under: volume.url, recursive: true, query: TestSupport.parse("resume"), includesHiddenItems: false)
        #expect(names(resume) == ["Résumé.pdf"])
        let shallow = try await index.candidates(under: volume.url.appending(path: "Photos"), recursive: false, query: .all, includesHiddenItems: false)
        #expect(names(shallow) == ["2024", "beach report.jpg"])
        let item = try #require(report.first)
        #expect(item.kind == .file && item.contentType == .jpeg && item.dateModified != nil && item.size == 0)
        try await index.deleteDatabase()
    }

    @Test func nameIndexBackendEvaluatesRestrictions() async throws {
        // SRCH-106: name, size, date and kind restrictions answered from the index.
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("a.pdf", size: 2_000)
        try volume.createFile("b.pdf", size: 10)
        try volume.createFile("c.txt", size: 2_000)
        let index = makeIndex(storage)
        try await index.addLocation(volume.url)
        await index.waitUntilIdle()
        let subPlan = SearchSubPlan(backend: .nameIndex, roots: [volume.url], includesSystemFiles: true)
        let events = try await TestSupport.collect(NameIndexBackend(index: index).run(subPlan, job: TestSupport.job("ext:pdf size:>1kb", home: volume.url)))
        let hits = TestSupport.hits(in: events)
        #expect(hits.map(\.item.name) == ["a.pdf"])
        #expect(hits.first?.sources == [.nameIndex])
        try await index.deleteDatabase()
    }

    @Test func fileEventsKeepTheIndexCurrent() async throws {
        // CHECK SRCH-106: create, rename and delete update the index within 2 s.
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("start.txt")
        let index = makeIndex(storage)
        try await index.addLocation(volume.url)
        await index.waitUntilIdle()
        func find(_ term: String) async throws -> [String] {
            names(try await index.candidates(under: volume.url, recursive: true, query: TestSupport.parse(term), includesHiddenItems: false))
        }
        try volume.createFile("created zebra.txt")
        try await eventually(timeout: .seconds(4)) { try await find("zebra") == ["created zebra.txt"] }
        try FileManager.default.moveItem(at: volume.url("created zebra.txt"), to: volume.url("renamed giraffe.txt"))
        try await eventually(timeout: .seconds(4)) {
            let giraffe = try await find("giraffe")
            let zebra = try await find("zebra")
            return giraffe == ["renamed giraffe.txt"] && zebra.isEmpty
        }
        try FileManager.default.removeItem(at: volume.url("renamed giraffe.txt"))
        try await eventually(timeout: .seconds(4)) { try await find("giraffe").isEmpty }
        try volume.createFile("moved/inner/deep lion.txt")
        try await eventually(timeout: .seconds(4)) { try await find("lion") == ["deep lion.txt"] }
        try await index.deleteDatabase()
    }

    @Test func theLocationsOwnRenameRemovalAndReturnAreFollowedWithoutWatchRoot() async throws {
        // OPS-G019: the location stream has no WatchRoot, so the location's own rename or removal
        // arrives as an event on its path; the index then forgets a vanished location's entries
        // and refills them when the folder comes back.
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        let location = try volume.createFolder("Indexed")
        try volume.createFile("Indexed/inside walrus.txt")
        try volume.createFile("Indexed/deep/er/walrus too.txt")
        let index = makeIndex(storage)
        try await index.addLocation(location)
        await index.waitUntilIdle()
        func walruses() async throws -> [String] {
            names(try await index.candidates(under: location, recursive: true, query: TestSupport.parse("walrus"), includesHiddenItems: false))
        }
        #expect(try await walruses() == ["inside walrus.txt", "walrus too.txt"])
        // No descriptor is held on the location's path (WatchRoot would hold Indexed and above).
        #expect(FileEventStreamTests.descriptorCount(inside: volume.url) == 0)
        try await Task.sleep(for: .milliseconds(300))

        #expect(rename(location.path, volume.url("Moved away").path) == 0)
        try await eventually(timeout: .seconds(10), "the renamed location's entries leave") { try await walruses().isEmpty }
        await index.waitUntilIdle()
        try await Task.sleep(for: .milliseconds(300))
        #expect(rename(volume.url("Moved away").path, location.path) == 0)
        try await eventually(timeout: .seconds(10), "the returned location is indexed again") {
            try await walruses() == ["inside walrus.txt", "walrus too.txt"]
        }
        await index.waitUntilIdle()
        try await Task.sleep(for: .milliseconds(300))
        try FileManager.default.removeItem(at: location)
        try await eventually(timeout: .seconds(10), "the removed location's entries leave") { try await walruses().isEmpty }
        await index.waitUntilIdle()
        #expect(index.locations().first?.state == .ready)
        try await index.deleteDatabase()
    }

    @Test func catchesUpAfterARelaunch() async throws {
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("before.txt")
        do {
            let index = makeIndex(storage)
            try await index.addLocation(volume.url)
            await index.waitUntilIdle()
            try await Task.sleep(for: .milliseconds(600))
        }
        // "Quit", change files, "relaunch".
        try volume.createFile("while closed koala.txt")
        try FileManager.default.removeItem(at: volume.url("before.txt"))
        try await Task.sleep(for: .milliseconds(300))
        let reopened = makeIndex(storage)
        try await reopened.open()
        #expect(reopened.locations().count == 1)
        try await eventually(timeout: .seconds(6)) {
            let koala = try await reopened.candidates(under: volume.url, recursive: true, query: TestSupport.parse("koala"), includesHiddenItems: false)
            let before = try await reopened.candidates(under: volume.url, recursive: true, query: TestSupport.parse("before"), includesHiddenItems: false)
            return koala.count == 1 && before.isEmpty
        }
        try await reopened.deleteDatabase()
    }

    @Test func disablingDeletesTheDatabase() async throws {
        // CHECK SRCH-106: disabling the index removes its database folder.
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("a.txt")
        let index = makeIndex(storage)
        try await index.addLocation(volume.url)
        await index.waitUntilIdle()
        #expect(FileManager.default.fileExists(atPath: index.databaseURL.path))
        try await index.deleteDatabase()
        #expect(!FileManager.default.fileExists(atPath: storage.url("NameIndex").path))
        #expect(index.locations().isEmpty)
    }

    @Test func settingLocationsAddsAndRemoves() async throws {
        let storage = try TemporaryDirectory()
        let first = try TemporaryDirectory()
        let second = try TemporaryDirectory()
        try first.createFile("one.txt")
        try second.createFile("two.txt")
        let index = makeIndex(storage)
        try await index.setLocations([first.url, second.url])
        await index.waitUntilIdle()
        #expect(index.readyLocations().count == 2)
        try await index.setLocations([second.url])
        #expect(index.readyLocations().map(\.path) == [SearchPaths.path(of: second.url)])
        #expect(try await index.candidates(under: first.url, recursive: true, query: .all, includesHiddenItems: true).isEmpty)
        try await index.rebuild(second.url)
        await index.waitUntilIdle()
        #expect(index.readyLocations().count == 1)
        try await index.deleteDatabase()
    }

    @Test func automaticAdditionRule() {
        // SRCH-104: 5 different days within 30 days.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let now = TestSupport.now
        let fiveDays = (0..<5).map { now.addingTimeInterval(-Double($0) * 86_400 * 3) }
        let fourDays = Array(fiveDays.prefix(4)) + [fiveDays[0].addingTimeInterval(60)]
        let old = (0..<5).map { now.addingTimeInterval(-Double(31 + $0) * 86_400) }
        #expect(NameIndex.qualifiesForAutomaticAddition(visitDates: fiveDays, now: now, calendar: calendar))
        #expect(!NameIndex.qualifiesForAutomaticAddition(visitDates: fourDays, now: now, calendar: calendar))
        #expect(!NameIndex.qualifiesForAutomaticAddition(visitDates: old, now: now, calendar: calendar))
    }

    @Test func automaticLocationsAreMarkedAndNeverReAddedAfterRemoval() async throws {
        let storage = try TemporaryDirectory()
        let folder = try TemporaryDirectory()
        try folder.createFile("x.txt")
        let index = makeIndex(storage)
        let now = TestSupport.now
        let visits = (0..<5).map { now.addingTimeInterval(-Double($0) * 86_400) }
        #expect(!(try await index.considerAutomaticAddition(of: folder.url, visitDates: visits, now: now, isIndexedBySpotlight: true)))
        #expect(try await index.considerAutomaticAddition(of: folder.url, visitDates: visits, now: now, isIndexedBySpotlight: false))
        await index.waitUntilIdle()
        let location = try #require(index.locations().first)
        #expect(location.isAutomatic)
        #expect(LocalizationOverride.withLanguage("en") { location.automaticLabel } == "Added automatically")
        #expect(LocalizationOverride.withLanguage("de") { location.automaticLabel } == "Automatisch hinzugefügt")
        try await index.removeLocation(folder.url)
        #expect(!(try await index.considerAutomaticAddition(of: folder.url, visitDates: visits, now: now, isIndexedBySpotlight: false)))
        #expect(index.locations().isEmpty)
        // A manual addition is still possible and clears the removal mark.
        try await index.addLocation(folder.url)
        await index.waitUntilIdle()
        #expect(index.locations().first?.isAutomatic == false)
        try await index.deleteDatabase()
    }

    @Test func buildsPauseWhileBackgroundWorkIsNotAllowed() async throws {
        // SRCH-105
        let storage = try TemporaryDirectory()
        let volume = try TemporaryDirectory()
        try volume.createFile("a.txt")
        let power = FakePowerStateProvider(PowerState(isLowPowerModeEnabled: true))
        let index = makeIndex(storage, scheduler: BackgroundWorkScheduler(provider: power, pollInterval: .milliseconds(20)))
        try await index.addLocation(volume.url)
        try await Task.sleep(for: .milliseconds(200))
        #expect(index.locations().first?.state == .building)
        power.set(PowerState())
        await index.waitUntilIdle()
        #expect(index.locations().first?.state == .ready)
        try await index.deleteDatabase()
    }

    @Test func largeIndexesAnswerInUnderASecond() async throws {
        // CHECK SRCH-106: 100,000 files (fake enumeration), name search < 1 s (generous Debug factor 3).
        let storage = try TemporaryDirectory()
        var tree: [String: [FileItem]] = ["/vol": (0..<100).map { FakeDirectoryEnumerator.folder("/vol/d\($0)") }]
        for folder in 0..<100 {
            tree["/vol/d\(folder)"] = (0..<1_000).map { FakeDirectoryEnumerator.file("/vol/d\(folder)/file \(folder)-\($0) \($0 % 97 == 0 ? "needle" : "hay").dat") }
        }
        let index = makeIndex(storage, enumerator: FakeDirectoryEnumerator(tree: tree))
        try await index.addLocation(URL(fileURLWithPath: "/vol", isDirectory: true))
        await index.waitUntilIdle()
        #expect(index.locations().first?.itemCount == 100_100)
        let clock = ContinuousClock()
        let start = clock.now
        let found = try await index.candidates(under: URL(fileURLWithPath: "/vol"), recursive: true, query: TestSupport.parse("needle"), includesHiddenItems: false)
        let elapsed = clock.now - start
        #expect(found.count == 100 * 11)
        #expect(elapsed < .seconds(3), "\(elapsed)")
        try await index.deleteDatabase()
    }

    @Test func trigramNeedles() {
        #expect(NameIndex.trigramNeedles(for: TestSupport.parse("ab report")) == ["report"])
        #expect(NameIndex.trigramNeedles(for: TestSupport.parse("IMG_*2024*")) == ["IMG_"])
        #expect(NameIndex.trigramNeedles(for: TestSupport.parse("kind:picture")).isEmpty)
        #expect(NameIndex.trigramNeedles(for: TestSupport.parse("AC:DC")) == ["AC/DC"])
    }

    @Test func eventPathsAreRebasedOntoTheLocation() {
        // FSEvents reports `/private/var/…` for a location registered as `/var/…`, also for
        // items that no longer exist (deletions, old names of renames).
        let location = "/var/folders/xy/T/Volume"
        let resolved = "/private/var/folders/xy/T/Volume"
        #expect(NameIndex.indexPath(ofEvent: resolved + "/gone.txt", location: location, resolvedLocation: resolved) == location + "/gone.txt")
        #expect(NameIndex.indexPath(ofEvent: resolved, location: location, resolvedLocation: resolved) == location)
        #expect(NameIndex.indexPath(ofEvent: location + "/a/b.txt", location: location, resolvedLocation: resolved) == location + "/a/b.txt")
        #expect(NameIndex.indexPath(ofEvent: "/private/var/folders/xy/T/Other/c.txt", location: location, resolvedLocation: resolved) == nil)
        #expect(NameIndex.indexPath(ofEvent: resolved + "x/c.txt", location: location, resolvedLocation: resolved) == nil)
        #expect(NameIndex.indexPath(ofEvent: "/Volumes/Data/c.txt", location: "/Volumes/Data", resolvedLocation: "/Volumes/Data") == "/Volumes/Data/c.txt")
        #expect(NameIndex.resolvedPath("/definitely/missing/path") == "/definitely/missing/path")
    }
}
