import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `AddressHistoryStore` (NAV-062, NAV-064, D-35).
@Suite(.timeLimit(.minutes(3)))
struct AddressHistoryStoreTests {
    @Test func keepsTwentyFiveNewestFirstAndMovesReenteredEntriesToTheTop() throws {
        let fixture = try StoreFixture()
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        for index in 0..<26 {
            #expect(store.record("~/Folder\(index)", resolvedTarget: "/Users/alex/Folder\(index)"))
            fixture.clock.advance(by: 1)
        }
        #expect(store.entries.count == 25)
        #expect(store.entries.first?.text == "~/Folder25")
        #expect(!store.entries.contains { $0.text == "~/Folder0" })
        store.record("/USERS/ALEX/folder10", resolvedTarget: "/Users/alex/Folder10")
        #expect(store.entries.count == 25)
        #expect(store.entries.first?.text == "/USERS/ALEX/folder10")
        #expect(store.entries.filter { foldedKey($0.target) == foldedKey("/Users/alex/Folder10") }.count == 1)
    }

    @Test func entriesKeepTheInputForm() throws {
        let fixture = try StoreFixture()
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        store.record("%APPDATA%", resolvedTarget: "/Users/alex/Library/Application Support")
        store.record(#"\\server\share"#, resolvedTarget: "smb://server/share")
        #expect(store.entries.map(\.text) == [#"\\server\share"#, "%APPDATA%"])
        #expect(store.entries.first?.date == fixture.clock.now)
    }

    @Test func blankInputAndDisabledRecordingAddNothing() throws {
        let fixture = try StoreFixture()
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        store.record("~/kept", resolvedTarget: "/Users/alex/kept")
        #expect(!store.record("   ", resolvedTarget: "/"))
        store.isRecordingEnabled = false
        #expect(!store.record("~/new", resolvedTarget: "/Users/alex/new"))
        #expect(store.entries.map(\.text) == ["~/kept"])
    }

    @Test func historyIsSharedAndSurvivesARelaunch() async throws {
        let fixture = try StoreFixture()
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        let windowA = StreamRecorder(store.changes())
        let windowB = StreamRecorder(store.changes())
        store.record("~/Documents", resolvedTarget: "/Users/alex/Documents")
        try await eventually { windowA.elements.last?.count == 1 && windowB.elements.last?.count == 1 }
        await store.flush()
        let reopened = AddressHistoryStore.openSynchronously(fixture.environment)
        #expect(reopened.entries.map(\.text) == ["~/Documents"])
        #expect(try fixture.storeJSON(StoreFileName.addressHistory)["version"] as? Int == 1)
    }

    @Test func singleEntriesAndTheWholeHistoryCanBeRemoved() throws {
        let fixture = try StoreFixture()
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        store.record("a", resolvedTarget: "/a")
        store.record("b", resolvedTarget: "/b")
        store.remove(try #require(store.entries.first))
        #expect(store.entries.map(\.text) == ["a"])
        store.removeAll()
        #expect(store.entries.isEmpty)
    }

    @Test func corruptFileGivesAnEmptyHistory() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.addressHistory, "nope")
        let store = AddressHistoryStore.openSynchronously(fixture.environment)
        #expect(store.entries.isEmpty)
        #expect(store.loadStatus.recoveredFromCorruption)
    }
}

/// `SearchHistoryStore` (SRCH-084, SRCH-086, SRCH-087).
@Suite(.timeLimit(.minutes(3)))
struct SearchHistoryStoreTests {
    @Test func keepsFiftyShowsTenAndMergesCaseInsensitively() throws {
        let fixture = try StoreFixture()
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        for index in 0..<55 { store.record("query \(index)") }
        #expect(store.storedEntries.count == 50)
        #expect(store.recentEntries().count == 10)
        #expect(store.recentEntries().first?.query == "query 54")
        store.record("report")
        store.record("other")
        store.record("Report")
        #expect(store.recentEntries().first?.query == "Report")
        #expect(store.storedEntries.filter { foldedKey($0.query) == "report" }.count == 1)
        #expect(SearchHistoryStore.minimumLiveDwell == .seconds(2))
    }

    @Test func blankQueriesAreNotRecorded() throws {
        let fixture = try StoreFixture()
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        #expect(!store.record("  "))
        #expect(store.storedEntries.isEmpty)
    }

    @Test func turningHistoryOffRecordsNothingHidesTheListAndKeepsTheFile() async throws {
        let fixture = try StoreFixture()
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        store.record("kept")
        await store.flush()
        store.isRecordingEnabled = false
        #expect(!store.record("secret"))
        #expect(store.recentEntries().isEmpty)
        #expect(store.storedEntries.map(\.query) == ["kept"])
        await store.flush()
        let json = try fixture.storeJSON(StoreFileName.searchHistory)
        #expect((json["entries"] as? [[String: Any]])?.first?["query"] as? String == "kept")
        store.isRecordingEnabled = true
        #expect(store.recentEntries().map(\.query) == ["kept"])
    }

    @Test func historyIsSharedAndSurvivesARelaunch() async throws {
        let fixture = try StoreFixture()
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.record("invoice")
        try await eventually { recorder.elements.last?.first?.query == "invoice" }
        store.flushSynchronously()
        #expect(SearchHistoryStore.openSynchronously(fixture.environment).recentEntries().map(\.query) == ["invoice"])
    }

    @Test func corruptHistoryIsReplacedByAnEmptyOne() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.searchHistory, "\u{0}\u{1}")
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        #expect(store.storedEntries.isEmpty)
        #expect(store.record("works"))
    }

    @Test func removeAndClear() throws {
        let fixture = try StoreFixture()
        let store = SearchHistoryStore.openSynchronously(fixture.environment)
        store.record("a")
        store.record("b")
        store.remove("A")
        #expect(store.storedEntries.map(\.query) == ["b"])
        store.removeAll()
        #expect(store.storedEntries.isEmpty)
    }
}

