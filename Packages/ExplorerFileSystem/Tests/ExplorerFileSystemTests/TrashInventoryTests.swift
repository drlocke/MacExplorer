import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// DSStoreReader (DEV-098).
struct DSStoreReaderTests {
    @Test func readsPutBackRecordsOfOneLeaf() {
        var builder = DSStoreFixtureBuilder()
        builder.addPutBack(name: "report.pdf", parent: "Users/alex/Documents/")
        builder.addPutBack(name: "photo 2.jpg", parent: "Users/alex/Pictures/", originalName: "photo.jpg")
        builder.add(".", "vSrn", .long(1))
        builder.add("report.pdf", "Iloc", .blob(Data([0, 0, 0, 1, 0, 0, 0, 2])))
        let reader = DSStoreReader(data: builder.build())
        #expect(reader.records.count == 6)
        let putBack = reader.putBackLocations
        #expect(putBack["report.pdf"]?.parentPath == "Users/alex/Documents/")
        #expect(putBack["report.pdf"]?.originalName == "report.pdf")
        #expect(putBack["photo 2.jpg"]?.originalName == "photo.jpg")
        #expect(putBack["photo 2.jpg"]?.originalPath(volumeRoot: "/", trashedName: "photo 2.jpg") == "/Users/alex/Pictures/photo.jpg")
        #expect(putBack["report.pdf"]?.originalPath(volumeRoot: "/Volumes/KINGSTON", trashedName: "report.pdf")
            == "/Volumes/KINGSTON/Users/alex/Documents/report.pdf")
        #expect(reader.records(for: ".").first?.value == .long(1))
    }

    @Test func readsInternalNodes() {
        var builder = DSStoreFixtureBuilder()
        for index in 0..<9 { builder.addPutBack(name: "file\(index).txt", parent: "Folder\(index)/") }
        let reader = DSStoreReader(data: builder.build(twoLevels: true))
        #expect(reader.records.count == 18)
        #expect(reader.putBackLocations.count == 9)
        #expect(reader.putBackLocations["file8.txt"]?.parentPath == "Folder8/")
    }

    @Test func toleratesDamage() {
        var builder = DSStoreFixtureBuilder()
        builder.addPutBack(name: "a.txt", parent: "x/")
        let valid = builder.build()
        #expect(DSStoreReader(data: Data()).records.isEmpty)
        #expect(DSStoreReader(data: Data("not a ds store at all, just text".utf8)).records.isEmpty)
        #expect(DSStoreReader(data: valid.prefix(40)).records.isEmpty)
        var corrupted = valid
        for index in stride(from: 4_200, to: min(corrupted.count, 4_300), by: 3) { corrupted[index] = 0xFF }
        _ = DSStoreReader(data: corrupted).records
        for seed in 0..<50 {
            var random = valid
            var generator = SeededGenerator(seed: UInt64(seed))
            for _ in 0..<20 {
                let index = Int.random(in: 0..<random.count, using: &generator)
                random[index] = UInt8.random(in: 0...255, using: &generator)
            }
            _ = DSStoreReader(data: random).putBackLocations
        }
    }

    @Test func realFinderFilesParseWhenPresent() {
        // A `.DS_Store` written by Finder, when the machine has one in a readable place.
        let candidates = ["/Applications/.DS_Store", "/Library/.DS_Store"]
        for path in candidates where FileManager.default.isReadableFile(atPath: path) {
            let reader = DSStoreReader(contentsOf: URL(filePath: path))
            #expect(!reader.records.isEmpty)
        }
    }
}

