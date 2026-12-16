import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// The shared persistence engine: versioned JSON, atomic coalesced writes, migrations with
/// backups, corruption recovery and preserved unknown keys (plan §4.8, Appendix B §B.5.3/§B.5.4).
@Suite(.timeLimit(.minutes(3)))
struct DocumentFileTests {
    struct Sample: StoreDocument {
        static let currentVersion = 2
        static let knownKeys: Set<String> = ["items"]
        var items: [String] = []
    }

    private func configuration(_ fixture: StoreFixture, interval: Duration = .milliseconds(30), migrations: [Int: SettingsMigration.Step] = [:]) -> DocumentFile.Configuration {
        DocumentStore<Sample>.fileConfiguration(directory: fixture.directory, fileName: "sample.json", coalescingInterval: interval, clock: fixture.clock.storeClock, migrations: migrations)
    }

    @Test func missingFileStartsWithDefaultsAndWritesNothing() throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample(items: ["default"]) }
        #expect(store.status == .created)
        #expect(store.document.items == ["default"])
        store.flushSynchronously()
        #expect(!fixture.storeFileExists("sample.json"))
    }

    @Test func changesAreCoalescedIntoOneAtomicWrite() async throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture, interval: .milliseconds(200))) { Sample() }
        for index in 0..<20 { store.mutate { $0.items.append("\(index)") } }
        #expect(store.file.hasPendingWrite)
        #expect(!fixture.storeFileExists("sample.json"))
        try await eventually(timeout: .seconds(5)) { fixture.storeFileExists("sample.json") }
        #expect(store.file.writeCount == 1)
        let json = try fixture.storeJSON("sample.json")
        #expect(json["version"] as? Int == 2)
        #expect((json["items"] as? [String])?.count == 20)
    }

    @Test func flushWritesImmediatelyAndIdenticalBytesAreNotRewritten() throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture, interval: .seconds(60))) { Sample() }
        store.mutate { $0.items = ["a"] }
        store.flushSynchronously()
        #expect(store.file.writeCount == 1)
        store.scheduleSave()
        store.flushSynchronously()
        #expect(store.file.writeCount == 1)
        let unchanged = store.mutate { $0.items = ["a"] }
        #expect(!unchanged.changed)
    }

    @Test func documentRoundTripsThroughTheFile() throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        store.mutate { $0.items = ["x", "y"] }
        store.flushSynchronously()
        let reopened = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        #expect(reopened.status == .loaded)
        #expect(reopened.document.items == ["x", "y"])
    }

    @Test func unreadableFileIsQuarantinedAndDefaultsApply() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", "{ not json")
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample(items: ["default"]) }
        #expect(store.status.recoveredFromCorruption)
        #expect(store.document.items == ["default"])
        #expect(!fixture.storeFileExists("sample.json"))
        let backups = fixture.backups()
        #expect(backups.count == 1)
        #expect(backups[0].hasPrefix("sample-corrupt-"))
        #expect(try String(contentsOf: fixture.directory.backupsURL.appendingPathComponent(backups[0]), encoding: .utf8) == "{ not json")
    }

    @Test func undecodableDocumentIsQuarantined() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"version": 2, "items": "not a list"}"#)
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        #expect(store.status.recoveredFromCorruption)
        #expect(fixture.backups().contains { $0.hasPrefix("sample-corrupt-") })
    }

    @Test func nonObjectDocumentIsQuarantined() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", "[1, 2, 3]")
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        #expect(store.status.recoveredFromCorruption)
    }

    @Test func unknownKeysArePreservedOnEveryWrite() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"version": 2, "items": ["a"], "future": {"nested": [1, true]}}"#)
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        store.mutate { $0.items.append("b") }
        store.flushSynchronously()
        let json = try fixture.storeJSON("sample.json")
        #expect(json["items"] as? [String] == ["a", "b"])
        let future = try #require(json["future"] as? [String: Any])
        #expect((future["nested"] as? [Any])?.count == 2)
    }

    @Test func newerVersionIsReadBestEffortBackedUpAndNeverLowered() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"version": 7, "items": ["a"], "newField": 1}"#)
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        #expect(store.status == .newerVersion(7))
        #expect(store.document.items == ["a"])
        #expect(fixture.backups().contains { $0.hasPrefix("sample-v7-") })
        store.mutate { $0.items.append("b") }
        store.flushSynchronously()
        let json = try fixture.storeJSON("sample.json")
        #expect(json["version"] as? Int == 7)
        #expect(json["newField"] as? Int == 1)
    }

    @Test func olderVersionIsBackedUpMigratedAndWrittenBack() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"version": 1, "entries": ["old"]}"#)
        let migrations: [Int: SettingsMigration.Step] = [1: { values in SettingsMigration.renameKey("entries", to: "items", in: &values) }]
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture, migrations: migrations)) { Sample() }
        #expect(store.status == .migrated(fromVersion: 1))
        #expect(store.document.items == ["old"])
        #expect(fixture.backups().contains { $0.hasPrefix("sample-v1-") })
        let json = try fixture.storeJSON("sample.json")
        #expect(json["version"] as? Int == 2)
        #expect(json["items"] as? [String] == ["old"])
        #expect(json["entries"] == nil)
        // Running the migration again (re-open) changes nothing.
        let again = DocumentStore<Sample>.openSynchronously(configuration(fixture, migrations: migrations)) { Sample() }
        #expect(again.status == .loaded)
        #expect(again.document.items == ["old"])
    }

    @Test func onlyTheLastThreeMigrationBackupsAreKept() throws {
        let fixture = try StoreFixture()
        let migrations: [Int: SettingsMigration.Step] = [1: { _ in }]
        for round in 0..<5 {
            try fixture.writeStoreFile("sample.json", #"{"version": 1, "items": ["\#(round)"]}"#)
            fixture.clock.advance(by: 60)
            _ = DocumentStore<Sample>.openSynchronously(configuration(fixture, migrations: migrations)) { Sample() }
        }
        #expect(fixture.backups().filter { $0.hasPrefix("sample-v1-") }.count == 3)
    }

    @Test func missingVersionReadsAsVersionOne() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"items": ["legacy"]}"#)
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        #expect(store.document.items == ["legacy"])
    }

    @Test func resetDeletesTheFileAndDropsPendingWrites() async throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture, interval: .milliseconds(100))) { Sample(items: ["d"]) }
        store.mutate { $0.items = ["x"] }
        store.flushSynchronously()
        store.mutate { $0.items = ["y"] }
        store.reset()
        #expect(!fixture.storeFileExists("sample.json"))
        #expect(store.document.items == ["d"])
        try await Task.sleep(for: .milliseconds(250))
        #expect(!fixture.storeFileExists("sample.json"))
    }

    @Test func openingAsynchronouslyReadsTheSameDocument() async throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile("sample.json", #"{"version": 2, "items": ["async"]}"#)
        let store = await DocumentStore<Sample>.open(configuration(fixture)) { Sample() }
        #expect(store.document.items == ["async"])
    }

    @Test func concurrentMutationsAreSerialized() async throws {
        let fixture = try StoreFixture()
        let store = DocumentStore<Sample>.openSynchronously(configuration(fixture)) { Sample() }
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask { store.mutate { $0.items.append("\(index)") } }
            }
        }
        #expect(store.document.items.count == 200)
        await store.flush()
        let json = try fixture.storeJSON("sample.json")
        #expect((json["items"] as? [String])?.count == 200)
    }
}

