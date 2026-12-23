import Foundation
import Testing
@testable import ExplorerCore

/// The second folder of a tab in the session (TAB-083).
struct TabSplitStateTests {
    private static func folder(_ path: String) -> Location { LocationHierarchyTests.folder(path) }

    private func splitTab() -> TabState {
        var tab = TabState(location: Self.folder("/Users/alex/Downloads"))
        tab.split = TabState.Split(companion: TabState(location: Self.folder("/Users/alex/Documents")), companionIsLeading: true, companionIsFocused: true, fraction: 0.4)
        return tab
    }

    @Test func aSplitTabRoundTrips() throws {
        let tab = splitTab()
        #expect(try JSONDecoder().decode(TabState.self, from: JSONEncoder().encode(tab)) == tab)
    }

    @Test func anUnreadableSecondFolderKeepsTheTab() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(splitTab())) as? [String: Any])
        object["split"] = ["companion": "nonsense"]
        let decoded = try JSONDecoder().decode(TabState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.split == nil)
        #expect(decoded.location == Self.folder("/Users/alex/Downloads"))
    }

    @Test func aCopyHasNewIdentitiesOnBothSides() throws {
        let tab = splitTab()
        let copy = tab.duplicated()
        let companion = try #require(copy.split?.companion)
        #expect(copy.id != tab.id)
        #expect(companion.id != tab.split?.companion.id)
        #expect(companion.location == tab.split?.companion.location)
    }

    @Test func restoringTrimsTheHistoryOfBothSides() throws {
        var tab = splitTab()
        tab.split?.companion.history.push(Self.folder("/Users/alex/Music"), leavingState: .init())
        let restored = tab.preparedForRestore(restoreHistory: false)
        #expect(restored.split?.companion.history.canGoBack == false)
        #expect(restored.split?.companion.location == Self.folder("/Users/alex/Music"))
    }

    @Test func theDividerStaysInItsRangeAndSplitsDoNotNest() {
        let nested = TabState.Split(companion: splitTab(), fraction: 0.99)
        #expect(nested.companion.split == nil)
        #expect(nested.fraction == TabState.Split.fractionRange.upperBound)
        #expect(TabState.Split.clamped(.nan) == 0.5)
    }
}
