import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// Permissions (DEV-157, DEV-158, DEV-159, DEV-160, PANE-120, PANE-121, PANE-123): POSIX bits and
/// Finder privileges, ACL entries (add, remove, inheritance, Applies to), Apply to Enclosed
/// Items, group changes, undo, Effective Access and the entry editor vocabulary.
@Suite(.timeLimit(.minutes(3)))
struct PermissionsJobTests {
    static let me = PermissionPrincipal(kind: .user, id: getuid())

    func run(_ targets: [URL], _ operation: PermissionsJob.Operation, context: WriterTestContext = WriterTestContext(),
             privileged: (any PrivilegedExecuting)? = nil) async throws -> OperationOutcome {
        try await PermissionsJob(targets: targets, operation: operation, privileged: privileged).run(in: context)
    }

    func mode(_ url: URL) throws -> UInt16 { UInt16(try WriterPOSIX.linkStatus(url).st_mode & 0o7777) }

    /// Runs the undo of an outcome as the engine's UndoExecutor would.
    func undo(_ outcome: OperationOutcome) async throws {
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step else { continue }
            let job = try #require(WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path),
                                                             dependencies: .init(passwords: ArchivePasswordStore())))
            _ = try await job.run(in: WriterTestContext())
        }
    }

    // MARK: POSIX bits and Finder privileges

    @Test func everyoneReadOnlySetsOtherReadAndIsUndoable() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("report.txt", contents: "r")
        try directory.setPermissions("report.txt", 0o640)
        let outcome = try await run([file], .change([.privilege(.everyone, .readOnly)], recursive: false))
        #expect(try mode(file) == 0o644)
        #expect(outcome.undo?.kind == .setPermissions)
        #expect(outcome.affectedItems == [file])
        try await undo(outcome)
        #expect(try mode(file) == 0o640)
    }

    @Test func privilegesMapToBitsForFilesAndFolders() {
        #expect(FinderPrivilege(bits: 0o7) == .readWrite)
        #expect(FinderPrivilege(bits: 0o5) == .readOnly)
        #expect(FinderPrivilege(bits: 0o3) == .writeOnly)
        #expect(FinderPrivilege(bits: 0o0) == .noAccess)
        #expect(FinderPrivilege.readOnly.bits(isDirectory: true, currentBits: 0) == 0o5)
        #expect(FinderPrivilege.writeOnly.bits(isDirectory: true, currentBits: 0) == 0o3)
        #expect(FinderPrivilege.noAccess.bits(isDirectory: true, currentBits: 0o7) == 0)
        #expect(FinderPrivilege.readWrite.bits(isDirectory: false, currentBits: 0o1) == 0o7)
        #expect(FinderPrivilege.readWrite.bits(isDirectory: false, currentBits: 0o4) == 0o6)
        #expect(LocalizationOverride.withLanguage("en") { FinderPrivilege.allCases.map(\.localizedTitle) }
            == ["Read & Write", "Read only", "Write only (Drop Box)", "No Access"])
        #expect(LocalizationOverride.withLanguage("de") { FinderPrivilege.allCases.map(\.localizedTitle) }
            == ["Lesen & Schreiben", "Nur lesen", "Nur schreiben (Briefkasten)", "Keine Rechte"])
    }

    @Test func folderPrivilegesKeepTheSearchBit() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Shared")
        try directory.setPermissions("Shared", 0o700)
        _ = try await run([folder], .change([.privilege(.group, .readOnly), .privilege(.everyone, .writeOnly)], recursive: false))
        #expect(try mode(folder) == 0o753)
    }

    @Test func recursiveChangesReachEveryItem() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["Tree/a.txt": "a", "Tree/sub/b.txt": "b"])
        let folder = directory.url("Tree")
        for path in ["Tree/a.txt", "Tree/sub/b.txt"] { try directory.setPermissions(path, 0o600) }
        let outcome = try await run([folder], .change([.privilege(.group, .readOnly)], recursive: true))
        #expect(outcome.affectedItems.count == 4)
        #expect(try mode(directory.url("Tree/a.txt")) & 0o070 == 0o040)
        #expect(try mode(directory.url("Tree/sub/b.txt")) & 0o070 == 0o040)
        #expect(try mode(directory.url("Tree/sub")) & 0o070 == 0o050)
        #expect(outcome.undo?.items.count == 4)
    }

    @Test func aGroupOfTheUserNeedsNoAdministrator() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("group.txt", contents: "g")
        let current = try WriterPOSIX.linkStatus(file).st_gid
        var groups = [gid_t](repeating: 0, count: 64)
        let count = getgroups(Int32(groups.count), &groups)
        let candidates = groups.prefix(Int(max(count, 0))).filter { $0 != current }
        guard let other = candidates.first(where: { lchown(file.path, UInt32.max, $0) == 0 }) else { return }
        _ = lchown(file.path, UInt32.max, current)
        let executor = RecordingPrivilegedExecutor()
        let context = WriterTestContext()
        let outcome = try await run([file], .change([.group(gid: other)], recursive: false), context: context, privileged: executor)
        #expect(try WriterPOSIX.linkStatus(file).st_gid == other)
        #expect(context.administratorRequests.isEmpty)
        #expect(executor.requests.isEmpty)
        try await undo(outcome)
        #expect(try WriterPOSIX.linkStatus(file).st_gid == current)
    }

    @Test func ownerAndModeChangesCombine() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("both.txt", contents: "b")
        try directory.setPermissions("both.txt", 0o600)
        let executor = RecordingPrivilegedExecutor()
        let context = WriterTestContext()
        let outcome = try await run([file], .change([.owner(uid: 0), .mode(0o640)], recursive: false), context: context, privileged: executor)
        #expect(executor.requests.flatMap(\.commands).map(\.executable) == ["/usr/sbin/chown"])
        #expect(try mode(file) == 0o640)
        #expect(outcome.affectedItems == [file])
        #expect(context.reports.last?.phase == .finished)
        #expect(context.reports.filter { $0.phase == .finished }.count == 1)
    }

    // MARK: ACL entries (PANE-121)

    @Test func addingAUserWritesAnEntryThatLsShows() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("acl.txt", contents: "a")
        let entry = ACLEntrySpec(kind: .allow, principal: Self.me, rights: .read)
        let outcome = try await run([file], .change([.addEntry(entry)], recursive: false))
        #expect(try AccessControlList.entries(of: file) == [entry])
        let name = try #require(Self.me.name)
        let listing = try runTool("/bin/ls", ["-le", file.path]).output
        #expect(listing.contains("user:\(name) allow read,readattr,readextattr,readsecurity"))
        // Adding the same principal again replaces its entry; − removes it.
        let write = ACLEntrySpec(kind: .allow, principal: Self.me, rights: .write)
        _ = try await run([file], .change([.addEntry(write)], recursive: false))
        #expect(try AccessControlList.entries(of: file) == [write])
        _ = try await run([file], .change([.removeEntries(Self.me)], recursive: false))
        #expect(try AccessControlList.entries(of: file).isEmpty)
        try await undo(outcome)
        #expect(try AccessControlList.entries(of: file).isEmpty)
    }

    @Test func denyEntriesComeFirst() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("order.txt", contents: "o")
        let allow = ACLEntrySpec(kind: .allow, principal: .everyone, rights: .read)
        let deny = ACLEntrySpec(kind: .deny, principal: .everyone, rights: [.writeExtendedAttributes])
        _ = try await run([file], .change([.addEntry(allow), .addEntry(deny)], recursive: false))
        #expect(try AccessControlList.entries(of: file).map(\.kind) == [.deny, .allow])
        _ = try await run([file], .change([.accessControlList([])], recursive: false))
        #expect(try AccessControlList.entries(of: file).isEmpty)
    }

    @Test func aclUndoValuesRoundTrip() {
        let entry = ACLEntrySpec(kind: .deny, principal: PermissionPrincipal(kind: .group, id: 20), rights: [.delete, .writeSecurity],
                                 inheritance: [.fileInherit, .inherited])
        #expect(PermissionsJob.entry(from: PermissionsJob.settingValue(of: entry)) == entry)
        #expect(PermissionsJob.entry(from: .string("garbage")) == nil)
        let job = PermissionsJob(restoring: [PermissionsJob.modeUndoKey: .int(0o644), PermissionsJob.aclUndoKey: .array([PermissionsJob.settingValue(of: entry)])],
                                 at: URL(fileURLWithPath: "/tmp/x"))
        guard case .change(let changes, recursive: false)? = job?.operation else { Issue.record("no job"); return }
        #expect(changes == [.mode(0o644), .accessControlList([entry])])
        #expect(PermissionsJob(restoring: [:], at: URL(fileURLWithPath: "/tmp/x")) == nil)
    }

    @Test func chmodTextNamesThePrincipalRightsAndInheritance() throws {
        let entry = ACLEntrySpec(kind: .allow, principal: Self.me, rights: [.readData, .execute], inheritance: [.fileInherit, .directoryInherit])
        let name = try #require(Self.me.name)
        #expect(entry.chmodText == "user:\(name) allow read,execute,file_inherit,directory_inherit")
        #expect(ACLEntrySpec(kind: .deny, principal: .everyone, rights: [.delete]).chmodText == "group:everyone deny delete")
        #expect(ACLEntrySpec(principal: PermissionPrincipal(kind: .user, id: 4_000_000_000), rights: .read).chmodText == nil)
        #expect(ACLEntrySpec(principal: .everyone, rights: []).chmodText == nil)
        #expect(PermissionPrincipal(userName: name) == Self.me)
        #expect(PermissionPrincipal(groupName: "everyone") == .everyone)
        #expect(PermissionPrincipal(userName: "no-such-user-macexplorer") == nil)
    }

    @Test func privilegedCommandsRewriteTheWholeList() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("p.txt", contents: "p")
        try directory.setPermissions("p.txt", 0o600)
        let entry = ACLEntrySpec(principal: .everyone, rights: .read)
        let commands = try PermissionsJob.privilegedCommands(for: [.privilege(.everyone, .readOnly), .accessControlList([entry])], item: file)
        #expect(commands.map(\.description) == [
            "/bin/chmod -h 604 \(file.path)", "/bin/chmod -h -N \(file.path)", "/bin/chmod -h +a group:everyone allow read,readattr,readextattr,readsecurity \(file.path)",
        ])
        let owner = try PermissionsJob.privilegedCommands(for: [.owner(uid: 0), .group(gid: 0)], item: file)
        #expect(owner.map(\.description) == ["/usr/sbin/chown -h -- root \(file.path)", "/usr/bin/chgrp -h -- wheel \(file.path)"])
    }

    // MARK: Apply to Enclosed Items (DEV-158)

    @Test func applyToEnclosedItemsReachesAHundredChildrenWithProgress() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Project")
        var tree: [String: String] = [:]
        for index in 0..<95 { tree["Project/file\(index).txt"] = "\(index)" }
        for index in 0..<5 { tree["Project/sub\(index)/inner.txt"] = "\(index)" }
        try directory.createTree(tree)
        let script = try directory.createFile("Project/run.sh", contents: "#!/bin/sh")
        try directory.setPermissions("Project/run.sh", 0o700)
        try directory.setPermissions("Project", 0o750)
        let entry = ACLEntrySpec(principal: .everyone, rights: .read)
        try AccessControlList.set([entry], on: folder)
        let context = WriterTestContext()
        let outcome = try await run([folder], .applyToEnclosedItems, context: context)
        #expect(outcome.affectedItems.count == 106)
        #expect(outcome.undo?.items.count == 106)
        #expect(context.reports.contains { $0.totalItems == 106 })
        #expect(context.reports.last?.completedItems == 106)
        #expect(try mode(directory.url("Project/file7.txt")) == 0o640)
        #expect(try mode(directory.url("Project/sub2")) == 0o750)
        // Files keep their own execute bits (owner-only x stays owner-only).
        #expect(try mode(script) == 0o740)
        #expect(try AccessControlList.entries(of: directory.url("Project/sub3/inner.txt")) == [entry])
        #expect(LocalizationOverride.withLanguage("en") { PermissionsJob.applyToEnclosedItemsTitle } == "Apply to Enclosed Items…")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.applyToEnclosedItemsTitle } == "Auf alle Unterobjekte anwenden\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.applyToEnclosedItemsConfirmation(for: folder) }
            == "Möchtest du die Berechtigungen von „Project“ wirklich auf alle enthaltenen Objekte anwenden?")
        try await undo(outcome)
        #expect(try mode(directory.url("Project/file7.txt")) == 0o644)
        #expect(try AccessControlList.entries(of: directory.url("Project/file7.txt")).isEmpty)
    }

    @Test func cancellingKeepsTheCompletedPartUndoable() async throws {
        let directory = try TemporaryDirectory()
        let files = try (0..<5).map { try directory.createFile("c\($0).txt", contents: "c") }
        for index in 0..<5 { try directory.setPermissions("c\(index).txt", 0o600) }
        let context = WriterTestContext(cancelAfterCheckpoints: 2)
        let outcome = try await run(files, .change([.mode(0o644)], recursive: false), context: context)
        #expect(outcome.wasCancelled)
        #expect(outcome.affectedItems.count == 2)
        #expect(outcome.undo?.items.count == 2)
        #expect(try mode(files[4]) == 0o600)
        #expect(context.reports.last?.phase == .cancelled)
    }

    // MARK: Inheritance and Applies to (DEV-159, PANE-123)

    @Test func inheritedEntriesNameTheirFolderAndCanBeConvertedOrRemoved() async throws {
        let directory = try TemporaryDirectory()
        let parent = try directory.createFolder("Parent")
        let inheritable = ACLEntrySpec(principal: .everyone, rights: .read, inheritance: [.fileInherit, .directoryInherit])
        try AccessControlList.set([inheritable], on: parent)
        let child = try directory.createFile("Parent/child.txt", contents: "c")
        let nested = try directory.createFolder("Parent/Nested")
        let grandchild = try directory.createFile("Parent/Nested/deep.txt", contents: "d")
        let entries = try await AccessControlReader.entries(of: child)
        let inherited = try #require(entries.first)
        #expect(inherited.entry.inheritance.contains(.inherited))
        #expect(inherited.inheritedFrom?.standardizedFileURL == parent.standardizedFileURL)
        #expect(try await AccessControlReader.entries(of: grandchild).first?.inheritedFrom?.standardizedFileURL == parent.standardizedFileURL)
        #expect(try await AccessControlReader.entries(of: parent).first?.inheritedFrom == nil)
        // Convert: the entry stays, now explicit.
        _ = try await run([child], .change([.disableInheritance(convertToExplicit: true)], recursive: false))
        let converted = try AccessControlList.entries(of: child)
        #expect(converted.count == 1)
        #expect(converted.first.map { !$0.inheritance.contains(.inherited) } == true)
        // Remove: the inherited entry goes.
        _ = try await run([nested], .change([.disableInheritance(convertToExplicit: false)], recursive: false))
        #expect(try AccessControlList.entries(of: nested).isEmpty)
    }

    @Test func everyAppliesToChoiceRoundTripsThroughTheACL() async throws {
        let directory = try TemporaryDirectory()
        for choice in ACLEntrySpec.AppliesTo.allCases {
            let folder = try directory.createFolder("F-\(choice.rawValue)")
            var entry = ACLEntrySpec(principal: .everyone, rights: .read)
            entry.appliesTo = choice
            _ = try await run([folder], .change([.accessControlList([entry])], recursive: false))
            let read = try #require(try AccessControlList.entries(of: folder).first)
            #expect(read.appliesTo == choice, "\(choice)")
        }
        var limited = ACLEntrySpec(principal: .everyone, rights: .read, inheritance: [.fileInherit])
        limited.appliesOnlyWithinThisContainer = true
        #expect(limited.inheritance == [.fileInherit, .limitInherit])
        limited.appliesTo = .subfoldersOnly
        #expect(limited.inheritance == [.directoryInherit, .onlyInherit, .limitInherit])
        limited.appliesOnlyWithinThisContainer = false
        #expect(!limited.inheritance.contains(.limitInherit))
        #expect(ACLEntrySpec.AppliesTo(inheritance: [.onlyInherit]) == .thisFolderOnly)
    }

    @Test func appliesToTitlesAreWindowsWording() {
        #expect(LocalizationOverride.withLanguage("en") { ACLEntrySpec.AppliesTo.allCases.map(\.localizedTitle) } == [
            "This folder only", "This folder, subfolders and files", "This folder and subfolders", "This folder and files",
            "Subfolders and files only", "Subfolders only", "Files only",
        ])
        #expect(LocalizationOverride.withLanguage("de") { ACLEntrySpec.AppliesTo.allCases.map(\.localizedTitle) } == [
            "Nur diesen Ordner", "Diesen Ordner, Unterordner und Dateien", "Diesen Ordner und Unterordner", "Diesen Ordner und Dateien",
            "Nur Unterordner und Dateien", "Nur Unterordner", "Nur Dateien",
        ])
    }

    @Test func theFourteenRightsHaveWindowsTitles() {
        let rights = ACLEntrySpec.Rights.Advanced.allCases
        #expect(rights.count == 14)
        let german = LocalizationOverride.withLanguage("de") { rights.map(\.localizedTitle) }
        #expect(german.first == "Vollzugriff")
        #expect(german.last == "Besitz übernehmen")
        #expect(german.contains("Ordner durchsuchen / Datei ausführen"))
        let english = LocalizationOverride.withLanguage("en") { rights.map(\.localizedTitle) }
        #expect(english == [
            "Full control", "Traverse folder / execute file", "List folder / read data", "Read attributes", "Read extended attributes",
            "Create files / write data", "Create folders / append data", "Write attributes", "Write extended attributes",
            "Delete subfolders and files", "Delete", "Read permissions", "Change permissions", "Take ownership",
        ])
        // Every single right is one check box; Full control is all of them.
        let singles = rights.dropFirst().map(\.rights)
        #expect(singles.reduce(ACLEntrySpec.Rights()) { $0.union($1) } == .fullControl)
        #expect(ACLEntrySpec.Rights.Advanced.fullControl.isChecked(in: .fullControl))
        #expect(!ACLEntrySpec.Rights.Advanced.fullControl.isChecked(in: .read))
        #expect(ACLEntrySpec.Rights.Advanced.listRead.isChecked(in: .read))
    }

    @Test func accessSummariesFollowWindows() {
        #expect(AccessSummary(.fullControl) == .fullControl)
        #expect(AccessSummary(AccessSummary.modifyRights) == .modify)
        #expect(AccessSummary(ACLEntrySpec.Rights.read.union(.execute)) == .readAndExecute)
        #expect(AccessSummary(.read) == .read)
        #expect(AccessSummary(.write) == .write)
        #expect(AccessSummary([.delete]) == .special)
        #expect(ACLEntrySpec(principal: .everyone, rights: .read).accessSummary == .read)
        #expect(LocalizationOverride.withLanguage("de") { AccessSummary.allCases.map(\.localizedTitle) }
            == ["Vollzugriff", "Ändern", "Lesen, Ausführen", "Lesen", "Schreiben", "Spezial"])
    }

    // MARK: Get Access Permanently and texts (DEV-162, PANE-121)

    @Test func grantingAccessAddsAnInheritableReadEntry() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Locked Away")
        let job = PermissionsJob.grantAccessPermanently(to: folder, user: Self.me, privileged: RecordingPrivilegedExecutor())
        _ = try await job.run(in: WriterTestContext())
        let entry = try #require(try AccessControlList.entries(of: folder).first)
        #expect(entry.principal == Self.me)
        #expect(entry.rights.isSuperset(of: [.readData, .execute]))
        #expect(entry.appliesTo == .thisFolderSubfoldersAndFiles)
        #expect(LocalizationOverride.withLanguage("en") { PermissionsJob.grantAccessWarning(for: folder) } == "This changes the permissions of “Locked Away”.")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.grantAccessWarning(for: folder) } == "Dadurch werden die Berechtigungen von „Locked Away“ geändert.")
    }

    @Test func messagesNameTheItem() {
        let item = URL(fileURLWithPath: "/tmp/Budget.xlsx")
        #expect(LocalizationOverride.withLanguage("en") { PermissionsJob.saveFailedMessage(for: item) }
            == "Unable to save permission changes on “Budget.xlsx”. Access is denied.")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.saveFailedMessage(for: item) }
            == "Die Berechtigungsänderungen für „Budget.xlsx“ konnten nicht gespeichert werden. Zugriff verweigert.")
        #expect(LocalizationOverride.withLanguage("en") { PermissionsJob.takeOwnershipTitle } == "Take Ownership…")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.takeOwnershipTitle } == "Besitz übernehmen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("de") { PermissionsJob.replaceOwnerOnSubitemsTitle } == "Besitzer von Unterordnern und Objekten ersetzen")
    }

    // MARK: Effective Access (DEV-159)

    @Test func effectiveAccessOfTheCurrentUserMatchesAccess() throws {
        let directory = try TemporaryDirectory()
        for (name, permissions) in [("rw.txt", 0o600), ("r.txt", 0o400), ("x.sh", 0o700), ("none.txt", 0o000)] {
            let file = try directory.createFile(name, contents: "x")
            try directory.setPermissions(name, permissions)
            let result = EffectiveAccess.currentUser(file)
            #expect(result.canRead == (access(file.path, R_OK) == 0), "\(name)")
            #expect(result.canWrite == (access(file.path, W_OK) == 0), "\(name)")
            #expect(result.canExecute == (access(file.path, X_OK) == 0), "\(name)")
            #expect(result.canDelete, "\(name) in a writable folder")
            let computed = try EffectiveAccess.evaluate(file, uid: getuid(), groups: Set([getgid()]))
            #expect(computed.canRead == result.canRead && computed.canWrite == result.canWrite && computed.canExecute == result.canExecute, "\(name)")
            try directory.setPermissions(name, 0o600)
        }
    }

    @Test func effectiveAccessRulesForOtherUsers() {
        func evaluate(mode: UInt16 = 0o640, acl: [ACLEntrySpec] = [], parentMode: UInt16 = 0o755, parentACL: [ACLEntrySpec] = [],
                      uid: UInt32 = 600, groups: Set<UInt32> = [20]) -> EffectiveAccess {
            EffectiveAccess.evaluate(mode: mode, owner: 501, group: 20, acl: acl, parentMode: parentMode, parentOwner: 501, parentGroup: 20,
                                     parentACL: parentACL, uid: uid, groups: groups)
        }
        // Owner, group and everyone classes.
        let owner = evaluate(uid: 501)
        #expect(owner.canRead && owner.canWrite && !owner.canExecute && owner.canDelete)
        let member = evaluate()
        #expect(member.canRead && !member.canWrite && !member.canDelete)
        let stranger = evaluate(groups: [])
        #expect(!stranger.canRead && !stranger.canWrite)
        // An allow entry grants, a deny entry wins.
        let user = PermissionPrincipal(kind: .user, id: 600)
        #expect(evaluate(acl: [ACLEntrySpec(principal: user, rights: .write)], groups: []).canWrite)
        #expect(!evaluate(acl: [ACLEntrySpec(principal: user, rights: .read), ACLEntrySpec(kind: .deny, principal: .everyone, rights: .read)]).canRead)
        // Entries that only inherit do not apply to the folder itself.
        #expect(!evaluate(acl: [ACLEntrySpec(principal: user, rights: .write, inheritance: [.fileInherit, .onlyInherit])], groups: []).canWrite)
        // Delete: the parent folder decides unless the item's ACL does.
        #expect(evaluate(parentMode: 0o775).canDelete)
        #expect(!evaluate(acl: [ACLEntrySpec(kind: .deny, principal: user, rights: [.delete])], parentMode: 0o775).canDelete)
        #expect(evaluate(acl: [ACLEntrySpec(principal: user, rights: [.delete])], groups: []).canDelete)
        #expect(evaluate(parentACL: [ACLEntrySpec(principal: .everyone, rights: [.deleteChild])], groups: []).canDelete)
        // The sticky bit limits deleting to one's own items.
        #expect(!evaluate(parentMode: 0o1777).canDelete)
        #expect(evaluate(parentMode: 0o1777, uid: 501).canDelete)
        // Root may do everything.
        let root = evaluate(mode: 0, parentMode: 0, uid: 0, groups: [])
        #expect(root.canRead && root.canWrite && root.canExecute && root.canDelete)
    }
}
