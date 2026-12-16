import Foundation
import Testing
@testable import ExplorerCore

struct SessionStateCodingTests {
    static func folder(_ path: String) -> Location { LocationHierarchyTests.folder(path) }

    /// Every `Location` case (§4.11 note 5: the persisted form is `Location`'s Codable form).
    static let everyLocation: [Location] = [
        folder("/Users/alex/Documents"), .home, .thisMac, .network,
        .networkHost(NetworkHost(name: "NAS", hostName: "nas.local", serviceTypes: ["_smb._tcp"])),
        .trash, .libraries, .library(.pictures), .library(LibraryID(rawValue: "8F7C2C3E-1111-4A55-9E0E-000000000001")), .gallery,
        .search(SearchRequest(query: "kind:picture", scope: folder("/Users/alex"), options: SearchOptions(includesSubfolders: false, includesFileContents: true))),
        .archive(archiveURL: URL(filePath: "/Users/alex/a.zip"), innerPath: "docs/sub"),
        .tag(TagRef(name: "Red", color: .red)), .allTags, .special(.applications), .special(.utilities),
        .device(DeviceID(rawValue: "ICC-1234"), innerPath: "DCIM/100APPLE"),
    ]

    @Test(arguments: everyLocation)
    func everyLocationRoundTrips(location: Location) throws {
        let tab = TabState(location: location, bookmark: location.folderPath.map { Data($0.utf8) })
        let decoded = try JSONDecoder().decode(TabState.self, from: JSONEncoder().encode(tab))
        #expect(decoded == tab)
        #expect(decoded.location == location)
    }

    private func sampleSession() -> SessionState {
        var history = NavigationHistory(location: Self.folder("/Users/alex"))
        history.push(Self.folder("/Users/alex/Documents"), leavingState: .selecting(ItemID(rawValue: "/Users/alex/Documents")))
        history.updateCurrentViewState(NavigationHistory.ViewState(
            selection: [ItemID(rawValue: "/Users/alex/Documents/a.txt")],
            scrollAnchor: .init(itemID: ItemID(rawValue: "/Users/alex/Documents/a.txt"), offset: 3),
            columnFilters: [ColumnFilterSelection(key: .type, selectedBuckets: ["type:public.text"])]
        ))
        let tab1 = TabState(history: history, navigationPaneExpansion: ["thisMac", "volume:BOOT"], cachedTitle: "Documents", cachedIcon: "path:/Users/alex/Documents")
        let tab2 = TabState(location: .trash)
        let screen = WindowPlacer.ScreenSnapshot(uuid: "D1", name: "Built-in Retina Display", frame: .init(x: 0, y: 0, width: 1512, height: 982),
                                                 visibleFrame: .init(x: 0, y: 0, width: 1512, height: 944), isPrimary: true)
        var placements = WindowState.PlacementMemory()
        placements.store(PlacementRecord(frame: .init(x: 100, y: 100, width: 900, height: 600), on: screen), for: ConfigSignature(screens: [screen]), date: Date(timeIntervalSince1970: 10))
        let window1 = WindowState(placements: placements, tabs: [tab1, tab2], selectedTabID: tab2.id, navigationPaneWidth: 240, zOrder: 0)
        let window2 = WindowState(tabs: [TabState(location: .home)], zOrder: 1, displacedFrom: "D2")
        var session = SessionState(windows: [window1, window2])
        session.pushClosedItem(.tab(TabState(location: .gallery), windowID: window1.id, index: 2))
        session.pushClosedItem(.window(window2))
        session.newWindowPlacement.store(PlacementRecord(frame: .init(x: 10, y: 10, width: 1100, height: 700), on: screen), for: ConfigSignature(screens: [screen]), date: Date(timeIntervalSince1970: 20))
        return session
    }

    @Test func sessionRoundTrips() throws {
        let session = sampleSession()
        let data = try session.encoded()
        guard case .session(let decoded) = SessionState.decode(data) else {
            Issue.record("not decoded")
            return
        }
        #expect(decoded == session)
        #expect(decoded.windows[0].selectedTab?.location == .trash)
        #expect(decoded.windows[0].tabs[0].columnFilters.first?.key == .type)
        #expect(decoded.windows[0].tabs[0].selection == [ItemID(rawValue: "/Users/alex/Documents/a.txt")])
        #expect(decoded.windows[0].tabs[0].scrollAnchor?.offset == 3)
        #expect(decoded.nextClosedItem?.isWindow == true)
    }

