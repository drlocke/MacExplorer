import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Properties ▸ Security (PANE-120, PANE-121) and Advanced Security (PANE-123, PANE-124, DEV-159).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SecurityTabTests {
    static let sam = PermissionPrincipal(kind: .user, id: 502)

    static func state(mode: UInt16 = 0o640, isDirectory: Bool = false, entries: [ACLEntrySpec] = []) -> SecurityEditState {
        SecurityEditState(isDirectory: isDirectory, mode: mode, ownerName: "alex", groupName: "staff", entries: entries,
                          principalNames: [sam: "sam"])
    }

    // MARK: Rows (PANE-120)

    @Test func mode0640WithAnACLUserListsFourRows() {
        let entry = ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read)
        let rows = withLanguage("en") { Self.state(entries: [entry]).rows }
        #expect(rows.map(\.name) == ["alex", "staff", "everyone", "sam"])
        #expect(rows.map(\.privilege) == [.readWrite, .readOnly, .noAccess, .readOnly])
        #expect(rows[0].allowed.contains(.fullControl))
        #expect(!rows[1].allowed.contains(.write))
        #expect(rows[2].allowed.isEmpty)
        #expect(rows[3].isRemovable)
        #expect(!rows[0].isRemovable)
    }

    @Test func listFolderContentsOnlyForFolders() {
        let file = Self.state(mode: 0o755).rows[0]
        let folder = Self.state(mode: 0o755, isDirectory: true).rows[0]
        #expect(!file.allowed.contains(.listFolderContents))
        #expect(folder.allowed.contains(.listFolderContents))
        #expect(WindowsPermission.rows(isDirectory: false).count == 6)
        #expect(WindowsPermission.rows(isDirectory: true).count == 7)
    }

    @Test func everyPOSIXModeMapsConsistently() {
        for mode in stride(from: UInt16(0), through: 0o777, by: 1) {
            let rows = Self.state(mode: mode, isDirectory: true).rows
            for (index, row) in rows.prefix(3).enumerated() {
                let bits = (mode >> UInt16(6 - index * 3)) & 0o7
                #expect(row.privilege == FinderPrivilege(bits: bits))
                #expect(row.allowed.contains(.read) == (bits & 4 != 0))
                #expect(row.allowed.contains(.write) == (bits & 2 != 0))
                #expect(row.allowed.contains(.readAndExecute) == (bits & 5 == 5))
            }
        }
    }

    // MARK: The lock (A11Y-G060)

    /// The lock has its image, its name and its tooltip from the start: the rows load
    /// asynchronously, and until then assistive apps saw an unnamed button.
    @Test func theLockIsNamedBeforeTheRowsLoad() async throws {
        let fixture = try await PropertiesFixture.make()
        fixture.dataSource.holdACL()
        defer { fixture.dataSource.releaseACL() }
        let url = fixture.file("Documents/report.txt")
        try await inLanguage("en") {
            let controller = try await fixture.open([url], tab: .security)
            let tab = try #require(controller.tab(.security) as? SecurityTab)
            let window = try #require(controller.window)
            await fixture.base.settle()
            #expect(tab.state == nil, "the rows are still loading")
            #expect(tab.lockButton.image != nil)
            #expect(tab.lockButton.accessibilityLabel() == "Unlock to make changes")
            #expect(tab.lockButton.toolTip == "Unlock to make changes")
            DialogAccessibilityAudit.prepare(window)
            let unnamed = DialogAccessibilityAudit.unnamedControls(in: window)
            #expect(unnamed.isEmpty, "\(unnamed)")
            fixture.dataSource.releaseACL()
            await tab.pendingLoad?.value
            #expect(tab.state != nil, "the rows arrived")
            #expect(tab.lockButton.accessibilityLabel() == "Unlock to make changes")
            controller.cancel()
        }
        try await inLanguage("de") {
            let controller = try await fixture.open([fixture.file("Documents/notes.txt")], tab: .security)
            let tab = try #require(controller.tab(.security) as? SecurityTab)
            #expect(tab.lockButton.accessibilityLabel() == "Entsperren, um Änderungen vorzunehmen")
            controller.cancel()
        }
    }

    // MARK: Edits (PANE-121)

    @Test func privilegeEditsBecomePermissionChanges() {
        var state = Self.state()
        let group = state.rows[1]
        state.setPrivilege(.readWrite, for: group)
        #expect(state.changes == [.privilege(.group, .readWrite)])
        #expect(state.rows[1].privilege == .readWrite)
        state.setPrivilege(.readOnly, for: state.rows[1])
        #expect(state.changes.isEmpty)
        #expect(!state.hasChanges)
    }

    @Test func addingAUserWritesAReadOnlyEntryAndRemovingDropsIt() {
        var state = Self.state()
        state.add(Self.sam, name: "sam")
        #expect(state.rows.last?.name == "sam")
        #expect(state.rows.last?.privilege == .readOnly)
        #expect(state.changes == [.addEntry(ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read))])
        state.remove(state.rows[3])
        #expect(state.rows.count == 3)
        #expect(state.changes.isEmpty)
    }

    @Test func removingAnExistingEntryRemovesThePrincipal() {
        var state = Self.state(entries: [ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read)])
        state.remove(state.rows[3])
        #expect(state.changes == [.removeEntries(Self.sam)])
        state.revert()
        #expect(state.changes.isEmpty)
        #expect(state.rows.count == 4)
    }

    @Test func windowsDenyBoxesWriteDenyEntries() {
        var state = Self.state(entries: [ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read)])
        state.setPermission(.write, allowed: nil, denied: true, for: state.rows[3])
        let changes = state.changes
        #expect(changes.first == .removeEntries(Self.sam))
        #expect(changes.contains(.addEntry(ACLEntrySpec(kind: .deny, principal: Self.sam, rights: .write))))
        #expect(changes.contains(.addEntry(ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read))))
        #expect(state.rows[3].denied.contains(.write))
    }

    @Test func windowsAllowOnPOSIXRowsChangesTheBits() {
        var state = Self.state(mode: 0o640)
        state.setPermission(.write, allowed: true, denied: nil, for: state.rows[1])
        #expect(state.changes == [.privilege(.group, .readWrite)])
    }

    @Test func noAccessOnAnACLPrincipalDeniesReadAndWrite() {
        let rights = SecurityEditState.rights(for: .noAccess, isDirectory: false)
        #expect(rights.allow.isEmpty)
        #expect(rights.deny.contains(.readData))
        #expect(rights.deny.contains(.writeData))
        #expect(SecurityEditState.privilege(allow: rights.allow, deny: rights.deny) == .noAccess)
        #expect(SecurityEditState.rights(for: .modify, isDirectory: true).contains(.deleteChild))
        #expect(SecurityEditState.rights(for: .fullControl, isDirectory: false) == .fullControl)
    }

    // MARK: The tab

    private func securityTab(_ fixture: PropertiesFixture, url: URL) async throws -> (PropertiesWindowController, SecurityTab) {
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.security) as? SecurityTab)
        await tab.pendingLoad?.value
        return (controller, tab)
    }

    @Test func theFinderTableListsThePrincipalsAndTheLockEnablesEditing() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt")
        fixture.dataSource.setACL([ACLEntryInfo(entry: ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read), inheritedFrom: nil)], for: url)
        let (controller, tab) = try await securityTab(fixture, url: url)
        #expect(tab.principalTable.numberOfRows == 4)
        #expect(!tab.addButton.isEnabled)
        tab.lockButton.performClick(nil)
        #expect(tab.isEditing)
        #expect(tab.addButton.isEnabled)
        tab.principalTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        #expect(!tab.removeButton.isEnabled)
        tab.principalTable.selectRowIndexes(IndexSet(integer: 3), byExtendingSelection: false)
        #expect(tab.removeButton.isEnabled)
        tab.removeButton.performClick(nil)
        #expect(tab.principalTable.numberOfRows == 3)
        #expect(controller.model.changes.permissions == [.removeEntries(Self.sam)])
        #expect(await controller.apply() == .applied)
        guard case .setPermissions(_, .change(let changes, let recursive))? = fixture.intents.last else {
            Issue.record("permissions are written on Apply")
            return
        }
        #expect(changes == [.removeEntries(Self.sam)])
        #expect(!recursive)
    }

    @Test func addingThroughThePickerRecordsTheEntry() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt")
        let (controller, tab) = try await securityTab(fixture, url: url)
        tab.addPrincipal(PropertiesAccount(principal: Self.sam, name: "sam"))
        #expect(tab.principalTable.numberOfRows == 4)
        #expect(controller.model.changes.permissions == [.addEntry(ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read))])
    }

    @Test func windowsStyleShowsTheAllowDenyGrid() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Shared")
        let (_, tab) = try await securityTab(fixture, url: url)
        #expect(tab.permissionsGrid.isHidden)
        tab.windowsStyleBox.performClick(nil)
        #expect(!tab.permissionsGrid.isHidden)
        #expect(tab.permissionsGrid.numberOfRows == 1 + WindowsPermission.rows(isDirectory: true).count)
        #expect(!tab.editButton.isHidden)
        #expect(tab.lockButton.isHidden)
        let heading = withLanguage("en") { loc("properties.security.permissionsFor \("alex")") }
        #expect(heading == "Permissions for alex")
        #expect(withLanguage("de") { loc("properties.security.windowsStyle") } == "Berechtigungen im Windows-Stil")
    }

    @Test func unreadableItemsExplainTheAdvancedButton() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Documents/a.txt")
        let controller = try await fixture.open([url])
        _ = controller
        withLanguage("de") {
            #expect(loc("properties.security.unreadable")
                == "Du benötigst Leseberechtigungen, um die Eigenschaften dieses Objekts anzuzeigen. Klicke auf „Erweitert“, um fortzufahren.")
        }
    }

    // MARK: Advanced Security (PANE-123, PANE-124)

    @Test func advancedSecurityShowsPOSIXAndACLEntries() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.folder("Shared")
        let inherited = ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read, inheritance: [.inherited, .fileInherit, .directoryInherit])
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.security) as? SecurityTab)
        let parent = url.deletingLastPathComponent()
        let sheet = withLanguage("en") {
            AdvancedSecuritySheet(context: tab.context, url: url, state: Self.state(mode: 0o755, isDirectory: true, entries: [inherited]),
                                  infos: [ACLEntryInfo(entry: inherited, inheritedFrom: parent)], accounts: nil)
        }
        let rows = withLanguage("en") { sheet.displayRows }
        #expect(rows.count == 4)
        #expect(rows[0].principal == "alex (Owner, POSIX)")
        #expect(rows[3].principal == "sam")
        #expect(rows[3].inheritedFrom == parent.path(percentEncoded: false))
        #expect(rows[3].appliesTo == withLanguage("en") { ACLEntrySpec.AppliesTo.thisFolderSubfoldersAndFiles.localizedTitle })
        sheet.disableInheritance(convert: true)
        #expect(sheet.changes.first == .disableInheritance(convertToExplicit: true))
        guard case .accessControlList(let entries)? = sheet.changes.last else {
            Issue.record("the converted list is written")
            return
        }
        #expect(entries.allSatisfy { !$0.inheritance.contains(.inherited) })
        let second = AdvancedSecuritySheet(context: tab.context, url: url, state: Self.state(mode: 0o755, isDirectory: true, entries: [inherited]),
                                           infos: [], accounts: nil)
        second.disableInheritance(convert: false)
        #expect(second.changes.first == .disableInheritance(convertToExplicit: false))
        guard case .accessControlList(let removed)? = second.changes.last else {
            Issue.record("the remaining list is written")
            return
        }
        #expect(removed.isEmpty)
    }

    @Test func entryEditorMapsTheFourteenRightsAndAppliesTo() {
        let entry = ACLEntrySpec(kind: .allow, principal: Self.sam, rights: .read, inheritance: [.fileInherit, .directoryInherit])
        let editor = withLanguage("de") { ACLEntryEditorSheet(entry: entry, principalName: "sam", isDirectory: true) }
        #expect(editor.rightBoxes.count == 14)
        #expect(withLanguage("de") { ACLEntrySpec.Rights.Advanced.fullControl.localizedTitle } == "Vollzugriff")
        guard let full = editor.rightBoxes.first(where: { $0.0 == .fullControl })?.1 else {
            Issue.record("Full control is listed")
            return
        }
        full.performClick(nil)
        #expect(editor.editedEntry.rights == .fullControl)
        for choice in ACLEntrySpec.AppliesTo.allCases {
            editor.appliesToPopUp.selectItem(at: ACLEntrySpec.AppliesTo.allCases.firstIndex(of: choice) ?? 0)
            #expect(ACLEntrySpec.AppliesTo(inheritance: editor.editedEntry.inheritance) == choice)
        }
        editor.typePopUp.selectItem(at: 1)
        #expect(editor.editedEntry.kind == .deny)
    }

    @Test func effectiveAccessNamesTheLimits() {
        let denied = EffectiveAccess(canRead: true, canWrite: false, canExecute: false, canDelete: false)
        let locked = FakePropertiesDataSource.attributes(path: "/tmp/x", flags: UInt32(UF_IMMUTABLE))
        let deny = ACLEntrySpec(kind: .deny, principal: Self.sam, rights: .write)
        let rows = withLanguage("en") {
            EffectiveAccessRows.rows(access: denied, attributes: FakePropertiesDataSource.attributes(path: "/tmp/x"), entries: [deny], principal: Self.sam,
                                     isReadOnlyVolume: false)
        }
        #expect(rows[1].limit == .acl)
        let lockedRows = EffectiveAccessRows.rows(access: denied, attributes: locked, entries: [], principal: Self.sam, isReadOnlyVolume: false)
        #expect(lockedRows[3].limit == .locked)
        let readOnly = EffectiveAccessRows.rows(access: denied, attributes: nil, entries: [], principal: nil, isReadOnlyVolume: true)
        #expect(readOnly[1].limit == .readOnlyVolume)
        #expect(withLanguage("en") { EffectiveAccessLimit.systemIntegrityProtection.title } == "System Integrity Protection")
    }
}
