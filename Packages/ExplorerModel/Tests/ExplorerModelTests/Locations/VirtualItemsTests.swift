import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Virtual items carry their target, symbol and status in their URL (hosts, shares, libraries,
/// tags, devices, virtual pins).
@MainActor
struct VirtualItemsTests {
    @Test func targetsSymbolsAndStatusesRoundTrip() {
        let targets: [VirtualItemTarget] = [
            .location(.networkHost(NetworkHost(name: "Office NAS", hostName: "nas.local", serviceTypes: ["_smb._tcp"]))),
            .location(.tag(TagRef(name: "Projekt X", color: .red))),
            .location(.library(.documents)),
            .location(.device(DeviceID(rawValue: "ABC-1"), innerPath: "DCIM/100APPLE")),
            .mount(URL(string: "smb://nas.local/Public/Photos")!),
            .openURL(SpecialFolders.systemSettingsURL),
            .deviceFile(DeviceID(rawValue: "ABC-1"), path: "DCIM/100APPLE/IMG_0001.HEIC"),
            .disk(bsdName: "disk5s1"),
        ]
        for target in targets {
            let item = VirtualItems.item(id: VirtualItems.id("test", "x"), target: target, name: "X", symbolName: "network", status: .connected)
            #expect(VirtualItems.isVirtual(item))
            #expect(VirtualItems.target(of: item) == target)
            #expect(VirtualItems.symbolName(of: item) == "network")
            #expect(VirtualItems.status(of: item) == .connected)
            #expect(item.id.rawValue == "virtual:test:x")
        }
    }

    @Test func tagItemsCarryTheirColour() {
        let red = VirtualItems.item(id: VirtualItems.id("tag", "rot"), target: .location(.tag(TagRef(name: "Rot", color: .red))), name: "Rot")
        #expect(VirtualItems.tagColor(of: red) == .red)
        let plain = VirtualItems.item(id: VirtualItems.id("tag", "x"), target: .location(.tag(TagRef(name: "X"))), name: "X")
        #expect(VirtualItems.tagColor(of: plain) == TagColor.none, "a tag without a colour")
        let chip = VirtualItems.item(id: VirtualItems.id("tag", "y"), target: .location(.tag(TagRef(name: "Y"))), name: "Y",
                                     tags: [FinderTag(name: "Y", color: .blue)])
        #expect(VirtualItems.tagColor(of: chip) == .blue, "the item's Finder tag fills in the colour")
        #expect(VirtualItems.tagColor(of: FileItem(url: URL(filePath: "/Users/alex/a.txt"), kind: .file, tags: [FinderTag(name: "Z", color: .green)])) == nil)
        #expect(VirtualItems.tagColor(of: VirtualItems.item(id: VirtualItems.id("disk", "d"), target: .disk(bsdName: "disk5"), name: "D")) == nil)
    }

    @Test func realItemsAreNotVirtual() {
        let file = FileItem(url: URL(filePath: "/Users/alex/a.txt"), kind: .file)
        #expect(!VirtualItems.isVirtual(file))
        #expect(VirtualItems.target(of: file) == nil)
        #expect(VirtualItems.status(of: file) == nil)
        #expect(VirtualItems.navigationLocation(of: file) == nil)
    }

    @Test func navigationLocationsOfEveryKind() {
        let folder = FileItem(url: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory), kind: .folder)
        #expect(VirtualItems.navigationLocation(of: folder) == .folderLocation(URL(filePath: "/Users/alex/Documents")))
        let volume = FileItem(url: URL(filePath: "/Volumes/USB", directoryHint: .isDirectory), kind: .volume)
        #expect(VirtualItems.navigationLocation(of: volume) == .folderLocation(URL(filePath: "/Volumes/USB")))
        let inner = FileItem(url: URL(filePath: "/a/b.zip"), kind: .archiveFolder, archivePath: "sub/dir")
        #expect(VirtualItems.navigationLocation(of: inner) == .archive(archiveURL: URL(filePath: "/a/b.zip"), innerPath: "sub/dir"))
        let tag = VirtualItems.item(id: VirtualItems.id("tag", "rot"), target: .location(.tag(TagRef(name: "Rot"))), name: "Rot")
        #expect(VirtualItems.navigationLocation(of: tag) == .tag(TagRef(name: "rot")))
        let mount = VirtualItems.item(id: VirtualItems.id("share", "x"), target: .mount(URL(string: "smb://h/s")!), name: "s", kind: .folder)
        #expect(VirtualItems.navigationLocation(of: mount) == nil)
    }

    @Test func withIDKeepsEveryFact() {
        var item = FileItem(url: URL(filePath: "/a/b.txt"), displayName: "B", kind: .file, typeDescription: "Text", size: 12,
                            dateModified: Date(timeIntervalSinceReferenceDate: 5), flags: .hidden, tags: [FinderTag(name: "Red", color: .red)])
        item.extra[.comments] = .string("hello")
        let copy = item.withID(ItemID(rawValue: "home.recent:/a/b.txt"))
        #expect(copy.id.rawValue == "home.recent:/a/b.txt")
        #expect(copy.url == item.url && copy.displayName == "B" && copy.size == 12 && copy.flags == .hidden)
        #expect(copy.tags == item.tags && copy.extra[.comments] == .string("hello") && copy.dateModified == item.dateModified)
    }

    @Test func pathsAreAbbreviatedBelowHome() {
        #expect(PathText.abbreviated("/Users/alex", home: "/Users/alex") == "~")
        #expect(PathText.abbreviated("/Users/alex/Documents/", home: "/Users/alex") == "~/Documents")
        #expect(PathText.abbreviated("/Users/alexander", home: "/Users/alex") == "/Users/alexander")
        #expect(PathText.abbreviated("/Volumes/USB", home: "/Users/alex") == "/Volumes/USB")
    }

    @Test func statusTextsAreLocalized() {
        #expect(LocalizationOverride.withLanguage("en") { VirtualItemStatus.disconnected.text } == "Disconnected")
        #expect(LocalizationOverride.withLanguage("de") { VirtualItemStatus.disconnected.text } == "Getrennt")
        #expect(LocalizationOverride.withLanguage("de") { VirtualItemStatus.notMounted.text } == "Nicht aktiviert")
        #expect(LocalizationOverride.withLanguage("de") { VirtualItemStatus.connected.text } == "Verbunden")
    }
}