    @Test func unknownVersionMeansNoRestore() throws {
        var json = try #require(JSONSerialization.jsonObject(with: sampleSession().encoded()) as? [String: Any])
        json["version"] = 2
        let data = try JSONSerialization.data(withJSONObject: json)
        #expect(SessionState.decode(data) == .unknownVersion(2))
    }

    @Test func unreadableDocuments() {
        #expect(SessionState.decode(Data("garbage".utf8)) == .unreadable)
        #expect(SessionState.decode(Data("{}".utf8)) == .unreadable)
        #expect(SessionState.decode(Data(#"{"version":1,"windows":"x"}"#.utf8)) == .unreadable)
    }

    @Test func brokenWindowsTabsAndPlacementsAreDropped() throws {
        let json = """
        {"version": 1, "cleanExit": false,
         "windows": [
           {"id": "7E0B2E51-C54A-4C8C-8B6E-4B1C1F2A3301", "tabs": [
              {"id": "7E0B2E51-C54A-4C8C-8B6E-4B1C1F2A3302", "history": {"current": {"id": "7E0B2E51-C54A-4C8C-8B6E-4B1C1F2A3303", "location": {"trash": {}}, "viewState": {"selection": [], "expandedFolders": [], "columnFilters": []}}}, "navigationPaneExpansion": []},
              {"id": "broken"}
            ],
            "placements": {"entries": [
              {"signature": "s", "displaySet": ["D1"], "lastUsed": 0, "record": {"displayUUID": "D1", "topLeftOffset": [0, 0], "size": [0, 0], "visibleFrameSizeAtSave": [100, 100]}}
            ], "limit": 16},
            "zOrder": 0, "navigationPaneWidth": -5},
           {"id": "7E0B2E51-C54A-4C8C-8B6E-4B1C1F2A3304", "tabs": []}
         ]}
        """
        guard case .session(let session) = SessionState.decode(Data(json.utf8)) else {
            Issue.record("not decoded")
            return
        }
        #expect(session.windows.count == 1, "a window without tabs is dropped")
        #expect(session.windows[0].tabs.count == 1)
        #expect(session.windows[0].tabs[0].location == .trash)
        #expect(session.windows[0].placements.entries.isEmpty, "the corrupt record is dropped")
        #expect(session.windows[0].navigationPaneWidth == nil)
        #expect(!session.cleanExit)
    }

    @Test func closedItemsAreCappedAt25() {
        var session = SessionState()
        for index in 0..<30 {
            session.pushClosedItem(.tab(TabState(location: Self.folder("/\(index)")), windowID: UUID(), index: index))
        }
        #expect(session.closedItems.count == 25)
        guard case .tab(let tab, _, let index) = session.popClosedItem() else {
            Issue.record("expected a tab")
            return
        }
        #expect(index == 29)
        #expect(tab.location == Self.folder("/29"))
        #expect(session.closedItems.count == 24)
        session.clearClosedItems()
        #expect(session.nextClosedItem == nil)
    }

    @Test func closedTabBatchesKeepTheirOrder() throws {
        let tabs = [TabState(location: .home), TabState(location: .trash)]
        var session = SessionState()
        let window = UUID()
        session.pushClosedItem(.tabs(tabs, windowID: window, indices: [1, 2]))
        let decoded = try JSONDecoder().decode(SessionState.self, from: session.encoded())
        guard case .tabs(let restored, let id, let indices) = decoded.nextClosedItem else {
            Issue.record("expected a batch")
            return
        }
        #expect(restored.map(\.location) == [.home, .trash])
        #expect(id == window && indices == [1, 2])
        #expect(decoded.nextClosedItem?.isWindow == false)
    }

    @Test func restoreTrimsHistoriesAndOrdersWindowsBackToFront() {
        var history = NavigationHistory(location: Self.folder("/0"))
        for index in 1...30 { history.push(Self.folder("/\(index)")) }
        let front = WindowState(tabs: [TabState(history: history)], zOrder: 0)
        let back = WindowState(tabs: [TabState(location: .home)], zOrder: 3)
        let empty = WindowState(tabs: [], zOrder: 1)
        let session = SessionState(windows: [front, back, empty])
        let withHistory = session.windowsForRestore(restoreHistory: true)
        #expect(withHistory.map(\.id) == [back.id, front.id])
        #expect(withHistory[1].tabs[0].history.back.count == 20)
        let withoutHistory = session.windowsForRestore(restoreHistory: false)
        #expect(withoutHistory[1].tabs[0].history.back.isEmpty)
        #expect(withoutHistory[1].tabs[0].location == Self.folder("/30"))
    }