/// A deterministic random generator for fuzz inputs.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// RecycleBinInfo (`$I` files, DEVICES-G11).
struct RecycleBinInfoTests {
    @Test func version2RoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let info = RecycleBinInfo(version: 2, size: 12_345, dateDeleted: date, originalPath: "E:\\Photos\\x.jpg")
        let parsed = try #require(RecycleBinInfo(data: info.encodedVersion2()))
        #expect(parsed.originalPath == "E:\\Photos\\x.jpg")
        #expect(parsed.size == 12_345)
        #expect(abs(parsed.dateDeleted.timeIntervalSince(date)) < 0.001)
        #expect(parsed.originalName == "x.jpg")
        #expect(parsed.originalFolder == "E:\\Photos")
        #expect(parsed.restorePath(volumeRoot: "/Volumes/X") == "/Volumes/X/Photos/x.jpg")
    }

    @Test func version1FixedPath() throws {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        append(Int64(1))
        append(Int64(99))
        append(RecycleBinInfo.fileTime(of: Date(timeIntervalSince1970: 0)))
        var units = Array("C:\\Old\\file.txt".utf16)
        units += [UInt16](repeating: 0, count: 260 - units.count)
        for unit in units { append(unit) }
        let parsed = try #require(RecycleBinInfo(data: data))
        #expect(parsed.version == 1)
        #expect(parsed.originalPath == "C:\\Old\\file.txt")
        #expect(parsed.dateDeleted == Date(timeIntervalSince1970: 0))
    }

    @Test func fileTimeConversionAndGarbage() {
        #expect(RecycleBinInfo.date(fileTime: 116_444_736_000_000_000) == Date(timeIntervalSince1970: 0))
        #expect(RecycleBinInfo(data: Data([1, 2, 3])) == nil)
        #expect(RecycleBinInfo(data: Data(count: 40)) == nil)
        #expect(RecycleBinInfo.infoName(forItemName: "$RABC123.jpg") == "$IABC123.jpg")
        #expect(RecycleBinInfo.infoName(forItemName: "photo.jpg") == nil)
    }
}

/// TrashInventory (PANE-012, DEV-094, DEV-098, DEVICES-G8, DEVICES-G11).
@Suite(.timeLimit(.minutes(3)))
struct TrashInventoryTests {
    @Test func snapshotsAndItemsCanBeBuiltForFakes() {
        // Other packages' tests build Trash contents without scanning a trash folder.
        let root = TrashRoot(url: URL(fileURLWithPath: "/Volumes/X/.Trashes/501"), kind: .volume, volumeRoot: URL(fileURLWithPath: "/Volumes/X"),
                             volumeName: "X", volumeUUID: "UUID")
        let file = FileItem(url: root.url.appending(component: "a.txt"), name: "a.txt", kind: .file, size: 12)
        let item = TrashItem(item: file, root: root, originalName: "a.txt", originalFolderPath: "/Volumes/X/Docs", originSource: .ledger)
        #expect(item.restorePath == nil && item.record == nil && item.originalLocationText() == "/Volumes/X/Docs")
        let snapshot = TrashSnapshot(items: [item], roots: [root])
        #expect(!snapshot.isEmpty && snapshot.totalSize == 12 && snapshot.otherComputerItems.isEmpty && snapshot.unreadableRoots.isEmpty)
        #expect(TrashSnapshot().isEmpty)
    }

    /// A home trash, a volume trash and a second volume trash in temporary folders.
    struct Fixture {
        let directory: TemporaryDirectory
        let home: TrashRoot
        let usb: TrashRoot
        let disk: TrashRoot

        init() throws {
            directory = try TemporaryDirectory()
            let homeTrash = try directory.createFolder("Home/.Trash")
            let usbRoot = try directory.createFolder("Volumes/USB")
            let usbTrash = try directory.createFolder("Volumes/USB/.Trashes/502")
            let diskRoot = try directory.createFolder("Volumes/DISK")
            let diskTrash = try directory.createFolder("Volumes/DISK/.Trashes/502")
            home = TrashRoot(url: homeTrash, kind: .home, volumeRoot: directory.url, volumeName: "Macintosh HD", volumeUUID: "HOME-UUID")
            usb = TrashRoot(url: usbTrash, kind: .volume, volumeRoot: usbRoot, volumeName: "USB", volumeUUID: "USB-UUID")
            disk = TrashRoot(url: diskTrash, kind: .volume, volumeRoot: diskRoot, volumeName: "DISK", volumeUUID: "DISK-UUID")
        }

        func inventory(records: [TrashRecord] = [], otherRoots: [TrashRoot] = []) -> TrashInventory {
            let roots = [home, usb, disk]
            let rootsByUUID = Dictionary(uniqueKeysWithValues: roots.map { ($0.volumeUUID ?? "", $0.volumeRoot.path) })
            return TrashInventory(locator: FixedTrashRootLocator(ownRoots: roots, otherComputerRoots: otherRoots), ledger: { records },
                                  volumeRootForUUID: { rootsByUUID[$0] })
        }
    }