struct BackupFolderTests {
    @Test func namesCarryAUTCTimestampAndAreMadeUnique() throws {
        let fixture = try StoreFixture()
        let clock = TestClock(Date(timeIntervalSince1970: 1_790_000_000))
        let folder = BackupFolder(url: fixture.directory.backupsURL, clock: clock.storeClock)
        let name = folder.timestampedName("settings-v1")
        #expect(name == "settings-v1-" + JSONCoding.timestamp(clock.now) + ".json")
        let first = try folder.write(Data("1".utf8), named: name)
        let second = try folder.write(Data("2".utf8), named: name)
        #expect(first != second)
        #expect(second.lastPathComponent.hasSuffix("-2.json"))
    }

    @Test func timestampFormatIsYearMonthDayDashHourMinuteSecond() {
        let date = Date(timeIntervalSince1970: 0)
        #expect(JSONCoding.timestamp(date) == "19700101-000000")
    }

    @Test func pruneKeepsTheNewestFiles() throws {
        let fixture = try StoreFixture()
        let clock = TestClock()
        let folder = BackupFolder(url: fixture.directory.backupsURL, clock: clock.storeClock)
        var written: [String] = []
        for _ in 0..<5 {
            written.append(try folder.write(Data(), named: folder.timestampedName("x-v1")).lastPathComponent)
            clock.advance(by: 1)
        }
        folder.prune(prefix: "x-v", keep: 3)
        #expect(folder.files(withPrefix: "x-v") == Array(written.suffix(3)))
    }

    @Test func sortKeyOrdersByTimestampAndCounter() {
        let names = ["a-20260101-000002.json", "a-20260101-000001-3.json", "a-20260101-000001.json", "a-20260101-000001-2.json"]
        let sorted = names.sorted { BackupFolder.sortKey($0) < BackupFolder.sortKey($1) }
        #expect(sorted == ["a-20260101-000001.json", "a-20260101-000001-2.json", "a-20260101-000001-3.json", "a-20260101-000002.json"])
    }
}

struct JSONCodingTests {
    struct Dated: Codable, Equatable {
        var date: Date
        var data: Data
    }

    @Test func datesRoundTripLosslesslyAsISO8601() throws {
        let value = Dated(date: Date(timeIntervalSinceReferenceDate: 812_345_678.125), data: Data([1, 2, 3]))
        let encoded = try JSONCoding.encode(value)
        let text = String(decoding: encoded, as: UTF8.self)
        #expect(text.contains("T"))
        #expect(text.contains("AQID"))
        #expect(try JSONCoding.decode(Dated.self, from: encoded) == value)
    }

    @Test func referenceDateNumbersAreAccepted() throws {
        let decoded = try JSONCoding.decode(Dated.self, from: Data(#"{"date": 1000, "data": ""}"#.utf8))
        #expect(decoded.date == Date(timeIntervalSinceReferenceDate: 1000))
    }

    @Test func lossyArraysDropBadElements() throws {
        struct Holder: Decodable {
            var values: [Int]
            enum CodingKeys: String, CodingKey { case values }
            init(from decoder: any Decoder) throws {
                values = try decoder.container(keyedBy: CodingKeys.self).decodeLossyArray(Int.self, forKey: .values)
            }
        }
        let holder = try JSONDecoder().decode(Holder.self, from: Data(#"{"values": [1, "x", 3, null, 5]}"#.utf8))
        #expect(holder.values == [1, 3, 5])
    }

    @Test func foldedKeysIgnoreCaseWidthAndNormalization() {
        #expect(foldedKey("Report") == foldedKey("REPORT"))
        #expect(foldedKey("Wo\u{0308}rk") == foldedKey("Wörk"))
        #expect(foldedKey("Grün") != foldedKey("Grun"))
    }
}
