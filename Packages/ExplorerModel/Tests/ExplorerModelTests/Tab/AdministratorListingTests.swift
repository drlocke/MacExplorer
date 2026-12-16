import ExplorerCore
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// DEV-162: Open as Administrator (Read-Only) lists a folder the user cannot read through the
/// administrator helper (a fake here) and shows its items read-only; Refresh lists it as the
/// user again.
@MainActor
@Suite("Open as Administrator", .timeLimit(.minutes(2)), .limitedConcurrency) struct AdministratorListingTests {
    private func makeDeniedFolder() async throws -> (ModelFixture, TabModel, URL) {
        let fixture = try await ModelFixture.make()
        let path = fixture.home + "/Documents/Private"
        fixture.fileSystem.addFolder(path)
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: path)), for: path)
        let window = try await fixture.openWindow(at: "Documents/Private")
        let tab = try #require(window.activeTab)
        guard case .accessDenied? = tab.placeholder else {
            Issue.record("expected the access-denied page, got \(String(describing: tab.placeholder))")
            throw FixtureError.missingTab
        }
        return (fixture, tab, URL(filePath: path, directoryHint: .isDirectory))
    }

    private static let entries = [
        PrivilegedDirectoryEntry(name: "Budget.xlsx", isDirectory: false),
        PrivilegedDirectoryEntry(name: "Letters", isDirectory: true),
        PrivilegedDirectoryEntry(name: "Tool.app", isDirectory: true),
        PrivilegedDirectoryEntry(name: "AC:DC.txt", isDirectory: false), // posix-name: the on-disk form of “AC/DC.txt”
        PrivilegedDirectoryEntry(name: ".secret", isDirectory: false),
    ]

    @Test func theFolderIsListedThroughTheHelperAndShownReadOnly() async throws {
        let (fixture, tab, folder) = try await makeDeniedFolder()
        let helper = FakePrivilegedExecutor()
        helper.setListing(Self.entries, for: folder)
        try await LocalizationOverride.$language.withValue("en") {
            try await tab.showReadOnlyAsAdministrator(folder, using: helper)
        }

        // One request: `ls` of the folder, with the prompt's sentence.
        let request = try #require(helper.recordedRequests.first)
        #expect(helper.recordedRequests.count == 1)
        #expect(request.commands.map(\.operation) == [.listDirectory(folder)])
        #expect(request.reason == "MacExplorer wants to show the contents of “Private”.")

        // The page goes; the items appear (hidden ones only with hidden items shown).
        try await eventuallyOnMain("the items are shown") { tab.contents.snapshot.count == 4 && !tab.contents.isArranging }
        #expect(tab.placeholder == nil)
        #expect(tab.isShowingAdministratorListing)
        let items = tab.contents.snapshot.items
        #expect(Set(items.map(\.displayName)) == ["Budget.xlsx", "Letters", "Tool.app", "AC/DC.txt"])
        #expect(items.first { $0.name == "Letters" }?.kind == .folder)
        #expect(items.first { $0.name == "Tool.app" }?.kind == .package)
        #expect(items.first { $0.name == "Budget.xlsx" }?.kind == .file)
        #expect(items.allSatisfy { $0.flags.contains(.readOnly) })
        #expect(items.first { $0.name == "Letters" }?.url.modelPath == folder.modelPath + "/Letters")
        #expect(tab.directory?.table.item(withID: ItemID(url: folder.appending(component: ".secret")))?.flags.contains(.hidden) == true)

        // Read-only: nothing can be created, pasted, renamed, cut or deleted.
        let capabilities = tab.capabilities
        #expect(!capabilities.canCreateItems && !capabilities.canPaste && !capabilities.canRenameItems)
        #expect(!capabilities.canCutItems && !capabilities.canMoveItemsToTrash && !capabilities.canDeleteItems)
        #expect(capabilities.dropBehavior == .refuse && capabilities.pasteDestination == nil && !capabilities.isLive)

        // A second tab on the folder shares the listing.
        let window = try #require(tab.window)
        let other = window.openTab(at: fixture.location("Documents/Private"), activate: true)
        try await fixture.waitUntilLoaded(other)
        #expect(other.isShowingAdministratorListing && other.contents.snapshot.count == 4)

        // Refresh lists the folder as the user again: access is still denied.
        tab.refresh()
        try await eventuallyOnMain("the page returns") {
            if case .accessDenied? = tab.placeholder { return true }
            return false
        }
        #expect(!tab.isShowingAdministratorListing)
        #expect(tab.directory?.table.isEmpty == true, "the administrator listing is gone")
        #expect(tab.capabilities == tab.directory?.capabilities)
        #expect(helper.recordedRequests.count == 1, "Refresh does not ask for the password")
    }

    @Test func decliningThePasswordKeepsTheAccessDeniedPage() async throws {
        let (_, tab, folder) = try await makeDeniedFolder()
        let helper = FakePrivilegedExecutor()
        helper.setFailure(ExplorerError(.cancelled))
        await #expect(throws: ExplorerError.self) { try await tab.showReadOnlyAsAdministrator(folder, using: helper) }
        do {
            try await tab.showReadOnlyAsAdministrator(folder, using: helper)
        } catch {
            #expect(error.kind == .cancelled)
        }
        guard case .accessDenied? = tab.placeholder else {
            Issue.record("the page stays")
            return
        }
        #expect(!tab.isShowingAdministratorListing)

        // Another folder than the one the tab shows is refused without asking.
        let requests = helper.recordedRequests.count
        helper.setFailure(nil)
        await #expect(throws: ExplorerError.self) {
            try await tab.showReadOnlyAsAdministrator(URL(filePath: "/Users/other", directoryHint: .isDirectory), using: helper)
        }
        #expect(helper.recordedRequests.count == requests)
    }

    @Test func theTextsAreLocalized() {
        LocalizationOverride.withLanguage("en") {
            #expect(NavigationTexts.administratorListingReason(name: "Private") == "MacExplorer wants to show the contents of “Private”.")
            #expect(NavigationTexts.administratorListingNotice == "Shown with administrator rights. Read-only.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(NavigationTexts.administratorListingReason(name: "Private") == "MacExplorer möchte den Inhalt von „Private“ anzeigen.")
            #expect(NavigationTexts.administratorListingNotice == "Mit Administratorrechten angezeigt. Schreibgeschützt.")
        }
    }

    @Test func theFakeHelperWritesLsOutputThatParsesBack() async throws {
        let helper = FakePrivilegedExecutor()
        let folder = URL(filePath: "/Users/other/Private", directoryHint: .isDirectory)
        let tricky = [PrivilegedDirectoryEntry(name: "two\nlines", isDirectory: false), PrivilegedDirectoryEntry(name: "back\\slash", isDirectory: true)]
        helper.setListing(tricky, for: folder)
        #expect(try await helper.listDirectory(folder, reason: "test") == tricky)
        await #expect(throws: ExplorerError.self) { _ = try await helper.listDirectory(URL(filePath: "/unknown"), reason: "test") }
    }
}
