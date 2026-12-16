import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-162: a folder of another user that the user cannot open (another user's home folder,
/// `drwx------`, fake EACCES) shows "You don't currently have permission to access this folder."
/// with Open as Administrator (Read-Only) and Get Access Permanently…, in English and German,
/// without an alert; the user's own denied folders and another user's drop box keep the NAV-G023
/// placeholders. The buttons run the Commands' handlers through the dispatcher (they act on the
/// tab's access-denied placeholder) and stay visible, dimmed, while a command cannot run.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct AccessDeniedViewTests {
    /// Another user's folder next to the home folder, denied with `EACCES` (no access, or a
    /// write-only drop box); the ownership checker answers `isAnotherUsers` for it.
    private func makeFixture(isDropBox: Bool = false, isAnotherUsers: Bool? = true) async throws -> (BrowserFixture, URL) {
        let fixture = try await BrowserFixture.make()
        let path = fixture.root + "/Users/sam"
        fixture.fileSystem.addFolder(path)
        fixture.fileSystem.addFile(path + "/diary.txt")
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        fixture.fileSystem.setListingError(ExplorerError(.accessDenied, url: folder), for: path)
        fixture.fileSystem.setAccessClass(isDropBox ? .writeOnly : .noAccess, for: path)
        fixture.environment.folderOwnership = FakeFolderOwnership(answers: [folder.standardizedFileURL.path: isAnotherUsers])
        return (fixture, folder)
    }

    private func normalized(_ text: String) -> String { text.replacingOccurrences(of: "\u{00A0}", with: " ") }

    @Test func anotherUsersFolderShowsThePermissionPageWithBothButtons() async throws {
        let (fixture, folder) = try await makeFixture()
        let recorder = fixture.record([.fileOpenAsAdministrator, .fileGetAccessPermanently])
        // From a folder of the key window with the list focused, like a double-click on "sam".
        let controller = try await fixture.open("Documents")
        fixture.app.keyWindowID = fixture.window?.id
        fixture.focusList()
        let start = fixture.fakes.announcements.posts.count
        _ = await fixture.tab.navigate(to: .folder(folder))
        try await eventuallyOnMain("the permission page shows") {
            if case .access(.anotherUser, _) = controller.stateView.state { return true }
            return false
        }
        #expect(fixture.dialogs.calls.isEmpty, "no alert")
        #expect(fixture.tab.placeholder?.isFailure == true)
        let view = try #require(controller.stateView.emptyStateView)
        let title = BrowserContentState.accessTitle(.anotherUser, folderName: "sam")
        #expect(view.content.title == title)
        #expect(view.content.message == nil)
        #expect(view.buttons.map(\.title) == [CommandCatalog.title(of: .fileOpenAsAdministrator), CommandCatalog.title(of: .fileGetAccessPermanently)])
        #expect(view.buttons.allSatisfy { $0.isEnabled })
        LocalizationOverride.$language.withValue("en") {
            #expect(BrowserContentState.accessTitle(.anotherUser, folderName: "sam") == "You don’t currently have permission to access this folder.")
            #expect(ContentStateAction.command(.fileOpenAsAdministrator).title() == "Open as Administrator (Read-Only)")
            #expect(ContentStateAction.command(.fileGetAccessPermanently).title() == "Get Access Permanently…")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(BrowserContentState.accessTitle(.anotherUser, folderName: "sam") == "Du hast zurzeit keine Berechtigung für den Zugriff auf diesen Ordner.")
            #expect(ContentStateAction.command(.fileOpenAsAdministrator).title() == "Als Administrator öffnen (schreibgeschützt)")
            #expect(normalized(ContentStateAction.command(.fileGetAccessPermanently).title()) == "Dauerhaft Zugriff erhalten …")
        }

        // VoiceOver hears the final page once, at high priority (A11Y-G018).
        try await eventuallyOnMain("the page is announced") {
            fixture.fakes.scheduler.advance(by: 0.2)
            return fixture.fakes.announcements.posts.dropFirst(start).contains { $0.text.hasPrefix(title) && $0.priority == .high }
        }
        let accessTitles = Set([title, BrowserContentState.accessTitle(.noAccess, folderName: "sam"), loc("state.access.denied.title")])
        #expect(fixture.fakes.announcements.posts.dropFirst(start).filter { post in accessTitles.contains { post.text.hasPrefix($0) } }.count == 1)
        // The first button takes the keyboard focus (A11Y-G018).
        try await eventuallyOnMain("Open as Administrator takes the focus") { fixture.hostWindow?.firstResponder === view.buttons.first }

        // The buttons run the commands for this tab.
        view.buttons[0].performClick(nil)
        try await eventuallyOnMain("Open as Administrator runs") { recorder.commands == [.fileOpenAsAdministrator] }
        view.buttons[1].performClick(nil)
        try await eventuallyOnMain("Get Access Permanently runs") { recorder.commands == [.fileOpenAsAdministrator, .fileGetAccessPermanently] }
        #expect(recorder.performed.allSatisfy { $0.1.tab === fixture.tab })
    }

    @Test func theUsersOwnFolderKeepsTheNoAccessPlaceholder() async throws {
        let (fixture, folder) = try await makeFixture(isAnotherUsers: false)
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the NAV-G023 placeholder shows") {
            if case .access(.noAccess, _) = controller.stateView.state { return true }
            return false
        }
        #expect(controller.stateView.state.actions == [.properties, .goBack])
        #expect(controller.stateView.emptyStateView?.content.message == BrowserContentState.accessMessage(.noAccess))
    }

    @Test func anOwnerThatCannotBeReadKeepsTheNoAccessPlaceholder() async throws {
        let (fixture, folder) = try await makeFixture(isAnotherUsers: nil)
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the NAV-G023 placeholder shows") {
            if case .access(.noAccess, _) = controller.stateView.state { return true }
            return false
        }
    }

    @Test func anotherUsersDropBoxKeepsSayingWhatTheUserCanDo() async throws {
        let (fixture, folder) = try await makeFixture(isDropBox: true)
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the drop box placeholder shows") {
            if case .access(.writeOnly, _) = controller.stateView.state { return true }
            return false
        }
        #expect(controller.stateView.state.actions == [.properties, .goBack])
    }

    @Test func commandsThatCannotRunKeepTheirButtonsDimmed() async throws {
        let (fixture, folder) = try await makeFixture()
        // Nothing handles the commands: the dispatcher disables them.
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the permission page shows") {
            if case .access(.anotherUser, _) = controller.stateView.state { return true }
            return false
        }
        let view = try #require(controller.stateView.emptyStateView)
        #expect(view.buttons.count == 2)
        #expect(view.buttons.allSatisfy { !$0.isEnabled })
        #expect(controller.stateView.firstButton == nil, "keyboard focus does not move to a dimmed button")
        // Both stay readable for VoiceOver.
        #expect((view.accessibilityChildren() ?? []).count == 2)
    }

    @Test func openAsAdministratorShowsTheItemsUnderAReadOnlyNotice() async throws {
        let (fixture, folder) = try await makeFixture()
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the permission page shows") {
            if case .access(.anotherUser, _) = controller.stateView.state { return true }
            return false
        }
        #expect(controller.pageBars.topBars.isEmpty)
        // What the Commands' Open as Administrator (Read-Only) does after the authentication.
        let helper = FakePrivilegedExecutor()
        helper.setListing([.init(name: "diary.txt", isDirectory: false), .init(name: "Letters", isDirectory: true)], for: folder)
        try await fixture.tab.showReadOnlyAsAdministrator(folder, using: helper)
        try await eventuallyOnMain("the items show") { controller.contentState.showsItems && Set(fixture.rowNames) == ["diary.txt", "Letters"] }
        try await eventuallyOnMain("the notice shows") { controller.pageBars.topBars.map(\.id) == ["folder.administratorListing"] }
        if case .info(let content)? = controller.pageBars.topBars.first {
            #expect(content.text == NavigationTexts.administratorListingNotice)
            #expect(content.style == .notice)
        }
        #expect(controller.pageBars.views["folder.administratorListing"]?.superview === controller.view)
        LocalizationOverride.$language.withValue("en") {
            #expect(NavigationTexts.administratorListingNotice == "Shown with administrator rights. Read-only.")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(NavigationTexts.administratorListingNotice == "Mit Administratorrechten angezeigt. Schreibgeschützt.")
        }

        // Refresh lists the folder as the user again: the page returns and the notice goes.
        fixture.tab.refresh()
        try await eventuallyOnMain("the page returns") {
            if case .access(.anotherUser, _) = controller.stateView.state { return true }
            return false
        }
        try await eventuallyOnMain("the notice goes") { controller.pageBars.topBars.isEmpty }
    }

    @Test func aFolderThatBecomesReadableIsListed() async throws {
        let (fixture, folder) = try await makeFixture()
        let controller = try await fixture.open(location: .folder(folder))
        try await eventuallyOnMain("the permission page shows") {
            if case .access(.anotherUser, _) = controller.stateView.state { return true }
            return false
        }
        // Get Access Permanently added the ACL entry: the folder lists after the re-check.
        fixture.fileSystem.setListingError(nil, for: fixture.root + "/Users/sam")
        fixture.fileSystem.setAccessClass(.normal, for: fixture.root + "/Users/sam")
        controller.recheckAccess()
        try await eventuallyOnMain("the contents show") { fixture.rowNames == ["diary.txt"] }
        #expect(controller.contentState.showsItems)
    }
}

/// Answers the owner question from a table of standardized paths.
private struct FakeFolderOwnership: FolderOwnershipChecking {
    let answers: [String: Bool?]

    func isOwnedByAnotherUser(_ folder: URL) async -> Bool? {
        answers[folder.standardizedFileURL.path] ?? nil
    }
}
