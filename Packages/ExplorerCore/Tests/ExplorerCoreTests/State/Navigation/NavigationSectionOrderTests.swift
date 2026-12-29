import Foundation
import Testing
@testable import ExplorerCore

/// PANE-169: the order of the navigation pane's sections and the two settings behind it.
struct NavigationSectionOrderTests {
    typealias Section = AppSettings.NavigationPaneSection

    @Test func workspacesAndServersComeLastByDefault() {
        #expect(NavigationSectionOrder.standard.sections == [.cloud, .quickAccess, .locations, .tags, .workspaces, .servers])
        #expect(NavigationSectionOrder.standard.isStandard)
        #expect(NavigationSectionOrder(stored: AppSettings().navigation.paneSectionOrder) == .standard)
        #expect(Section.allCases.filter { !$0.isExpandedByDefault } == [.workspaces, .servers])
        #expect(AppSettings().ui.navigationPaneExpandedSections["servers"] == false)
        #expect(AppSettings().ui.navigationPaneExpandedSections["quickAccess"] == true)
    }

    @Test func unknownNamesStayAndRepeatedOnesGo() {
        let stored = ["servers", "timeline", "quickAccess", "servers", "locations", "cloud", "tags", "workspaces", "notes"]
        let order = NavigationSectionOrder(stored: stored)
        #expect(order.names == ["servers", "timeline", "quickAccess", "locations", "cloud", "tags", "workspaces", "notes"])
        #expect(order.sections == [.servers, .quickAccess, .locations, .cloud, .tags, .workspaces])
        #expect(!order.isStandard)
    }

    /// A list of an older version lacks the newer sections: each goes to its default place.
    @Test(arguments: [
        (["quickAccess", "locations", "tags"], ["cloud", "quickAccess", "locations", "tags", "workspaces", "servers"]),
        (["servers"], ["cloud", "quickAccess", "locations", "tags", "workspaces", "servers"]),
        (["tags", "quickAccess", "cloud", "locations"], ["tags", "workspaces", "servers", "quickAccess", "cloud", "locations"]),
        (["notes"], ["cloud", "quickAccess", "locations", "tags", "workspaces", "servers", "notes"]),
    ])
    func missingSectionsGetTheirDefaultPlace(stored: [String], names: [String]) {
        #expect(NavigationSectionOrder(stored: stored).names == names)
    }

    @Test func aMovePassesTheSectionsThatAreNotShown() throws {
        // Cloud and Tags are not shown: Servers passes Workspaces, then Locations, then Quick access.
        let shown: [Section] = [.quickAccess, .locations, .workspaces, .servers]
        let first = try #require(NavigationSectionOrder.standard.moving(.servers, toGap: 2, among: shown))
        #expect(first.sections == [.cloud, .quickAccess, .locations, .tags, .servers, .workspaces])
        let second = try #require(first.moving(.servers, toGap: 1, among: [.quickAccess, .locations, .servers, .workspaces]))
        #expect(second.sections == [.cloud, .quickAccess, .servers, .locations, .tags, .workspaces])
        let down = try #require(NavigationSectionOrder.standard.moving(.quickAccess, toGap: 4, among: shown))
        #expect(down.sections == [.cloud, .locations, .tags, .workspaces, .servers, .quickAccess])
        let one = try #require(NavigationSectionOrder.standard.moving(.quickAccess, toGap: 2, among: shown))
        #expect(one.sections == [.cloud, .locations, .quickAccess, .tags, .workspaces, .servers])
    }

    @Test func aMoveKeepsTheNamesOfANewerVersion() throws {
        let order = NavigationSectionOrder(stored: ["cloud", "notes", "quickAccess", "locations", "tags", "workspaces", "timeline", "servers"])
        let moved = try #require(order.moving(.servers, toGap: 0, among: [.quickAccess, .locations, .servers]))
        #expect(moved.names == ["cloud", "notes", "servers", "quickAccess", "locations", "tags", "workspaces", "timeline"])
    }

    @Test func aMoveToTheOwnPlaceOrOutsideIsNone() {
        let shown: [Section] = [.quickAccess, .locations, .servers]
        for gap in [1, 2, -1, 4] {
            #expect(NavigationSectionOrder.standard.moving(.locations, toGap: gap, among: shown) == nil, "\(gap)")
        }
        #expect(NavigationSectionOrder.standard.moving(.tags, toGap: 0, among: shown) == nil, "a section that is not shown")
    }

    /// The order survives storing with the names this version doesn't know, and Restore Defaults
    /// resets it; the folding is window state and stays.
    @Test func theSettingsKeepUnknownSections() throws {
        var settings = AppSettings()
        let stored = settings.setStoredValue(.array([.string("servers"), .string("notes")]), forKey: "navigation.pane.sectionOrder")
        #expect(stored)
        #expect(settings.navigation.paneSectionOrder == ["servers", "notes"])
        let folded = settings.setStoredValue(.object(["notes": .bool(true), "servers": .bool(true)]), forKey: "ui.navigationPane.expandedSections")
        #expect(folded)
        let expanded = settings.ui.navigationPaneExpandedSections
        #expect(expanded["notes"] == true && expanded["servers"] == true && expanded["workspaces"] == false && expanded["tags"] == true)
        #expect(try #require(AppSettings.descriptor(forKey: "navigation.pane.sectionOrder")).resetByRestoreDefaults)
        #expect(!(try #require(AppSettings.descriptor(forKey: "ui.navigationPane.expandedSections")).resetByRestoreDefaults))
    }
}