    @Test func selectedTabFallsBackToTheFirst() {
        let tab = TabState(location: .home)
        var window = WindowState(tabs: [tab, TabState(location: .trash)], selectedTabID: UUID())
        #expect(window.selectedIndex == 0)
        window.tabs = []
        #expect(window.selectedIndex == nil)
    }

    @Test func duplicatedTabsCopyTheirState() {
        var history = NavigationHistory(location: Self.folder("/a"))
        history.push(Self.folder("/a/b"))
        let tab = TabState(history: history, search: SearchRequest(query: "x", scope: .home), navigationPaneExpansion: ["n"])
        let copy = tab.duplicated()
        #expect(copy.id != tab.id)
        #expect(copy.history == tab.history)
        #expect(copy.search == tab.search && copy.navigationPaneExpansion == tab.navigationPaneExpansion)
    }

    // MARK: Launch decisions (TAB-070, TAB-071, TAB-072)

    private func stored(clean: Bool, streak: Int = 0) -> SessionState {
        SessionState(windows: [WindowState(tabs: [TabState(location: .home)])], cleanExit: clean, consecutiveUncleanExits: streak)
    }

    static let planCases: [(AppSettings.ReopenWindows, SessionState.LaunchKind, Bool, String)] = [
        (.always, .normal, false, "restore"),
        (.always, .login, false, "restore"),
        (.always, .normal, true, "start"),
        (.always, .login, true, "none"),
        (.whenLoggingIn, .login, false, "restore"),
        (.whenLoggingIn, .normal, false, "start"),
        (.never, .normal, false, "start"),
        (.never, .login, false, "none"),
    ]

    private func describe(_ plan: SessionState.RestorePlan) -> String {
        switch plan.action {
        case .restore: "restore"
        case .openStartLocationWindow: "start"
        case .openNoWindow: "none"
        }
    }

    @Test(arguments: planCases)
    func restorePlan(mode: AppSettings.ReopenWindows, launch: SessionState.LaunchKind, shift: Bool, expected: String) {
        let plan = SessionState.restorePlan(for: stored(clean: true), mode: mode, launch: launch, shiftHeld: shift, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(describe(plan) == expected)
        #expect(!plan.offersReopenAfterCrash)
    }

    @Test func nothingToRestoreOpensTheStartLocation() {
        #expect(describe(SessionState.restorePlan(for: nil, mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)) == "start")
        #expect(describe(SessionState.restorePlan(for: SessionState(), mode: .always, launch: .login, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)) == "none")
    }

    @Test func crashRecovery() {
        // Not restored automatically after an unclean exit: the banner is offered.
        let never = SessionState.restorePlan(for: stored(clean: false), mode: .never, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(describe(never) == "start" && never.offersReopenAfterCrash)
        let off = SessionState.restorePlan(for: stored(clean: false), mode: .never, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: false)
        #expect(!off.offersReopenAfterCrash)
        // Restored automatically: no banner.
        let restored = SessionState.restorePlan(for: stored(clean: false), mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: true)
        #expect(describe(restored) == "restore" && !restored.offersReopenAfterCrash)
        // Crash-loop guard: after two consecutive unclean exits the banner replaces the restore.
        let loop = SessionState.restorePlan(for: stored(clean: false, streak: 1), mode: .always, launch: .normal, shiftHeld: false, restoreHistory: true, offerReopenAfterCrash: false)
        #expect(describe(loop) == "start" && loop.offersReopenAfterCrash)
    }

    @Test func cleanExitBookkeeping() {
        var session = SessionState()
        #expect(session.cleanExit)
        session.markLaunched()
        #expect(!session.cleanExit && session.consecutiveUncleanExits == 0)
        session.markLaunched()
        #expect(session.consecutiveUncleanExits == 1)
        session.markLaunched()
        #expect(session.consecutiveUncleanExits == 2)
        session.markCleanExit()
        #expect(session.cleanExit && session.consecutiveUncleanExits == 0)
    }
}