/// `RecentDestinationsStore` (OPS-019).
@Suite(.timeLimit(.minutes(3)))
struct RecentDestinationsStoreTests {
    @Test func keepsTenNewestFirstWithoutDuplicates() async throws {
        let fixture = try StoreFixture()
        let store = RecentDestinationsStore.openSynchronously(fixture.environment)
        var folders: [URL] = []
        for index in 0..<11 {
            let folder = try fixture.folder("Dest\(index)")
            folders.append(folder)
            await store.record(folder, operation: index.isMultiple(of: 2) ? .copyTo : .moveTo)
        }
        await store.record(folders[5], operation: .extractTo)
        let destinations = await store.destinations()
        #expect(destinations.count == 10)
        #expect(destinations.first?.url.lastPathComponent == "Dest5")
        #expect(destinations.first?.destination.operation == .extractTo)
        #expect(Set(destinations.map(\.url.path)).count == 10)
        #expect(!destinations.contains { $0.url.lastPathComponent == "Dest0" })
    }

    @Test func renamedFoldersFollowAndDeletedOnesDisappear() async throws {
        let fixture = try StoreFixture()
        let store = RecentDestinationsStore.openSynchronously(fixture.environment)
        let renamed = try fixture.folder("Target")
        let deleted = try fixture.folder("Deleted")
        await store.record(renamed, operation: .moveTo)
        await store.record(deleted, operation: .copyTo)
        let newURL = fixture.url("Target Renamed")
        try FileManager.default.moveItem(at: renamed, to: newURL)
        try FileManager.default.removeItem(at: deleted)
        let destinations = await store.destinations()
        #expect(destinations.map(\.url.path) == [newURL.path])
        #expect(destinations[0].isEnabled)
        #expect(store.storedDestinations.count == 1)
    }

    @Test func unmountedVolumesAreKeptDisabled() async throws {
        let fixture = try StoreFixture()
        let store = RecentDestinationsStore.openSynchronously(fixture.environment)
        let volume = "NotMounted-\(UUID().uuidString)"
        await store.record(URL(fileURLWithPath: "/Volumes/\(volume)/Projects", isDirectory: true), operation: .copyTo)
        let destinations = await store.destinations()
        #expect(destinations.count == 1)
        #expect(destinations[0].isEnabled == false)
        #expect(destinations[0].volumeName == volume)
    }

    @Test func clearHistoryRoundTripAndCorruptFile() async throws {
        let fixture = try StoreFixture()
        let store = RecentDestinationsStore.openSynchronously(fixture.environment)
        await store.record(try fixture.folder("Kept"), operation: .copyTo, displayName: "Kept Folder")
        store.flushSynchronously()
        let reopened = RecentDestinationsStore.openSynchronously(fixture.environment)
        #expect(reopened.storedDestinations.first?.displayName == "Kept Folder")
        reopened.removeAll()
        #expect(reopened.storedDestinations.isEmpty)
        try fixture.writeStoreFile(StoreFileName.recentDestinations, "{\"version\": 1, \"destinations\": 5}")
        let recovered = RecentDestinationsStore.openSynchronously(fixture.environment)
        #expect(recovered.storedDestinations.isEmpty)
    }
}

/// `CommandUsageStore` (PAL-006).
@Suite(.timeLimit(.minutes(3)))
struct CommandUsageStoreTests {
    @Test func theLastUsedEntryComesFirstAndOftenUsedOnesScoreHigher() throws {
        let fixture = try StoreFixture()
        let store = CommandUsageStore.openSynchronously(fixture.environment)
        for key in ["command:file.rename", "command:file.rename", "command:file.rename", "folder:/Users/alex/Downloads"] {
            #expect(store.record(key))
            fixture.clock.advance(by: 60)
        }
        #expect(store.recentKeys == ["folder:/Users/alex/Downloads", "command:file.rename"])
        let scores = store.scores()
        #expect(scores["command:file.rename", default: 0] > scores["folder:/Users/alex/Downloads", default: 0])
        #expect(scores["command:file.copy"] == nil)
        fixture.clock.advance(by: 60 * 24 * 3600)
        #expect(store.scores()["command:file.rename", default: 0] < scores["command:file.rename", default: 0], "the past fades")
    }

    @Test func entriesAndUsesAreLimitedAndSurviveARelaunch() async throws {
        let fixture = try StoreFixture()
        let store = CommandUsageStore.openSynchronously(fixture.environment)
        for index in 0..<(CommandUsageStore.limit + 5) { store.record("command:\(index)") }
        for _ in 0..<(CommandUsageStore.visitLimit + 5) { store.record("command:last") }
        #expect(store.storedEntries.count == CommandUsageStore.limit)
        #expect(store.storedEntries.first?.visits.count == CommandUsageStore.visitLimit)
        #expect(!store.recentKeys.contains("command:0"))
        await store.flush()
        let reopened = await CommandUsageStore.open(fixture.environment)
        #expect(reopened.recentKeys == store.recentKeys)
    }

    @Test func nothingIsRecordedOrOfferedWhileTheHistoryIsOff() throws {
        let fixture = try StoreFixture()
        let store = CommandUsageStore.openSynchronously(fixture.environment)
        store.record("command:file.rename")
        store.isRecordingEnabled = false
        #expect(!store.record("command:file.copy"))
        #expect(store.recentKeys.isEmpty && store.scores().isEmpty)
        store.isRecordingEnabled = true
        #expect(store.recentKeys == ["command:file.rename"])
        #expect(!store.record(""))
        store.removeAll()
        #expect(store.storedEntries.isEmpty)
    }
}