    @Test func listsItemsOfEveryRootAndReportsEmptiness() async throws {
        let fixture = try Fixture()
        #expect(await fixture.inventory().isEmpty())
        try fixture.directory.createFile("Home/.Trash/home.txt")
        try fixture.directory.createFile("Home/.Trash/.DS_Store")
        try fixture.directory.createFile("Volumes/USB/.Trashes/502/usb.txt")
        try fixture.directory.createFile("Volumes/DISK/.Trashes/502/Folder/inner.txt")
        let inventory = fixture.inventory()
        #expect(await !inventory.isEmpty())
        let snapshot = await inventory.scan()
        #expect(Set(snapshot.items.map(\.item.name)) == ["home.txt", "usb.txt", "Folder"])
        #expect(!snapshot.isEmpty)
        #expect(snapshot.unreadableRoots.isEmpty)
        #expect(snapshot.items.first { $0.item.name == "usb.txt" }?.root.volumeName == "USB")
        // Removing the last item empties the Trash icon again.
        for item in snapshot.items { try FileManager.default.removeItem(at: item.item.url) }
        #expect(await inventory.isEmpty())
    }

    @Test func originalLocationsFromLedgerDSStoreOrUnknown() async throws {
        let fixture = try Fixture()
        let fromLedger = try fixture.directory.createFile("Volumes/USB/.Trashes/502/report 2.pdf")
        try fixture.directory.createFile("Volumes/USB/.Trashes/502/finder.txt")
        try fixture.directory.createFile("Volumes/USB/.Trashes/502/unknown.txt")
        var dsStore = DSStoreFixtureBuilder()
        dsStore.addPutBack(name: "finder.txt", parent: "Projects/Old/", originalName: "finder original.txt")
        try fixture.directory.createFile("Volumes/USB/.Trashes/502/.DS_Store", data: dsStore.build())
        let deleted = Date(timeIntervalSince1970: 1_750_000_000)
        let record = TrashRecord(
            trashedAbsolutePath: fromLedger.path, trashVolumeRoot: fixture.usb.volumeRoot.path, trashVolumeUUID: "USB-UUID",
            originalAbsolutePath: fixture.disk.volumeRoot.path + "/Docs/report.pdf", originalVolumeRoot: fixture.disk.volumeRoot.path,
            originalVolumeUUID: "DISK-UUID", dateDeleted: deleted, size: 777
        )
        let snapshot = await fixture.inventory(records: [record]).scan()
        let ledgerItem = try #require(snapshot.items.first { $0.item.name == "report 2.pdf" })
        #expect(ledgerItem.originSource == .ledger)
        #expect(ledgerItem.originalName == "report.pdf")
        #expect(ledgerItem.item.displayName == "report.pdf")
        #expect(ledgerItem.originalFolderPath == fixture.disk.volumeRoot.path + "/Docs")
        #expect(ledgerItem.restorePath == fixture.disk.volumeRoot.path + "/Docs/report.pdf")
        #expect(ledgerItem.dateDeleted == deleted)
        #expect(ledgerItem.item.extra[.dateDeleted] == .date(deleted))
        #expect(ledgerItem.item.extra[.originalLocation] == .string(fixture.disk.volumeRoot.path + "/Docs"))

        let finderItem = try #require(snapshot.items.first { $0.item.name == "finder.txt" })
        #expect(finderItem.originSource == .finderPutBack)
        #expect(finderItem.originalName == "finder original.txt")
        #expect(finderItem.originalFolderPath == fixture.usb.volumeRoot.path + "/Projects/Old")
        #expect(finderItem.dateDeleted == finderItem.item.dateAdded)

        let unknown = try #require(snapshot.items.first { $0.item.name == "unknown.txt" })
        #expect(unknown.originSource == .unknown)
        #expect(unknown.originalFolderPath == nil)
        #expect(unknown.item.extra[.originalLocation] == PropertyValue.none)
        #expect(LocalizationOverride.withLanguage("en") { unknown.originalLocationText() } == "Unknown")
        #expect(LocalizationOverride.withLanguage("de") { unknown.originalLocationText() } == "Unbekannt")
        #expect(!snapshot.items.contains { $0.item.name == ".DS_Store" })
    }

