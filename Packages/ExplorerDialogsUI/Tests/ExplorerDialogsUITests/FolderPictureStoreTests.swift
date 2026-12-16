import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Properties ▸ Customize ▸ Folder pictures (PANE-139): the chosen picture reaches the view
/// settings store only with OK or Apply, Cancel leaves the store as it was, and Restore Default
/// removes a stored picture.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct FolderPictureStoreTests {
    /// A folder and a picture, both on disk and in the fake file system.
    private func items(_ fixture: PropertiesFixture) throws -> (folder: URL, picture: URL) {
        let folder = try fixture.base.temp.createFolder("Users/alex/Holiday")
        let picture = try fixture.base.temp.createFile("Users/alex/Pictures/beach.png", data: Data([0x89, 0x50, 0x4E, 0x47]))
        fixture.folder("Holiday")
        fixture.file("Pictures/beach.png")
        return (folder, picture)
    }

    private func stored(_ folder: URL, _ fixture: PropertiesFixture) async -> String? {
        await CustomizeStore.folderPicture(of: folder, app: fixture.app).map { Location.normalizedPath($0.path) }
    }

    /// Opens Customize and chooses `picture` with [Choose File…].
    private func choose(_ picture: URL, for folder: URL, _ fixture: PropertiesFixture) async throws -> (PropertiesWindowController, CustomizeTab) {
        fixture.panels.answers = [picture]
        let controller = try await fixture.open([folder], tab: .customize)
        let tab = try #require(controller.tab(.customize) as? CustomizeTab)
        await tab.pendingLoad?.value
        tab.chooseFileButton.performClick(nil)
        try await eventuallyOnMain("picture chosen") { controller.model.changes.folderPicture == .set(picture) }
        return (controller, tab)
    }

    @Test func okStoresThePictureAndRestoreDefaultRemovesIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let (folder, picture) = try items(fixture)
        #expect(await stored(folder, fixture) == nil)
        let (controller, _) = try await choose(picture, for: folder, fixture)
        #expect(await stored(folder, fixture) == nil, "nothing is stored before OK or Apply")
        #expect(await controller.ok() == .applied)
        _ = await controller.model.pendingExecution?.value
        let afterOK = await stored(folder, fixture)
        #expect(afterOK == Location.normalizedPath(picture.path(percentEncoded: false)))

        // A new window shows the stored picture; Restore Default removes it with Apply.
        let reopened = try await fixture.open([folder], tab: .customize)
        let tab = try #require(reopened.tab(.customize) as? CustomizeTab)
        try await eventuallyOnMain("stored picture loaded") { tab.restorePictureButton.isEnabled }
        tab.restorePictureButton.performClick(nil)
        #expect(reopened.model.changes.folderPicture == .remove)
        #expect(await stored(folder, fixture) != nil, "Restore Default waits for Apply")
        #expect(await reopened.apply() == .applied)
        #expect(await stored(folder, fixture) == nil)
    }

    @Test func applyStoresThePictureAndKeepsTheWindowOpen() async throws {
        let fixture = try await PropertiesFixture.make()
        let (folder, picture) = try items(fixture)
        let (controller, tab) = try await choose(picture, for: folder, fixture)
        #expect(await controller.apply() == .applied)
        #expect(await stored(folder, fixture) == Location.normalizedPath(picture.path(percentEncoded: false)))
        #expect(fixture.windows.controller(for: [folder]) === controller)
        await tab.pendingLoad?.value
        #expect(tab.restorePictureButton.isEnabled)
    }

    @Test func cancelLeavesTheStoreUnchanged() async throws {
        let fixture = try await PropertiesFixture.make()
        let (folder, picture) = try items(fixture)
        let (controller, _) = try await choose(picture, for: folder, fixture)
        controller.cancel()
        #expect(await stored(folder, fixture) == nil)

        // With a stored picture, Restore Default followed by Cancel keeps it.
        let (second, _) = try await choose(picture, for: folder, fixture)
        #expect(await second.ok() == .applied)
        _ = await second.model.pendingExecution?.value
        let third = try await fixture.open([folder], tab: .customize)
        let tab = try #require(third.tab(.customize) as? CustomizeTab)
        try await eventuallyOnMain("stored picture loaded") { tab.restorePictureButton.isEnabled }
        tab.restorePictureButton.performClick(nil)
        third.cancel()
        #expect(await stored(folder, fixture) == Location.normalizedPath(picture.path(percentEncoded: false)))
    }

    @Test func aPictureIsStoredWhileFolderViewsAreNotRemembered() async throws {
        let fixture = try await PropertiesFixture.make(settings: [AppSettings.Keys.viewRememberFolderViews.name: .bool(false)])
        let (folder, picture) = try items(fixture)
        let (controller, _) = try await choose(picture, for: folder, fixture)
        #expect(await controller.ok() == .applied)
        _ = await controller.model.pendingExecution?.value
        #expect(await stored(folder, fixture) == Location.normalizedPath(picture.path(percentEncoded: false)),
                "the folder picture is written although folder views are not remembered")
        // Restore Default removes it the same way.
        let removing = try await fixture.open([folder], tab: .customize)
        let tab = try #require(removing.tab(.customize) as? CustomizeTab)
        try await eventuallyOnMain("stored picture loaded") { tab.restorePictureButton.isEnabled }
        tab.restorePictureButton.performClick(nil)
        #expect(await removing.ok() == .applied)
        _ = await removing.model.pendingExecution?.value
        #expect(await stored(folder, fixture) == nil, "Restore Default removes the picture")
    }
}
