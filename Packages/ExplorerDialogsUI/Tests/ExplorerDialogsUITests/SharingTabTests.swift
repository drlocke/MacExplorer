import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerFileSystem
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Properties ▸ Sharing (PANE-137, PANE-152, DEV-056).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SharingTabTests {
    static let sam = PermissionPrincipal(kind: .user, id: 502)

    private func sharingTab(_ fixture: PropertiesFixture, folder: URL, language: String = "en") async throws -> (PropertiesWindowController, SharingTab) {
        let controller = try await inLanguage(language) { try await fixture.open([folder]) }
        let tab = try #require(controller.tab(.sharing) as? SharingTab)
        await tab.pendingWork?.value
        LocalizationOverride.$language.withValue(language) { tab.refresh() }
        return (controller, tab)
    }

    @Test func anUnsharedFolderSaysNotShared() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Projects")
        let (_, tab) = try await sharingTab(fixture, folder: folder)
        #expect(tab.statusValue.stringValue == "Not Shared")
        #expect(tab.pathValue.stringValue.isEmpty)
        #expect(tab.nameValue.stringValue == "Projects")
        #expect(tab.shareButton.isEnabled)
        #expect(tab.advancedButton.isEnabled)
        #expect(tab.statusValue.accessibilityLabel() == "Sharing status: Not Shared")
    }

    @Test func aSharedFolderShowsItsNetworkPathAndCopiesIt() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Team Files")
        fixture.dataSource.setSharePoint(SharePoint(name: "Team Files", path: folder.dialogPath), for: folder)
        let (_, tab) = try await sharingTab(fixture, folder: folder)
        #expect(tab.statusValue.stringValue == "Shared")
        #expect(tab.pathValue.stringValue == "smb://Alexs-Mac.local/Team%20Files")
        tab.copyButton.performClick(nil)
        #expect(fixture.base.testPasteboard.pasteboard.string(forType: .string) == "smb://Alexs-Mac.local/Team%20Files")
        #expect(fixture.base.announcements.last?.0 == withLanguage("en") { loc("accessibility.properties.pathCopied") } ||
                fixture.base.announcements.last?.0 == withLanguage("de") { loc("accessibility.properties.pathCopied") })
        #expect(tab.copyButton.accessibilityLabel() == withLanguage("en") { loc("properties.sharing.copyPath") } ||
                tab.copyButton.accessibilityLabel() == withLanguage("de") { loc("properties.sharing.copyPath") })
    }

    @Test func fileSharingOffShowsTheNoticeAndTheSettingsButton() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.dataSource.setFileSharingOn(false)
        let folder = fixture.folder("Projects")
        let (_, tab) = try await sharingTab(fixture, folder: folder, language: "de")
        #expect(!tab.offNote.isHidden)
        #expect(tab.offNote.superview?.isHidden == false)
        #expect(withLanguage("de") { loc("properties.sharing.fileSharingOff") } == "Die Dateifreigabe ist deaktiviert. Aktiviere sie in den Systemeinstellungen.")
        tab.settingsButton.performClick(nil)
        #expect(fixture.openedURLs.last == FileSharingService.settingsURL)
    }

    @Test func advancedSharingSharesUnderTheChosenName() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Projects")
        let (_, tab) = try await sharingTab(fixture, folder: folder)
        tab.advancedButton.performClick(nil)
        let presentation = try await fixture.base.waitForPresentation(count: 2)
        let window = try #require(presentation.window as? DialogWindow)
        let shareBox = try #require(window.contentView?.descendant(identifier: "properties.sharing.shareThisFolder") as? NSButton)
        let nameField = try #require(window.contentView?.descendant(identifier: "properties.sharing.shareNameField") as? NSTextField)
        #expect(shareBox.state == .off)
        #expect(!nameField.isEnabled)
        shareBox.performClick(nil)
        #expect(nameField.isEnabled)
        #expect(nameField.stringValue == "Projects")
        nameField.stringValue = "Build Output"
        let ok = try #require(window.contentView?.allSubviews.compactMap { $0 as? DialogButton }.first { $0.spec.id == "ok" })
        ok.performClick(nil)
        try await eventuallyOnMain("shared") { tab.state?.isShared == true }
        #expect(fixture.dataSource.sharingLog == ["share \(folder.dialogPath) as Build Output"])
        inLanguageSync("en") { tab.refresh() }
        #expect(tab.statusValue.stringValue == "Shared")
        #expect(tab.pathValue.stringValue == "smb://Alexs-Mac.local/Build%20Output")
    }

    @Test func advancedSharingRenamesAndStopsShares() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Projects")
        fixture.dataSource.setSharePoint(SharePoint(name: "Projects", path: folder.dialogPath), for: folder)
        let (_, tab) = try await sharingTab(fixture, folder: folder)
        let shared = try #require(tab.state)
        await tab.applyAdvanced(AdvancedSharingSheet.Result(shares: true, shareName: "Work"), to: folder, current: shared)
        #expect(fixture.dataSource.sharingLog == ["stop \(folder.dialogPath)", "share \(folder.dialogPath) as Work"])
        let renamed = try #require(tab.state)
        #expect(renamed.sharePoint?.name == "Work")
        await tab.applyAdvanced(AdvancedSharingSheet.Result(shares: true, shareName: "Work"), to: folder, current: renamed)
        #expect(fixture.dataSource.sharingLog.count == 2)
        await tab.applyAdvanced(AdvancedSharingSheet.Result(shares: false, shareName: "Work"), to: folder, current: renamed)
        #expect(fixture.dataSource.sharingLog.last == "stop \(folder.dialogPath)")
        #expect(tab.state?.isShared == false)
    }

    @Test func aFailedShareIsReportedAndACancelledPromptIsNot() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Projects")
        let (controller, tab) = try await sharingTab(fixture, folder: folder)
        let state = try #require(tab.state)
        fixture.dataSource.setSharingError(ExplorerError(.cancelled, url: folder))
        await tab.applyAdvanced(AdvancedSharingSheet.Result(shares: true, shareName: "Projects"), to: folder, current: state)
        #expect(controller.model.currentAlert == nil)
        fixture.dataSource.setSharingError(ExplorerError(.accessDenied, url: folder))
        let task = Task { await tab.applyAdvanced(AdvancedSharingSheet.Result(shares: true, shareName: "Projects"), to: folder, current: state) }
        let alert = try await fixture.waitForAlert(of: controller.model)
        #expect(alert.alert.messageText == withLanguage("en") { loc("properties.sharing.failed") } ||
                alert.alert.messageText == withLanguage("de") { loc("properties.sharing.failed") })
        alert.choose("ok")
        await task.value
    }

    @Test func theAdvancedSheetNeedsANameToShare() {
        let sheet = AdvancedSharingSheet(isShared: false, shareName: "Projects")
        #expect(sheet.okButton.isEnabled)
        sheet.shareBox.performClick(nil)
        sheet.nameField.stringValue = "   "
        sheet.updateEnabled()
        #expect(!sheet.okButton.isEnabled)
        sheet.shareBox.performClick(nil)
        #expect(sheet.okButton.isEnabled)
        #expect(sheet.nameField.accessibilityTitleUIElement() as? NSTextField === sheet.nameLabel)
    }

    // MARK: Share with people

    static func folderState(entries: [ACLEntrySpec] = []) -> SecurityEditState {
        SecurityEditState(isDirectory: true, mode: 0o755, ownerName: "alex", groupName: "staff", entries: entries,
                          principalNames: [sam: "sam", .everyone: "everyone"])
    }

    static var accounts: PropertiesAccounts {
        PropertiesAccounts(users: [PropertiesAccount(principal: PermissionPrincipal(kind: .user, id: 501), name: "alex"), PropertiesAccount(principal: sam, name: "sam")],
                           groups: [PropertiesAccount(principal: .everyone, name: "everyone")], currentUserID: 501, currentUserGroups: [20])
    }

    @Test func thePeopleSheetListsTheOwnerEveryoneAndACLPrincipals() {
        let entry = ACLEntrySpec(kind: .allow, principal: Self.sam, rights: SecurityEditState.rights(for: .readOnly, isDirectory: true).allow,
                                 inheritance: [.fileInherit, .directoryInherit])
        let sheet = withLanguage("en") {
            ShareWithPeopleSheet(folderName: "Projects", state: Self.folderState(entries: [entry]), accounts: Self.accounts, host: RecordingDialogHost())
        }
        #expect(withLanguage("en") { sheet.rows.map(\.name) } == ["alex", "everyone", "sam"])
        #expect(sheet.tableView.numberOfRows == 3)
        sheet.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        #expect(!sheet.removeButton.isEnabled)
        sheet.tableView.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        #expect(sheet.removeButton.isEnabled)
        let ownerCell = sheet.tableView(sheet.tableView, viewFor: sheet.tableView.tableColumns[1], row: 0)
        #expect((ownerCell as? NSTextField)?.stringValue == withLanguage("en") { loc("properties.sharing.people.owner") } ||
                (ownerCell as? NSTextField)?.stringValue == withLanguage("de") { loc("properties.sharing.people.owner") })
        let samCell = sheet.tableView(sheet.tableView, viewFor: sheet.tableView.tableColumns[1], row: 2) as? NSPopUpButton
        #expect(samCell?.numberOfItems == 2)
        let everyoneCell = sheet.tableView(sheet.tableView, viewFor: sheet.tableView.tableColumns[1], row: 1) as? NSPopUpButton
        #expect(everyoneCell?.numberOfItems == 3)
    }

    @Test func addingAPersonWithReadWriteBecomesAnACLEntry() {
        let sheet = ShareWithPeopleSheet(folderName: "Projects", state: Self.folderState(), accounts: Self.accounts, host: RecordingDialogHost())
        sheet.add(PropertiesAccount(principal: Self.sam, name: "sam"))
        let row = sheet.rows.first { $0.principal == Self.sam }
        #expect(row?.privilege == .readOnly)
        if let row { sheet.setLevel(.readWrite, for: row) }
        let rights = SecurityEditState.rights(for: .readWrite, isDirectory: true)
        #expect(sheet.state.changes == [.addEntry(ACLEntrySpec(kind: .allow, principal: Self.sam, rights: rights.allow,
                                                               inheritance: [.fileInherit, .directoryInherit]))])
    }

    @Test func sharingWithPeopleWritesThePermissionsAndSharesTheFolder() async throws {
        let fixture = try await PropertiesFixture.make()
        let folder = fixture.folder("Projects")
        let (_, tab) = try await sharingTab(fixture, folder: folder)
        let state = try #require(tab.state)
        let change = PermissionChange.addEntry(ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read))
        let task = Task { await tab.share(folder, permissions: [change], current: state) }
        try await fixture.waitForIntents(1)
        try await fixture.finishJobs(of: task)
        guard case .setPermissions(let targets, .change(let changes, let recursive))? = fixture.intents.first else {
            Issue.record("Share… writes the permissions")
            return
        }
        #expect(targets.map(\.dialogPath) == [folder.dialogPath])
        #expect(changes == [change])
        #expect(!recursive)
        #expect(fixture.dataSource.sharingLog == ["share \(folder.dialogPath) as Projects"])
        #expect(tab.state?.isShared == true)
    }

    @Test func sharingTextsAreLocalized() {
        withLanguage("de") {
            #expect(loc("properties.tab.sharing") == "Freigabe")
            #expect(loc("properties.sharing.notShared") == "Nicht freigegeben")
            #expect(loc("properties.sharing.advanced") == "Erweiterte Freigabe\u{00A0}…")
            #expect(FinderPrivilege.readWrite.sharingTitle == "Lesen/Schreiben")
        }
        withLanguage("en") {
            #expect(loc("properties.sharing.heading") == "Network File and Folder Sharing")
            #expect(FinderPrivilege.readOnly.sharingTitle == "Read")
        }
    }

    @Test func theNetworkPathNeedsAHostName() {
        let point = SharePoint(name: "Projects", path: "/Users/alex/Projects")
        #expect(FolderSharingState(isFileSharingOn: true, sharePoint: point, localHostName: nil).networkPath == nil)
        #expect(FolderSharingState(isFileSharingOn: true, sharePoint: point, localHostName: "Mac.local").networkPath?.absoluteString == "smb://Mac.local/Projects")
        #expect(FolderSharingState(isFileSharingOn: true, sharePoint: nil, localHostName: "Mac").networkPath == nil)
    }
}