    @Test func ledgerMatchesByFileIDAfterARename() async throws {
        let fixture = try Fixture()
        let file = try fixture.directory.createFile("Home/.Trash/renamed by finder.txt")
        let inode = try FileIdentity.of(path: file.path).inode
        let record = TrashRecord(trashedPath: "Home/.Trash/original name.txt", trashVolumeUUID: "HOME-UUID", originalPath: "Users/alex/original name.txt",
                                 originalVolumeUUID: "HOME-UUID", dateDeleted: Date(timeIntervalSince1970: 1), fileResourceIdentifier: inode)
        let snapshot = await fixture.inventory(records: [record]).scan()
        let item = try #require(snapshot.items.first)
        #expect(item.originSource == .ledger)
        #expect(item.originalName == "original name.txt")
    }

    @Test func homeOriginsAreAbbreviated() {
        let item = TrashItem(item: FileItem(url: URL(filePath: "/tmp/x"), kind: .file), root: TrashRoot(url: URL(filePath: "/tmp"), kind: .home,
                             volumeRoot: URL(filePath: "/"), volumeName: "HD", volumeUUID: nil), originalName: "x",
                             originalFolderPath: "/Users/alex/Documents", restorePath: "/Users/alex/Documents/x", dateDeleted: nil,
                             originSource: .ledger, record: nil, windowsInfoURL: nil)
        #expect(item.originalLocationText(homeDirectory: "/Users/alex") == "~/Documents")
        #expect(item.originalLocationText(homeDirectory: "/Users/bob") == "/Users/alex/Documents")
    }

