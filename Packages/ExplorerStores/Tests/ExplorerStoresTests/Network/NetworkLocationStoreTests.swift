import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `NetworkLocationStore` (DEV-044, DEV-045, DEV-048, DEV-049).
@Suite(.timeLimit(.minutes(3)))
struct NetworkLocationStoreTests {
    private func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

    @Test func mappingsArePersistedWithoutPasswords() async throws {
        let fixture = try StoreFixture()
        do {
            let store = NetworkLocationStore.openSynchronously(fixture.environment)
            store.saveMapping(.init(url: try url("smb://alex:secret@nas.local/Projects"), label: "Z:"))
            await store.flush()
        }
        let text = try String(contentsOf: fixture.storeFile(StoreFileName.networkLocations), encoding: .utf8)
        #expect(!text.contains("secret"))
        let reopened = NetworkLocationStore.openSynchronously(fixture.environment)
        let mapping = try #require(reopened.mappedDrives.first)
        #expect(mapping.url.absoluteString == "smb://alex@nas.local/Projects")
        #expect(mapping.reconnectAtLogin)
        #expect(mapping.label == "Z:")
        #expect(reopened.recentServers.map(\.absoluteString) == ["smb://alex@nas.local/Projects"])
    }

    @Test func displayNamesFollowTheAddressStyle() throws {
        let drive = NetworkLocationStore.MappedDrive(url: try url("smb://server/share"), label: "Z:")
        #expect(LocalizationOverride.withLanguage("en") { drive.defaultDisplayName(style: .unc) } == #"share (\\server) (Z:)"#)
        #expect(LocalizationOverride.withLanguage("en") { drive.defaultDisplayName(style: .url) } == "share on server (Z:)")
        #expect(LocalizationOverride.withLanguage("de") { drive.defaultDisplayName(style: .url) } == "share auf server (Z:)")
        let unlabeled = NetworkLocationStore.MappedDrive(url: try url("smb://server/share"))
        #expect(LocalizationOverride.withLanguage("en") { unlabeled.title(style: .url) } == "share on server")
        var named = unlabeled
        named.displayName = "Team"
        #expect(named.title(style: .unc) == "Team")
    }

    @Test func savingTheSameShareUpdatesInsteadOfDuplicating() throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        let first = store.saveMapping(.init(url: try url("smb://nas/Share"), label: "Y:"))
        let second = store.saveMapping(.init(url: try url("SMB://NAS/Share/"), label: "Z:"))
        #expect(store.mappedDrives.count == 1)
        #expect(second.id == first.id)
        #expect(store.mappedDrives[0].label == "Z:")
        #expect(store.mapping(for: try url("smb://nas/share")) != nil)
    }

    @Test func reconnectFlagConnectionRecordAndDisconnect() throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        let kept = store.saveMapping(.init(url: try url("smb://nas/A")))
        let manual = store.saveMapping(.init(url: try url("smb://nas/B"), reconnectAtLogin: false))
        #expect(store.mappingsToReconnect.map(\.id) == [kept.id])
        store.setReconnectAtLogin(true, for: manual.id)
        #expect(store.mappingsToReconnect.count == 2)
        store.recordConnection(of: kept.id, mountPath: "/Volumes/A")
        #expect(store.mapping(mountedAt: "/Volumes/A")?.lastConnected == fixture.clock.now)
        let removed = try #require(store.removeMapping(kept.id))
        #expect(store.mappedDrives.map(\.id) == [manual.id])
        store.restore(removed)
        #expect(store.mappedDrives.map(\.id) == [kept.id, manual.id])
    }

    @Test func networkLocationsAreSavedRenamedAndRemoved() throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        let location = store.addNetworkLocation(.init(url: try url("ftp://anonymous:pw@ftp.example.com/pub"), name: "Mirror", anonymous: true))
        #expect(location.url.absoluteString == "ftp://anonymous@ftp.example.com/pub")
        let duplicate = store.addNetworkLocation(.init(url: try url("ftp://ftp.example.com/pub"), name: "Again"))
        #expect(duplicate.id == location.id)
        store.renameNetworkLocation(location.id, to: "  Public Mirror ")
        #expect(store.networkLocations.first?.name == "Public Mirror")
        store.renameNetworkLocation(location.id, to: "   ")
        #expect(store.networkLocations.first?.name == "Public Mirror")
        let removed = try #require(store.removeNetworkLocation(location.id))
        #expect(store.networkLocations.isEmpty)
        store.restore(removed)
        #expect(store.networkLocations.count == 1)
    }

    @Test func recentServersKeepTwentyMostRecentFirst() throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        for index in 0..<25 { store.recordRecentServer(try url("smb://server\(index)")) }
        store.recordRecentServer(try url("smb://server10"))
        #expect(store.recentServers.count == 20)
        #expect(store.recentServers.first?.absoluteString == "smb://server10")
        store.clearRecentServers()
        #expect(store.recentServers.isEmpty)
    }

    @Test func favoriteServersAndExportableURLsNeverCarryPasswords() throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        store.addFavoriteServer(try url("smb://alex:pw@nas"))
        store.addFavoriteServer(try url("smb://nas"))
        store.saveMapping(.init(url: try url("smb://nas/Share")))
        store.addNetworkLocation(.init(url: try url("https://dav.example.com/files"), name: "DAV"))
        #expect(store.favoriteServers.count == 1)
        let exported = store.exportableURLs.map(\.absoluteString)
        #expect(exported.allSatisfy { !$0.contains("pw") })
        #expect(Set(exported) == ["smb://nas/Share", "https://dav.example.com/files", "smb://alex@nas"])
        store.importFavoriteServers([try url("afp://old:pw@mac.local")], replacing: true)
        #expect(store.favoriteServers.map(\.absoluteString) == ["afp://old@mac.local"])
        store.removeFavoriteServer(try url("afp://mac.local"))
        #expect(store.favoriteServers.isEmpty)
    }

    @Test func passwordsInAHandEditedFileAreDroppedOnRead() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.networkLocations, #"{"version": 1, "recentServers": ["smb://u:p@host"], "favoriteServers": ["smb://u:p@host2"]}"#)
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        #expect(store.recentServers.map(\.absoluteString) == ["smb://u@host"])
        #expect(store.favoriteServers.map(\.absoluteString) == ["smb://u@host2"])
    }

    @Test func changesAndReset() async throws {
        let fixture = try StoreFixture()
        let store = NetworkLocationStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.saveMapping(.init(url: try url("smb://nas/C")))
        try await eventually { recorder.elements.last?.mappedDrives.count == 1 }
        store.flushSynchronously()
        store.reset()
        #expect(store.mappedDrives.isEmpty)
        #expect(!fixture.storeFileExists(StoreFileName.networkLocations))
    }
}