/// The reusable sessions of virtual locations.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct LocationSessionsTests {
    private final class Source {
        var items: [FileItem] = []
        var sections: [LocationSection] = []
        var failure: LocationFailure?
        var computeCount = 0
        let changes = ObserverList<Void>()
    }

    private func item(_ name: String) -> FileItem {
        FileItem(url: URL(filePath: "/data/" + name), kind: .file)
    }

    private func computedSession(_ source: Source, scheduler: ManualScheduler, reloads: @escaping () -> Void = {}) -> ComputedLocationSession {
        ComputedLocationSession(scheduler: scheduler, observe: { changed in
            [source.changes.add { changed() }]
        }, onReload: reloads, compute: {
            source.computeCount += 1
            if let failure = source.failure { return .failed(failure) }
            return LocationSnapshot(items: source.items, sections: source.sections)
        })
    }

    @Test func computedSessionsDeliverOneBatchThenResets() async throws {
        await Task.yield()
        let scheduler = ManualScheduler()
        let source = Source()
        source.items = [item("a"), item("b")]
        source.sections = [LocationSection(id: "s", title: "S", itemIDs: source.items.map(\.id))]
        let recorder = SessionRecorder()
        let session = computedSession(source, scheduler: scheduler)
        session.start { recorder.record($0) }
        session.setActivity(LocationActivity(tier: .foreground))
        try await eventuallyOnMain("first snapshot") { recorder.events.contains("batch 2 first final") }
        #expect(recorder.events == ["loading", "sections 1", "batch 2 first final"])
        source.items.append(item("c"))
        source.changes.send(())
        #expect(source.computeCount == 1, "changes are coalesced over the debounce")
        scheduler.advance(by: 0.2)
        try await eventuallyOnMain("reset") { recorder.events.last == "reset 3" }
        #expect(recorder.lastItems.count == 3)
        session.stop()
    }

    @Test func coldSessionsRecomputeWhenPromoted() async throws {
        await Task.yield()
        let scheduler = ManualScheduler()
        let source = Source()
        let recorder = SessionRecorder()
        let session = computedSession(source, scheduler: scheduler)
        session.start { recorder.record($0) }
        try await eventuallyOnMain("first snapshot") { recorder.events.contains("batch 0 first final") }
        source.items = [item("x")]
        source.changes.send(())
        scheduler.advance(by: 1)
        #expect(source.computeCount == 1, "a cold session only marks itself dirty")
        session.setActivity(LocationActivity(tier: .foreground))
        try await eventuallyOnMain("catch-up") { recorder.events.last == "reset 1" }
        session.stop()
    }

    @Test func reloadDropsCachesAndFailuresAreReported() async throws {
        await Task.yield()
        let scheduler = ManualScheduler()
        let source = Source()
        var reloads = 0
        let recorder = SessionRecorder()
        let session = computedSession(source, scheduler: scheduler) { reloads += 1 }
        session.start { recorder.record($0) }
        try await eventuallyOnMain("first snapshot") { recorder.events.contains("batch 0 first final") }
        source.failure = LocationFailure(kind: .other, error: ExplorerError(.unsupported))
        session.reload(invalidatingCaches: true)
        try await eventuallyOnMain("failure") { recorder.events.last == "failed" }
        #expect(reloads == 1)
        session.stop()
        source.failure = nil
        source.changes.send(())
        scheduler.advance(by: 1)
        #expect(recorder.events.last == "failed", "nothing is delivered after stop")
    }

    @Test func stopLoadingBeforeTheFirstSnapshotDeliversAnEmptyList() async throws {
        await Task.yield()
        let scheduler = ManualScheduler()
        let recorder = SessionRecorder()
        let gate = ListingGate()
        let session = ComputedLocationSession(scheduler: scheduler) {
            await gate.wait()
            return LocationSnapshot(items: [FileItem(url: URL(filePath: "/x"), kind: .file)])
        }
        session.start { recorder.record($0) }
        session.stopLoading()
        #expect(recorder.events == ["loading", "batch 0 first final"])
        gate.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(recorder.events == ["loading", "batch 0 first final"], "the stopped computation is dropped")
        session.stop()
    }

    @Test func unionsMergeMembersAndIgnoreMissingRoots() async throws {
        await Task.yield()
        let first = FakeLocationSession(location: .folderLocation(URL(filePath: "/a")), configuration: LocationLoadConfiguration())
        let second = FakeLocationSession(location: .folderLocation(URL(filePath: "/b")), configuration: LocationLoadConfiguration())
        let recorder = SessionRecorder()
        let union = UnionLocationSession {
            .success([
                .init(key: "/a", session: first) { item in
                    var copy = item
                    copy.extra[.libraryLocation] = .string("A")
                    return copy
                },
                .init(key: "/b", session: second),
            ])
        }
        union.start { recorder.record($0) }
        try await eventuallyOnMain("members start") { first.isRunning && second.isRunning }
        #expect(union.memberKeys == ["/a", "/b"])
        first.sendItems([item("1"), item("2")])
        #expect(recorder.events.last == "batch 2 first")
        #expect(recorder.lastItems.allSatisfy { $0.extra[.libraryLocation] == .string("A") })
        second.send(.failed(LocationFailure(kind: .unavailable(remountURL: nil), error: ExplorerError(.notFound))))
        #expect(recorder.events.last == "reset 2", "a missing root contributes nothing and the union is complete")
        first.send(.changes(LocationChangeSet(added: [item("3")])))
        #expect(recorder.events.last == "changes +1 ~0 -0")
        first.send(.identity(.deleted))
        #expect(recorder.events.last == "reset 0")
        union.stop()
        #expect(!first.isRunning && !second.isRunning)
    }

    @Test func unionsFailWhenEveryMemberFails() async throws {
        await Task.yield()
        let only = FakeLocationSession(location: .folderLocation(URL(filePath: "/a")), configuration: LocationLoadConfiguration())
        let recorder = SessionRecorder()
        let union = UnionLocationSession { .success([.init(key: "/a", session: only)]) }
        union.start { recorder.record($0) }
        try await eventuallyOnMain("member starts") { only.isRunning }
        only.send(.failed(LocationFailure(kind: .accessDenied, error: ExplorerError(.accessDenied))))
        #expect(recorder.events.last == "failed")
        union.stop()
    }

    @Test func unionsReplaceTheirListWhenMembersChange() async throws {
        await Task.yield()
        final class Box { var sessions: [FakeLocationSession] = [] }
        let box = Box()
        let signal = ObserverList<Void>()
        let recorder = SessionRecorder()
        let union = UnionLocationSession(observe: { changed in [signal.add { changed() }] }, resolve: {
            let session = FakeLocationSession(location: .folderLocation(URL(filePath: "/m\(box.sessions.count)")), configuration: LocationLoadConfiguration())
            box.sessions.append(session)
            return .success([.init(key: "/m", session: session)])
        })
        union.start { recorder.record($0) }
        try await eventuallyOnMain("first member") { box.sessions.first?.isRunning == true }
        box.sessions[0].sendItems([self.item("old")])
        #expect(recorder.events.last == "batch 1 first final")
        signal.send(())
        try await eventuallyOnMain("second member") { box.sessions.count == 2 && box.sessions[1].isRunning }
        #expect(!box.sessions[0].isRunning)
        box.sessions[1].send(.batch(LocationBatch(items: [self.item("new1")], isFirst: true, isFinal: false)))
        #expect(recorder.events.last == "batch 1 first final", "the new member is collected silently")
        box.sessions[1].send(.batch(LocationBatch(items: [self.item("new2")], isFirst: false, isFinal: true)))
        #expect(recorder.events.last == "reset 2")
        #expect(Set(recorder.lastItems.map(\.name)) == ["new1", "new2"])
        union.stop()
    }

    @Test func wrappersFilterAndReplaceTheirInnerSession() async throws {
        await Task.yield()
        final class Box { var sessions: [FakeLocationSession] = [] }
        let box = Box()
        let signal = ObserverList<Void>()
        let recorder = SessionRecorder()
        let wrapper = WrappingLocationSession(observe: { changed in [signal.add { changed() }] }, isIncluded: { !$0.name.hasPrefix("skip") }, make: {
            let session = FakeLocationSession(location: .gallery, configuration: LocationLoadConfiguration())
            box.sessions.append(session)
            return session
        })
        wrapper.start { recorder.record($0) }
        box.sessions[0].sendItems([item("a"), item("skip-b")])
        #expect(recorder.lastItems.map(\.name) == ["a"])
        box.sessions[0].send(.changes(LocationChangeSet(added: [item("skip-c")])))
        #expect(recorder.events.last == "batch 1 first final", "changes without included items are dropped")
        signal.send(())
        #expect(box.sessions.count == 2 && !box.sessions[0].isRunning)
        box.sessions[1].send(.batch(LocationBatch(items: [item("x")], isFirst: true, isFinal: false)))
        box.sessions[1].send(.batch(LocationBatch(items: [item("y"), item("skip-z")], isFirst: false, isFinal: true)))
        #expect(recorder.events.last == "reset 2")
        #expect(recorder.lastItems.map(\.name) == ["x", "y"])
        wrapper.stop()
    }
}
