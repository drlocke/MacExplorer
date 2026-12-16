import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `SearchConnectorStore` (SRCH-094): the user's OpenSearch connectors in `search-connectors.json`.
@Suite(.timeLimit(.minutes(3)))
struct SearchConnectorStoreTests {
    static let wiki = SearchConnector(shortName: "Wiki", description: "The wiki", template: "https://wiki.example.com/search?q={searchTerms}&format=rss")
    static let news = SearchConnector(shortName: "News", template: "https://news.example.com/feed?q={searchTerms}", resultType: "application/atom+xml")

    @Test func connectorsSurviveARelaunchInOrder() async throws {
        let fixture = try StoreFixture()
        let store = SearchConnectorStore.openSynchronously(fixture.environment)
        #expect(store.loadStatus == .created && store.connectors.isEmpty)
        store.add(Self.wiki)
        store.add(Self.news)
        await store.flush()
        let json = try fixture.storeJSON(StoreFileName.searchConnectors)
        #expect(json["version"] as? Int == 1)
        let reopened = SearchConnectorStore.openSynchronously(fixture.environment)
        #expect(reopened.connectors == [Self.wiki, Self.news])
        #expect(reopened.connector(withID: Self.news.id)?.resultType == "application/atom+xml")
    }

    @Test func aConnectorWithTheSameTemplateReplacesTheOldOne() throws {
        let fixture = try StoreFixture()
        let store = SearchConnectorStore.openSynchronously(fixture.environment)
        store.add(Self.wiki)
        store.add(Self.news)
        let renamed = SearchConnector(shortName: "Wiki (new)", template: Self.wiki.template)
        #expect(store.add(renamed) == Self.wiki)
        #expect(store.connectors.map(\.shortName) == ["Wiki (new)", "News"], "the replacement keeps the place")
    }

    @Test func removeRestoreAndMove() throws {
        let fixture = try StoreFixture()
        let store = SearchConnectorStore.openSynchronously(fixture.environment)
        store.add(Self.wiki)
        store.add(Self.news)
        let removed = try #require(store.remove(Self.wiki.id))
        #expect(removed.index == 0 && store.connectors == [Self.news])
        #expect(store.remove(UUID()) == nil)
        store.restore(removed)
        #expect(store.connectors == [Self.wiki, Self.news])
        store.restore(removed)
        #expect(store.connectors.count == 2, "restoring twice adds nothing")
        store.move(from: 0, to: 1)
        #expect(store.connectors == [Self.news, Self.wiki])
    }

    @Test func changesAreBroadcastAndResetEmptiesTheList() async throws {
        let fixture = try StoreFixture()
        let store = SearchConnectorStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        try await eventually { recorder.elements.count == 1 }
        store.add(Self.wiki)
        try await eventually { recorder.elements.last == [Self.wiki] }
        await store.flush()
        store.reset()
        #expect(store.connectors.isEmpty)
        #expect(!fixture.storeFileExists(StoreFileName.searchConnectors))
        try await eventually { recorder.elements.last?.isEmpty == true }
    }

    @Test func unreadableEntriesAreSkipped() throws {
        let fixture = try StoreFixture()
        let valid = try String(decoding: JSONEncoder().encode(Self.wiki), as: UTF8.self)
        try fixture.writeStoreFile(StoreFileName.searchConnectors, #"{"version": 1, "connectors": [\#(valid), {"shortName": 3}]}"#)
        let store = SearchConnectorStore.openSynchronously(fixture.environment)
        #expect(store.connectors == [Self.wiki])
    }

    @Test func theStoreSetOpensIt() async throws {
        let fixture = try StoreFixture()
        let set = await StoreSet.open(fixture.environment, options: StoreSet.Options(
            settings: SettingsFixture().options(), quickAccess: fixture.quickAccessOptions, recentItems: fixture.recentItemsOptions(),
            tagColorResolver: StaticTagColorResolver(), savedSearchDirectory: fixture.url("Saved Searches")
        ))
        set.searchConnectors.add(Self.news)
        #expect(set.persistentStores.contains { ($0 as? SearchConnectorStore) === set.searchConnectors })
        await set.flushAll()
        #expect(fixture.storeFileExists(StoreFileName.searchConnectors))
    }
}
