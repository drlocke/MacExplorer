import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// Dataless (cloud) files are never materialized by view code (VIEWS-G274).
@Suite(.timeLimit(.minutes(3)))
struct DatalessPolicyTests {
    @Test(arguments: IOScheduler.Lane.allCases)
    func workerLanesRunWithMaterializationOff(lane: IOScheduler.Lane) async throws {
        let scheduler = IOScheduler(labelPrefix: "test.dataless")
        #expect(try await scheduler.run(lane) { DatalessIOPolicy.currentThread } == .doNotMaterialize)
        let raw = try await scheduler.run(lane) { getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD) }
        #expect(raw & IOPOL_MATERIALIZE_DATALESS_FILES_BASIC_MASK == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        // Streams and watchers scheduled without waiting use the same policy.
        let observed = Collector<DatalessIOPolicy>()
        scheduler.perform(lane) { observed.append(DatalessIOPolicy.currentThread) }
        try await eventually(timeout: .seconds(5)) { observed.count == 1 }
        #expect(observed.values == [.doNotMaterialize])
    }

    @Test func explicitMaterializationTurnsThePolicyOn() async throws {
        // The copy engine, user-initiated opens and extraction run with the policy on.
        let scheduler = IOScheduler(labelPrefix: "test.materialize")
        #expect(try await scheduler.run(.archives, policy: .materialize) { DatalessIOPolicy.currentThread } == .materialize)
        let raw = try await scheduler.run(.metadata, policy: .materialize) {
            getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        }
        #expect(raw & IOPOL_MATERIALIZE_DATALESS_FILES_BASIC_MASK == IOPOL_MATERIALIZE_DATALESS_FILES_ON)
    }

    @Test func contentReadsOfDatalessFilesAreRefused() {
        let dataless = UInt32(SF_DATALESS)
        #expect(FileSystemService.refusesContentRead(bsdFlags: dataless, policy: .doNotMaterialize))
        #expect(FileSystemService.refusesContentRead(bsdFlags: dataless, policy: .default))
        #expect(!FileSystemService.refusesContentRead(bsdFlags: dataless, policy: .materialize))
        #expect(!FileSystemService.refusesContentRead(bsdFlags: 0, policy: .doNotMaterialize))
        #expect(!FileSystemService.refusesContentRead(bsdFlags: UInt32(UF_HIDDEN), policy: .doNotMaterialize))
    }

    @Test func browsingADatalessShimFolderReadsNoContent() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Report.pdf", contents: "%PDF")
        try directory.createFile("Notes.url", contents: "[InternetShortcut]\nURL=https://example.com/\n")
        try directory.createFolder("Sub")
        let shim = LatencyInjectingFileSystem(volumes: [directory.url.path: .init(name: "iCloud", isDataless: true)])
        // Every layout lists, stats and reads metadata; none reads contents.
        var items: [FileItem] = []
        for try await batch in shim.enumerate(directory.url, options: DirectoryEnumerationOptions()) { items += batch }
        for item in items {
            _ = try await shim.item(at: item.url)
            _ = try await shim.extendedAttributeNames(of: item.url)
        }
        #expect(items.count == 3)
        #expect(shim.count(.readBytes) == 0)
        // An explicit content read is refused and counted.
        do {
            _ = try await shim.readBytes(of: directory.url("Report.pdf"), in: 0..<4)
            Issue.record("Dataless content must not be read")
        } catch let error as ExplorerError {
            #expect(error.kind == .notDownloaded)
        }
        #expect(shim.count(.readBytes) == 1)
    }

    @Test func detailsNeverReadTheContentsOfDatalessItems() throws {
        let directory = try TemporaryDirectory()
        let shortcut = try directory.createFile("Site.url", contents: "[InternetShortcut]\nURL=https://example.com/\n")
        let factory = FileItemFactory()
        var item = try factory.item(at: shortcut, details: [])
        let loader = ItemDetailsLoader()
        #expect(loader.details(for: item, keys: [.internetShortcut], usesNetworkPolicy: false).internetShortcutURL != nil)
        item.flags.insert(.dataless)
        let details = loader.details(for: item, keys: [.internetShortcut, .cloudStatus], usesNetworkPolicy: false)
        #expect(details.internetShortcutURL == nil)
        #expect(details.cloudStatus == .cloudOnly)
        var applied = item
        details.apply(to: &applied)
        #expect(applied.extra[.url] == PropertyValue.none)
    }
}
