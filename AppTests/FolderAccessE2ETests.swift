import AppKit
import Darwin
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// A folder of this Mac that belongs to another user and that this user can neither list nor
/// enter (DEV-162): the system administrator's home folder `/private/var/root` (`drwxr-x---`,
/// owned by root, group wheel). The tests only read its owner and try to list it; nothing in it
/// is changed.
nonisolated enum OtherUsersFolder {
    /// The folder, `nil` when this Mac has none of that kind (another owner, not readable).
    static var url: URL? {
        let candidate = URL(fileURLWithPath: "/private/var/root", isDirectory: true)
        guard let owner = FolderOwnerLookup.owner(of: candidate), owner != getuid() else { return nil }
        return candidate.withUnsafeFileSystemRepresentation { path in path.map { access($0, R_OK) != 0 } ?? false } ? candidate : nil
    }
}

extension AppE2E {
    /// DEV-162 in the real app: the composition root gives the access-denied page its owner check
    /// and both commands their administrator helper, so another user's folder shows "You don't
    /// currently have permission to access this folder" with Open as Administrator (Read-Only)
    /// and Get Access Permanently… enabled; Open as Administrator lists the folder read-only
    /// through the helper (a recording fake here: no password prompt, nothing runs elevated), Get
    /// Access Permanently… asks with its warning first.
    @Suite(.timeLimit(.minutes(2))) struct FolderAccessE2ETests {
        /// The owner check of the page: the user's own folder is no other user's, a missing one
        /// is unknown, and an owner other than the user counts as another user.
        @Test func theOwnerLookupTellsTheUsersFoldersFromOtherUsersFolders() async throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerFolderOwner")
            let lookup = FolderOwnerLookup()
            #expect(await lookup.isOwnedByAnotherUser(directory.url) == false, "the user's own folder")
            #expect(await lookup.isOwnedByAnotherUser(directory.url.appending(component: "Missing", directoryHint: .isDirectory)) == nil,
                    "an owner that cannot be read is unknown")
            #expect(await FolderOwnerLookup(userID: getuid() &+ 1).isOwnedByAnotherUser(directory.url) == true, "seen by another user")
            let web = try #require(URL(string: "https://example.com/folder"))
            #expect(await lookup.isOwnedByAnotherUser(web) == nil, "not a file")
            if let other = OtherUsersFolder.url {
                #expect(await lookup.isOwnedByAnotherUser(other) == true, "\(other.path) belongs to another user")
            }
        }

        @Test(.enabled(if: OtherUsersFolder.url != nil, "needs a folder of another user that this user cannot read"))
        func anotherUsersFolderOffersBothAdministratorCommands() async throws {
            let folder = try #require(OtherUsersFolder.url)
            let helper = FakePrivilegedExecutor()
            helper.setListing([.init(name: "notes.txt", isDirectory: false), .init(name: "Library", isDirectory: true)], for: folder)
            let fixture = try await AppTestFixture.make { $0.privilegedExecutor = helper }
            defer { fixture.tearDown() }
            let (_, tab) = try await fixture.openKeyWindow(at: fixture.home)
            _ = await tab.navigate(to: .appFolder(folder))
            let browser = try #require(tab.browserView as? BrowserViewController)
            let openTitle = CommandCatalog.title(of: .fileOpenAsAdministrator)
            let accessTitle = CommandCatalog.title(of: .fileGetAccessPermanently)
            func button(_ title: String) -> NSButton? {
                descendants(of: browser.view, ofType: NSButton.self).first { $0.title == title && !$0.isHiddenOrHasHiddenAncestor }
            }
            try await eventuallyOnMain(timeout: .seconds(10), "the permission page shows both buttons") { button(openTitle) != nil && button(accessTitle) != nil }
            try await eventuallyOnMain(timeout: .seconds(5), "both buttons are enabled in the app") {
                button(openTitle)?.isEnabled == true && button(accessTitle)?.isEnabled == true
            }
            #expect(!fixture.dialogs.callNames.contains("showAlert"), "the page shows no alert")
            #expect(helper.recordedRequests.isEmpty, "nothing runs elevated before a click")

            // Get Access Permanently… warns first ("This changes the permissions of “root”.");
            // cancelled, it submits nothing.
            fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: AlertButton.cancel.id) }
            button(accessTitle)?.performClick(nil)
            try await eventuallyOnMain(timeout: .seconds(5), "the warning is shown") {
                fixture.dialogs.calls.contains { call in
                    if case .showAlert(let request) = call { return request.message == PermissionsJob.grantAccessWarning(for: folder) }
                    return false
                }
            }
            await settle(200)
            #expect(!fixture.app.operations.hasActiveJobs, "a cancelled warning submits no job")
            #expect(helper.recordedRequests.isEmpty)

            // Open as Administrator (Read-Only): the helper lists the folder, the tab shows it
            // read-only.
            button(openTitle)?.performClick(nil)
            try await eventuallyOnMain(timeout: .seconds(10), "the folder is listed with administrator rights") {
                tab.isShowingAdministratorListing && Set(tab.listedNames) == ["notes.txt", "Library"]
            }
            let request = try #require(helper.recordedRequests.first)
            #expect(helper.recordedRequests.count == 1)
            let listed = request.commands.compactMap { command -> String? in
                if case .listDirectory(let url) = command.operation { return url.resolvingSymlinksInPath().path }
                return nil
            }
            #expect(request.commands.count == 1 && listed == [folder.resolvingSymlinksInPath().path], "one vetted listing of the folder: \(request.commands)")
            #expect(request.reason == NavigationTexts.administratorListingReason(name: FileNameCodec.displayName(of: folder)))
            #expect(tab.contents.snapshot.items.allSatisfy { $0.flags.contains(.readOnly) }, "every item is read-only")
        }
    }
}