    @Test func disconnectedVolumesKeepTheirRecords() async throws {
        let fixture = try Fixture()
        let absent = (0..<3).map { index in
            TrashRecord(trashedPath: ".Trashes/502/x\(index)", trashVolumeUUID: "KINGSTON-UUID", originalPath: "x\(index)",
                        originalVolumeUUID: "KINGSTON-UUID", dateDeleted: Date())
        }
        let snapshot = await fixture.inventory(records: absent).scan()
        #expect(snapshot.items.isEmpty)
        #expect(snapshot.disconnectedRecords["KINGSTON-UUID"]?.count == 3)
        #expect(LocalizationOverride.withLanguage("en") { TrashInventory.disconnectedItemsUnaffectedText }
            == "Items on drives that aren’t connected aren’t affected.")
    }

    @Test func unreadableRootsAreReported() async throws {
        let fixture = try Fixture()
        try fixture.directory.createFile("Volumes/USB/.Trashes/502/x.txt")
        TestFiles.chmod(fixture.usb.url, 0o000)
        defer { TestFiles.chmod(fixture.usb.url, 0o755) }
        let snapshot = await fixture.inventory().scan()
        #expect(snapshot.unreadableRoots.map(\.volumeName) == ["USB"])
    }

    static let canAttachImages = TestFiles.toolExists("/usr/bin/hdiutil")

    /// DEV-098: FAT has no date added, so an item without a ledger record has neither a date
    /// deleted nor an original location.
    @Test(.enabled(if: TrashInventoryTests.canAttachImages))
    func fatVolumesWithoutRecordsShowUnknown() async throws {
        guard let image = DiskImage.make(fileSystem: "MS-DOS", sizeMB: 16, volumeName: "FATTRASH")
            ?? DiskImage.make(fileSystem: "ExFAT", sizeMB: 16, volumeName: "FATTRASH") else { return }
        let trash = image.mountPoint.appendingPathComponent(".Trashes/502", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: trash.appendingPathComponent("photo.jpg").path, contents: Data("jpg".utf8)))
        let root = TrashRoot(url: trash, kind: .volume, volumeRoot: image.mountPoint, volumeName: "FATTRASH", volumeUUID: "FAT-UUID")
        let inventory = TrashInventory(locator: FixedTrashRootLocator(ownRoots: [root]), ledger: { [] }, volumeRootForUUID: { _ in nil })
        let snapshot = await inventory.scan()
        let item = try #require(snapshot.items.first { $0.item.name == "photo.jpg" })
        #expect(item.dateDeleted == nil)
        #expect(item.originSource == .unknown)
        #expect(LocalizationOverride.withLanguage("de") { item.originalLocationText() } == "Unbekannt")
        #expect(image.detach())
    }

    @Test func missingTrashFoldersAreEmptyAndNeverCreated() throws {
        let directory = try TemporaryDirectory()
        let volume = try directory.createFolder("Volumes/NOTRASH")
        let roots = SystemTrashRootLocator.otherComputerRoots(volumeRoot: volume, volumeName: "NOTRASH", volumeUUID: nil, userID: 502)
        #expect(roots.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: volume.appendingPathComponent(".Trashes").path))
        let locator = SystemTrashRootLocator(userID: 502, homeTrash: { nil }, volumes: { [] })
        #expect(locator.roots(includesOtherComputers: true).isEmpty)
    }

    @Test func otherComputersItems() async throws {
        let fixture = try Fixture()
        let volume = fixture.usb.volumeRoot
        try fixture.directory.createFile("Volumes/USB/.Trashes/501/mac-item.txt")
        var dsStore = DSStoreFixtureBuilder()
        dsStore.addPutBack(name: "mac-item.txt", parent: "Shared/")
        try fixture.directory.createFile("Volumes/USB/.Trashes/501/.DS_Store", data: dsStore.build())
        let sid = "S-1-5-21-111-222-333-1001"
        try fixture.directory.createFile("Volumes/USB/$RECYCLE.BIN/\(sid)/$RABC123.jpg", size: 10)
        let info = RecycleBinInfo(version: 2, size: 10, dateDeleted: Date(timeIntervalSince1970: 1_700_000_000), originalPath: "E:\\Photos\\x.jpg")
        try fixture.directory.createFile("Volumes/USB/$RECYCLE.BIN/\(sid)/$IABC123.jpg", data: info.encodedVersion2())
        let others = SystemTrashRootLocator.otherComputerRoots(volumeRoot: volume, volumeName: "USB", volumeUUID: "USB-UUID", userID: 502)
        #expect(others.count == 2)
        let inventory = fixture.inventory(otherRoots: others)
        let without = await inventory.scan(includesOtherComputers: false)
        #expect(without.otherComputerItems.isEmpty)
        let with = await inventory.scan(includesOtherComputers: true)
        #expect(with.otherComputerItems.count == 2)
        let macItem = try #require(with.otherComputerItems.first { $0.item.name == "mac-item.txt" })
        #expect(LocalizationOverride.withLanguage("en") { macItem.root.otherComputerLabel } == "Deleted on another Mac (user 501)")
        #expect(macItem.originalFolderPath == volume.path + "/Shared")
        let windowsItem = try #require(with.otherComputerItems.first { $0.item.name == "$RABC123.jpg" })
        #expect(windowsItem.item.displayName == "x.jpg")
        #expect(windowsItem.originSource == .windowsInfo)
        #expect(windowsItem.originalLocationText() == "E:\\Photos")
        #expect(windowsItem.restorePath == volume.path + "/Photos/x.jpg")
        #expect(windowsItem.windowsInfoURL?.lastPathComponent == "$IABC123.jpg")
        #expect(windowsItem.windowsInfoURL?.deletingLastPathComponent().lastPathComponent == sid, "the $I file beside its $R file")
        #expect(windowsItem.dateDeleted == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(LocalizationOverride.withLanguage("de") { windowsItem.root.otherComputerLabel } == "Unter Windows gelöscht")
        // Restoring these items asks once for confirmation (DEVICES-G11, RestoreItem.isFromOtherComputer).
        #expect(windowsItem.isFromOtherComputer && macItem.isFromOtherComputer)
        #expect(macItem.windowsInfoURL == nil)
        #expect(with.items.allSatisfy { !$0.root.kind.isOtherComputer && !$0.isFromOtherComputer })
    }

    @Test func changesSignalWhenATrashFolderChanges() async throws {
        let fixture = try Fixture()
        let inventory = fixture.inventory()
        let stream = await inventory.changes()
        let received = Collector<Bool>()
        let task = Task.detached { for await _ in stream { received.append(true) } }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(300))
        try fixture.directory.createFile("Volumes/DISK/.Trashes/502/new.txt")
        try await eventually(timeout: .seconds(3)) { received.count > 0 }
    }

    @Test func productionLocatorFindsTheHomeTrashWithoutCreatingAnything() {
        // Only the locator's paths are inspected; the user's Trash is never listed here.
        let locator = SystemTrashRootLocator(volumes: { [] })
        let roots = locator.roots(includesOtherComputers: false)
        #expect(roots.count <= 1)
        if let home = roots.first {
            #expect(home.kind == .home)
            #expect(home.url.lastPathComponent == ".Trash")
            #expect(home.volumeRoot.path == "/")
        }
    }
}
