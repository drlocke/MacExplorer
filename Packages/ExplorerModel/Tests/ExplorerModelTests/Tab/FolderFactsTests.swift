import ExplorerCore
import ExplorerModelTestSupport
import ExplorerSearch
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Folder info tips (VIEW-171), the cloud sync indicator (NAV-021), volume capacities
/// (VIEW-172, VIEWS-G261), `\\host` suggestions (NAV-060), the Recents section of addresses
/// (NAV-076), refresh after failures and cleared search results (VIEWS-G281).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct FolderFactsTests {
    // MARK: VIEW-171

    @Test func folderTipsListTheFirstNamesAndTheSize() async throws {
        let fixture = try await ModelFixture.make()
        let projects = fixture.home + "/Projects"
        for index in 1...6 { fixture.fileSystem.addFolder(projects + "/Folder \(index)") }
        fixture.fileSystem.addFile(projects + "/Folder 1/inner.bin", size: 500)
        for name in ["b.txt", "a.txt", "c10.txt", "c2.txt"] { fixture.fileSystem.addFile(projects + "/" + name, size: 100) }
        let folder = FileItem.folder(projects)
        let summary = try #require(await fixture.app.folderInfoSummary(of: folder, calculatesSize: true))
        #expect(summary.folderNames == ["Folder 1", "Folder 2", "Folder 3", "Folder 4", "Folder 5"])
        #expect(summary.hasMoreFolders)
        #expect(summary.fileNames == ["a.txt", "b.txt", "c2.txt", "c10.txt"], "natural order")
        #expect(!summary.hasMoreFiles)
        #expect(summary.size == 900 && !summary.sizeIsLowerBound)
        LocalizationOverride.withLanguage("en") {
            let lines = summary.lines(sizeUnits: .decimal, locale: Locale(identifier: "en_US"))
            #expect(lines.count == 3)
            #expect(lines[0].hasPrefix("Size: "))
            #expect(lines[1] == "Folders: Folder 1, Folder 2, Folder 3, Folder 4, Folder 5, …")
            #expect(lines[2] == "Files: a.txt, b.txt, c2.txt, c10.txt")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(summary.lines(sizeUnits: .decimal, locale: Locale(identifier: "de_DE"))[1].hasPrefix("Ordner: "))
        }
    }

    @Test func runningOutOfTimeGivesALowerBound() async throws {
        let fixture = try await ModelFixture.make()
        let root = fixture.home + "/Big"
        fixture.fileSystem.addFolder(root + "/Sub")
        fixture.fileSystem.addFile(root + "/Sub/x.bin", size: 50)
        fixture.fileSystem.addFile(root + "/top.bin", size: 10)
        let summary = try #require(await fixture.app.folderInfoSummary(of: FileItem.folder(root), calculatesSize: true, budget: 0))
        #expect(summary.size == 10 && summary.sizeIsLowerBound)
        LocalizationOverride.withLanguage("en") {
            #expect(summary.lines(sizeUnits: .decimal).first?.hasPrefix("Size: more than ") == true)
        }
    }

    @Test func emptyFoldersSayTheyAreEmptyAndSomeFoldersAreNeverEnumerated() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Empty")
        let empty = try #require(await fixture.app.folderInfoSummary(of: FileItem.folder(fixture.home + "/Empty"), calculatesSize: false))
        #expect(empty.isEmpty && empty.size == nil)
        LocalizationOverride.withLanguage("en") { #expect(empty.lines(sizeUnits: .decimal) == ["Empty folder"]) }
        LocalizationOverride.withLanguage("de") { #expect(empty.lines(sizeUnits: .decimal) == ["Leerer Ordner"]) }
        var dataless = FileItem.folder(fixture.home + "/Cloud")
        dataless.flags.insert(.dataless)
        #expect(await fixture.app.folderInfoSummary(of: dataless) == nil, "dataless folders are not enumerated")
        #expect(await fixture.app.folderInfoSummary(of: FileItem.file(fixture.home + "/a.txt")) == nil)
    }

    // MARK: NAV-021

    @Test func syncStatesMapToTheFourIndicators() {
        LocalizationOverride.withLanguage("en") {
            let upToDate = FolderSyncState(state: CloudItemState(availability: .available), providerName: "iCloud Drive", isICloudDrive: true)
            #expect(upToDate.kind == .upToDate && upToDate.symbolName == "icloud" && upToDate.offersICloudStorage)
            #expect(upToDate.accessibilityLabel.hasPrefix("Sync status: "))
            let uploading = FolderSyncState(state: CloudItemState(availability: .syncing, isUploading: true), providerName: nil, isICloudDrive: false)
            #expect(uploading.kind == .uploading && uploading.symbolName == "icloud.and.arrow.up" && !uploading.offersICloudStorage)
            let downloading = FolderSyncState(state: CloudItemState(availability: .syncing, isDownloading: true), providerName: nil, isICloudDrive: false)
            #expect(downloading.kind == .downloading && downloading.symbolName == "icloud.and.arrow.down")
            let failed = FolderSyncState(state: CloudItemState(availability: .error, errorMessage: "Quota exceeded"), providerName: "OneDrive",
                                         isICloudDrive: false)
            #expect(failed.kind == .error && failed.symbolName == "exclamationmark.icloud")
            #expect(failed.detailText.hasSuffix("\nQuota exceeded"))
            #expect(FolderSyncState.manageICloudStorageTitle == "Manage iCloud Storage…")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FolderSyncState.manageICloudStorageTitle == "iCloud-Speicher verwalten\u{00A0}…")
        }
        #expect(FolderSyncState.iCloudStorageSettingsURL != nil)
    }

    @Test func cloudFoldersReportTheirSyncState() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            let drive = root + "/Users/alex/Library/CloudStorage/OneDrive-Personal"
            fakes.fileSystem.addFolder(drive + "/Work")
            fakes.cloudRoots.set(roots: [Location.VolumeSnapshot.CloudRoot(path: drive, name: "OneDrive")], iCloudDrive: nil)
            fakes.cloud.setProvider("OneDrive", forFolder: drive)
            fakes.cloud.setSyncState(CloudItemState(availability: .syncing, isUploading: true), forFolder: drive + "/Work")
        }
        try await eventuallyOnMain("cloud roots load") { !fixture.app.cloudRoots.isEmpty }
        let window = try await fixture.openWindow(at: "Library/CloudStorage/OneDrive-Personal/Work")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the indicator appears") { tab.folderSyncState?.kind == .uploading }
        #expect(tab.folderSyncState?.providerName == "OneDrive")
        _ = await tab.navigate(to: fixture.location("Documents"), origin: .user)
        try await eventuallyOnMain("no indicator outside cloud folders") { tab.folderSyncState == nil }
    }

    // MARK: VIEW-172, VIEWS-G261

    private struct FixedReader: VolumeCapacityReading {
        func statistics(ofMountPoint path: String) throws -> MountEntry {
            MountEntry(mountPoint: path, mountedFrom: "/dev/disk9s1", fileSystemType: "apfs", flags: [], blockSize: 4096, totalBlocks: 1_000,
                       availableBlocks: 250)
        }

        func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? { nil }
    }

    @Test func capacitiesComeFromTheCacheElseFromTheVolumeList() async throws {
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.capacityCache = VolumeCapacityCache(fileURL: nil, reader: FixedReader())
        }
        var stick = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick", uuid: "STICK")
        stick.capacity = VolumeCapacity(total: 100, available: 40)
        let capacities = fixture.app.capacities
        #expect(capacities.capacity(of: stick)?.available == 40, "before any read the volume list's value is shown")
        #expect(capacities.cachedCapacity(of: stick) == nil && capacities.updatedText(of: stick) == nil)
        #expect(capacities.isResponding(stick) && capacities.notRespondingMessage(of: stick) == nil)
        capacities.refresh(stick, reason: .userRefresh)
        try await eventuallyOnMain("the cache answers") { capacities.cachedCapacity(of: stick) != nil }
        #expect(capacities.capacity(of: stick)?.total == 4_096_000)
        #expect(capacities.capacity(of: stick)?.available == 1_024_000)
        let updated = try #require(capacities.cachedCapacity(of: stick)?.updated)
        #expect(capacities.updatedText(of: stick, now: updated.addingTimeInterval(60)) == nil, "fresh values need no time")
        #expect(capacities.updatedText(of: stick, now: updated.addingTimeInterval(7 * 60)) != nil)
        capacities.setVisibleVolumes([stick], for: "thisMac")
        capacities.setVisibleVolumes([], for: "thisMac")
        await capacities.flush()
    }

    /// A reader whose free space the test changes, like files deleted by another app.
    private final class ChangingReader: VolumeCapacityReading, @unchecked Sendable {
        private let lock = NSLock()
        private var availableBlocks: UInt64 = 250
        private(set) var reads = 0

        func setAvailableBlocks(_ blocks: UInt64) { lock.withLock { availableBlocks = blocks } }
        var readCount: Int { lock.withLock { reads } }

        func statistics(ofMountPoint path: String) throws -> MountEntry {
            lock.withLock {
                reads += 1
                return MountEntry(mountPoint: path, mountedFrom: "/dev/disk9s1", fileSystemType: "apfs", flags: [], blockSize: 4096, totalBlocks: 1_000,
                                  availableBlocks: availableBlocks)
            }
        }

        func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? { nil }
    }

    /// DEV-002, VIEWS-G261: space freed outside the app reaches the volume list that the capacity
    /// bars, the status bar, the details pane and Properties read, without a relaunch.
    @Test func capacitiesFreedOutsideTheAppReachTheVolumeList() async throws {
        let reader = ChangingReader()
        var stick = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick", uuid: "STICK")
        stick.capacity = VolumeCapacity(total: 4_096_000, available: 100)
        let fixture = try await ModelFixture.make { fakes, _ in
            fakes.capacityCache = VolumeCapacityCache(fileURL: nil, reader: reader)
            fakes.volumes.setStartList(VolumeList(volumes: [stick]))
        }
        let app = fixture.app
        func listed() -> VolumeCapacity? { app.volumes.volume(id: stick.id)?.capacity }
        _ = try await fixture.openWindow(at: "Documents")
        try await eventuallyOnMain("a visible window refreshes the listed volumes") { listed()?.available == 1_024_000 }
        #expect(app.capacities.capacity(of: try #require(app.volumes.volume(id: stick.id)))?.available == 1_024_000)

        reader.setAvailableBlocks(900)
        app.applicationDidResignActive()
        app.applicationDidBecomeActive()
        try await eventuallyOnMain("coming back to the app reads the volumes again") { listed()?.available == 3_686_400 }

        reader.setAvailableBlocks(500)
        let fresh = await app.capacities.refreshed(try #require(app.volumes.volume(id: stick.id)))
        #expect(fresh.capacity?.available == 2_048_000, "Properties read the capacity when they open")
        #expect(listed()?.available == 2_048_000)

        fixture.fakes.volumes.send(.volumesChanged(VolumeList(volumes: [stick])))
        try await eventuallyOnMain("a new listing replaces the record") { listed()?.available == 100 }
        await app.capacities.flush()
    }

    // MARK: NAV-060

    private func host(_ name: String, hostName: String, category: NetworkCategory = .computer, sharesFiles: Bool = true) -> DiscoveredHost {
        let services = sharesFiles ? [BonjourServiceRecord(id: BonjourServiceID(name: name, type: "_smb._tcp"))] : []
        return DiscoveredHost(id: name.lowercased(), name: name, category: category, symbolName: "desktopcomputer", hostNames: [hostName],
                              services: services, discoveryMethods: [.bonjour])
    }

    @Test func typedNetworkPathsSuggestDiscoveredHosts() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.networkBrowser.setHosts([host("Office NAS", hostName: "office-nas.local"), host("Other", hostName: "other.local"),
                                               host("TV", hostName: "tv.local", category: .mediaDevices, sharesFiles: false)])
        let network = fixture.app.network
        let token = network.beginBrowsing()
        try await eventuallyOnMain("hosts arrive") { network.hosts.count == 3 }
        let unc = network.hostSuggestions(for: "\\\\off")
        #expect(unc.map(\.text) == ["\\\\office-nas"], "in the typed style, without .local")
        #expect(unc.first?.name == "Office NAS")
        let office = network.hosts.first { $0.name == "Office NAS" }
        #expect(unc.first?.location == office.map { Location.networkHost($0.networkHost) })
        #expect(network.hostSuggestions(for: "smb://o").map(\.text) == ["smb://office-nas", "smb://other"])
        #expect(network.hostSuggestions(for: "//").count == 2, "devices without file sharing are left out")
        #expect(network.hostSuggestions(for: "\\\\office-nas\\share").isEmpty, "past the host the share list takes over")
        #expect(network.hostSuggestions(for: "Documents").isEmpty)
        #expect(network.hostSuggestions(for: "\\\\", limit: 1).count == 1)
        token.cancel()
    }

    // MARK: NAV-076

    @Test func recentsOpensHomeWithTheRecentSectionFocused() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        fixture.app.home.setExpanded(false, section: .recent)
        try await eventuallyOnMain("the section is collapsed") { !fixture.app.home.isExpanded(.recent) }
        _ = await tab.perform(.navigate(.home, section: .recent))
        #expect(tab.location == .home)
        try await eventuallyOnMain("Recents expands the section") { fixture.app.home.isExpanded(.recent) }
        #expect(tab.consumeRequestedHomeSection() == .recent)
        #expect(tab.consumeRequestedHomeSection() == nil)
    }

    // MARK: Refresh and cleared results

    @Test func refreshLoadsAFailedFolderAgain() async throws {
        let fixture = try await ModelFixture.make()
        let locked = fixture.home + "/Locked"
        fixture.fileSystem.addFolder(locked)
        fixture.fileSystem.addFile(locked + "/secret.txt")
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: locked)), for: locked)
        let window = try await fixture.openWindow(at: "Locked")
        let tab = try #require(window.activeTab)
        try await eventuallyOnMain("the placeholder shows") { tab.placeholder?.isFailure == true }
        fixture.fileSystem.setListingError(nil, for: locked)
        tab.refresh()
        try await eventuallyOnMain("the items show after access was granted") { tab.placeholder == nil && tab.contents.snapshot.count == 1 }
    }

    @Test func clearedSearchResultsWaitForSearchAgain() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["report.pdf"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        await tab.search.search("report", commit: true)
        fixture.fakes.search.send(.added([SearchHit(item: FileItem.file(fixture.home + "/Documents/report.pdf"), sources: [.crawler])]), query: "report")
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 1)), query: "report")
        try await eventuallyOnMain("results show") { tab.contents.snapshot.count == 1 }
        let other = window.openTab(at: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(other)
        fixture.app.resources.handle(memoryLevel: .critical)
        try await eventuallyOnMain("the background results were cleared") {
            if case .searchResultsCleared? = tab.placeholder { return true }
            return false
        }
        let started = fixture.fakes.search.startedRequests.count
        window.select(tab)
        await fixture.settle()
        #expect(fixture.fakes.search.startedRequests.count == started, "a cleared search does not re-run by itself")
        tab.search.rerun()
        #expect(tab.placeholder == nil)
        try await eventuallyOnMain("Search Again runs the search") { fixture.fakes.search.startedRequests.count == started + 1 }
    }
}
