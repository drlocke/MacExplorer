import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// The administrator path (D-55, OPS-066, DEV-161, DEV-204, PANE-122): the allow-list of vetted
/// commands, argument validation, shell and AppleScript quoting (end to end in current-user
/// mode), the confirmation gate, error mapping, `ls -b` parsing, SIP detection and the jobs'
/// use of the executor through `performAsAdministrator` (with a recording fake).
@Suite(.timeLimit(.minutes(3)))
struct PrivilegedExecutorTests {
    static let hostileNames = [
        "it's.txt", #"dollar $HOME.txt"#, "back`id`tick.txt", #"back\slash.txt"#, "line\nbreak.txt", #"quote".txt"#, "semi;colon && echo x.txt",
        "Grüße – ✓.txt", " leading space.txt", "-dash.txt",
    ]

    // MARK: Quoting

    @Test func shellQuotingSurvivesEveryCharacter() {
        #expect(AppleScriptSource.shellQuoted("plain") == "'plain'")
        #expect(AppleScriptSource.shellQuoted("it's") == #"'it'\''s'"#)
        #expect(AppleScriptSource.shellQuoted("$HOME `id` \\ \"") == #"'$HOME `id` \ "'"#)
        #expect(AppleScriptSource.shellQuoted("") == "''")
    }

    @Test func appleScriptLiteralsEscapeQuotesBackslashesAndBreaks() {
        #expect(AppleScriptSource.appleScriptLiteral(#"a"b\c"#) == #""a\"b\\c""#)
        #expect(AppleScriptSource.appleScriptLiteral("x\ny\rz\tw") == #""x\ny\rz\tw""#)
        #expect(AppleScriptSource.appleScriptLiteral("Grüße") == "\"Grüße\"")
    }

    @Test func theScriptRunsTheCommandsInOrderWithThePrompt() {
        let file = URL(fileURLWithPath: "/tmp/a b")
        let request = PrivilegedRequest(commands: [
            PrivilegedCommand(.setFlags(file, flags: ["nouchg"], recursive: false)),
            PrivilegedCommand(.changeMode(file, mode: 0o644, recursive: false)),
        ], reason: "MacExplorer wants to change “a b”.")
        let script = AppleScriptSource.script(for: request, withAdministratorPrivileges: true)
        #expect(script == #"do shell script "'/usr/bin/chflags' '-h' 'nouchg' '/tmp/a b' && '/bin/chmod' '-h' '644' '/tmp/a b'" with prompt "MacExplorer wants to change “a b”." with administrator privileges without altering line endings"#)
        let unprivileged = AppleScriptSource.script(for: request, withAdministratorPrivileges: false)
        #expect(!unprivileged.contains("administrator"))
        #expect(!unprivileged.contains("with prompt"))
    }

    /// Runs the real `NSAppleScript` path without elevation: hostile file names reach the tool as
    /// one argument each and never execute anything.
    @Test func hostileNamesAreSingleArgumentsEndToEnd() async throws {
        let directory = try TemporaryDirectory()
        let executor = AppleScriptPrivilegedExecutor(confirmation: AlwaysConfirming(), mode: .currentUser)
        for name in Self.hostileNames {
            let file = try directory.createFile(name, contents: "x")
            try directory.setPermissions(name, 0o644)
            _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.changeMode(file, mode: 0o600, recursive: false)), reason: "test"))
            #expect(try WriterPOSIX.linkStatus(file).st_mode & 0o777 == 0o600, "\(name)")
        }
        // Nothing but the created files exists: no injected command ran.
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: directory.url.path)) == Set(Self.hostileNames))
    }

    @Test func flagBitsAreSetExactly() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("flags.txt", contents: "x")
        let executor = AppleScriptPrivilegedExecutor(confirmation: AlwaysConfirming(), mode: .currentUser)
        _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.setFlagBits(file, flags: UInt32(UF_HIDDEN | UF_NODUMP))), reason: "test"))
        #expect(try WriterPOSIX.flags(file) & UInt32(UF_SETTABLE) == UInt32(UF_HIDDEN | UF_NODUMP))
        _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.setFlagBits(file, flags: 0)), reason: "test"))
        #expect(try WriterPOSIX.flags(file) & UInt32(UF_SETTABLE) == 0)
    }

    @Test func listingAFolderReturnsTheExactNames() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Listed")
        for name in Self.hostileNames { _ = try directory.createFile("Listed/\(name)", contents: "x") }
        _ = try directory.createFolder("Listed/Sub folder")
        _ = try directory.createFile("Listed/.hidden", contents: "x")
        let executor = AppleScriptPrivilegedExecutor(confirmation: AlwaysConfirming(), mode: .currentUser)
        let entries = try await executor.listDirectory(folder, reason: "test")
        let expected = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        #expect(Set(entries.map(\.name)) == expected)
        #expect(entries.first { $0.name == "Sub folder" }?.isDirectory == true)
        #expect(entries.first { $0.name == "it's.txt" }?.isDirectory == false)
    }

    @Test func lsEscapesAreDecoded() {
        let output = "plain\nsub dir/\nline\\nbreak\nback\\\\slash\nGr\\303\\274\\303\\237e\nq\\\"uote\n.\n..\n"
        let entries = PrivilegedDirectoryEntry.parse(lsOutput: output)
        #expect(entries.map(\.name) == ["plain", "sub dir", "line\nbreak", "back\\slash", "Grüße", "q\"uote"])
        #expect(entries.map(\.isDirectory) == [false, true, false, false, false, false])
    }

    // MARK: Confirmation gate

    @Test func nothingRunsWithoutConfirmation() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("guarded.txt", contents: "x")
        try directory.setPermissions("guarded.txt", 0o644)
        let executor = AppleScriptPrivilegedExecutor(confirmation: NeverConfirming(), mode: .currentUser)
        await #expect(throws: ExplorerError.self) {
            _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.changeMode(file, mode: 0o600, recursive: false)), reason: "test"))
        }
        do {
            _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.changeMode(file, mode: 0o600, recursive: false)), reason: "test"))
        } catch let error as ExplorerError {
            #expect(error.kind == .cancelled)
        }
        #expect(try WriterPOSIX.linkStatus(file).st_mode & 0o777 == 0o644)
        #expect(try await executor.execute(PrivilegedRequest(commands: [], reason: "nothing")) == "")
    }

    @Test func invalidCommandsAreRejectedBeforeAnythingRuns() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("valid.txt", contents: "x")
        try directory.setPermissions("valid.txt", 0o644)
        let executor = AppleScriptPrivilegedExecutor(confirmation: AlwaysConfirming(), mode: .currentUser)
        let request = PrivilegedRequest(commands: [
            PrivilegedCommand(.changeMode(file, mode: 0o600, recursive: false)),
            PrivilegedCommand(.delete(URL(fileURLWithPath: "/"))),
        ], reason: "test")
        await #expect(throws: ExplorerError.self) { _ = try await executor.execute(request) }
        // The valid first command did not run either.
        #expect(try WriterPOSIX.linkStatus(file).st_mode & 0o777 == 0o644)
    }

    // MARK: Allow-list and validation

    @Test func everyOperationUsesAnAbsoluteSystemTool() {
        let url = URL(fileURLWithPath: "/tmp/x")
        let operations: [PrivilegedCommand.Operation] = [
            .copy(source: url, destination: url), .move(source: url, destination: url), .delete(url), .rename(url, newName: "y"),
            .makeDirectory(url), .changeOwner(url, owner: "alex", group: "staff", recursive: true), .changeGroup(url, group: "staff", recursive: false),
            .changeMode(url, mode: 0o755, recursive: true), .addACLEntry(url, entry: "user:alex allow read"), .removeACL(url),
            .setFlags(url, flags: ["uchg"], recursive: false), .setFlagBits(url, flags: UInt32(UF_HIDDEN)),
            .removeExtendedAttribute(url, name: "com.apple.quarantine"), .listDirectory(url),
            .diskutil(.verifyVolume, arguments: ["disk4s1"]), .shareFolder(url, name: "Share"), .stopSharing(name: "Share"),
            .setIndexing(volume: url, enabled: false), .eraseIndex(volume: url),
        ]
        let tools = Set(operations.map { PrivilegedCommand($0).executable })
        #expect(tools == ["/bin/cp", "/bin/mv", "/bin/rm", "/bin/mkdir", "/usr/sbin/chown", "/usr/bin/chgrp", "/bin/chmod", "/usr/bin/chflags",
                          "/usr/bin/xattr", "/bin/ls", "/usr/sbin/diskutil", "/usr/sbin/sharing", "/usr/bin/mdutil"])
        for tool in tools { #expect(FileManager.default.isExecutableFile(atPath: tool), "\(tool)") }
        #expect(PrivilegedCommand(.listDirectory(url)).isReadOnly)
        #expect(PrivilegedCommand(.diskutil(.verifyDisk, arguments: [])).isReadOnly)
        #expect(!PrivilegedCommand(.delete(url)).isReadOnly)
    }

    @Test func argumentsPutOptionsBeforePaths() {
        let url = URL(fileURLWithPath: "/tmp/-odd name")
        #expect(PrivilegedCommand(.copy(source: url, destination: URL(fileURLWithPath: "/tmp/b"))).arguments == ["-pPRn", "--", "/tmp/-odd name", "/tmp/b"])
        #expect(PrivilegedCommand(.delete(url)).arguments == ["-Rf", "--", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.rename(url, newName: "new")).arguments == ["-n", "--", "/tmp/-odd name", "/tmp/new"])
        #expect(PrivilegedCommand(.changeOwner(url, owner: "alex", group: "staff", recursive: true)).arguments == ["-h", "-R", "--", "alex:staff", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.changeOwner(url, owner: "alex", group: nil, recursive: false)).arguments == ["-h", "--", "alex", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.changeMode(url, mode: 0o40755, recursive: false)).arguments == ["-h", "755", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.setFlags(url, flags: ["nouchg", "nohidden"], recursive: true)).arguments == ["-h", "-R", "nouchg,nohidden", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.setIndexing(volume: URL(fileURLWithPath: "/Volumes/USB"), enabled: false)).arguments == ["-i", "off", "/Volumes/USB"])
        #expect(PrivilegedCommand(.setFlagBits(url, flags: UInt32(UF_IMMUTABLE | UF_HIDDEN))).arguments == ["-h", "100002", "/tmp/-odd name"])
        #expect(PrivilegedCommand(.setFlagBits(url, flags: 0)).arguments == ["-h", "0", "/tmp/-odd name"])
    }

    @Test func validationRejectsDangerousTargets() {
        func rejects(_ operation: PrivilegedCommand.Operation) -> Bool {
            (try? PrivilegedCommand(operation).validate()) == nil
        }
        let valid = URL(fileURLWithPath: "/Users/Shared/Project")
        #expect(!rejects(.delete(valid)))
        #expect(rejects(.delete(URL(fileURLWithPath: "/"))))
        #expect(rejects(.delete(URL(fileURLWithPath: "/Applications"))))
        #expect(rejects(.delete(URL(fileURLWithPath: "/Users/"))))
        #expect(rejects(.move(source: URL(fileURLWithPath: "/System/Library/CoreServices"), destination: valid)))
        #expect(rejects(.changeMode(URL(fileURLWithPath: "/usr/bin/true"), mode: 0o777, recursive: false)))
        #expect(!rejects(.changeMode(URL(fileURLWithPath: "/usr/local/bin/tool"), mode: 0o755, recursive: false)))
        #expect(rejects(.delete(URL(string: "https://example.com/x")!)))
        #expect(rejects(.rename(valid, newName: "a\u{0}b")))
        #expect(rejects(.rename(valid, newName: "a/b")))
        #expect(rejects(.rename(valid, newName: "..")))
        #expect(rejects(.rename(valid, newName: "")))
        #expect(rejects(.changeOwner(valid, owner: "-R", group: nil, recursive: false)))
        #expect(rejects(.changeOwner(valid, owner: "alex:wheel", group: nil, recursive: false)))
        #expect(rejects(.changeGroup(valid, group: "", recursive: false)))
        #expect(rejects(.setFlags(valid, flags: ["arch"], recursive: false)))
        #expect(rejects(.setFlags(valid, flags: [], recursive: false)))
        #expect(!rejects(.setFlags(valid, flags: ["nouchg", "hidden"], recursive: false)))
        #expect(!rejects(.setFlagBits(valid, flags: UInt32(UF_IMMUTABLE | UF_HIDDEN | SF_IMMUTABLE))))
        #expect(rejects(.setFlagBits(valid, flags: UInt32(SF_RESTRICTED))))
        #expect(rejects(.setFlagBits(valid, flags: UInt32(UF_COMPRESSED))))
        #expect(rejects(.setFlagBits(URL(fileURLWithPath: "/System/Library"), flags: 0)))
        #expect(rejects(.addACLEntry(valid, entry: "-N")))
        #expect(rejects(.removeExtendedAttribute(valid, name: "")))
        #expect(!rejects(.listDirectory(URL(fileURLWithPath: "/System/Library"))))
        #expect(rejects(.diskutil(.eraseVolume, arguments: ["APFS", "x\u{0}", "disk9"])))
        #expect(rejects(.stopSharing(name: "-a")))
    }

    // MARK: Error mapping

    @Test func appleScriptErrorsMapToExplorerErrors() {
        func map(_ number: Int, _ message: String) -> ExplorerError {
            AppleScriptSource.error(from: [NSAppleScript.errorNumber: NSNumber(value: number), NSAppleScript.errorMessage: message] as NSDictionary)
        }
        #expect(map(-128, "User canceled.").kind == .cancelled)
        #expect(map(-60_005, "The administrator user name or password was incorrect.").kind == .accessDenied)
        #expect(map(-60_007, "").kind == .accessDenied)
        let denied = map(1, "chmod: /x: Operation not permitted")
        #expect(denied.kind == .accessDenied)
        #expect(denied.posixCode == EPERM)
        #expect(map(1, "rm: /x: Permission denied").posixCode == EACCES)
        #expect(map(1, "ls: /x: No such file or directory").kind == .notFound)
        #expect(map(1, "mv: /x: File exists").kind == .alreadyExists)
        #expect(map(1, "cp: /x not overwritten").kind == .alreadyExists)
        #expect(map(1, "mkdir: /x: Read-only file system").kind == .readOnlyVolume)
        #expect(map(1, "cp: /x: No space left on device").kind == .diskFull)
        #expect(map(2, "diskutil: something else").kind == .processFailed(exitStatus: 2))
    }

    @Test func aFailingCommandReportsTheToolsMessage() async throws {
        let executor = AppleScriptPrivilegedExecutor(confirmation: AlwaysConfirming(), mode: .currentUser)
        let missing = URL(fileURLWithPath: "/tmp/MacExplorerTests-\(UUID().uuidString)/missing.txt")
        do {
            _ = try await executor.execute(PrivilegedRequest(PrivilegedCommand(.changeMode(missing, mode: 0o600, recursive: false)), reason: "test"))
            Issue.record("expected an error")
        } catch let error as ExplorerError {
            #expect(error.kind == .notFound)
        }
    }

    // MARK: System Integrity Protection

    @Test func sipLocationsAreDetected() {
        #expect(SystemProtection.isProtectedPath("/System/Library/CoreServices/Finder.app"))
        #expect(SystemProtection.isProtectedPath("/usr/bin/tar"))
        #expect(SystemProtection.isProtectedPath("/bin"))
        #expect(SystemProtection.isProtectedPath("/sbin/mount"))
        #expect(!SystemProtection.isProtectedPath("/usr/local/bin/tool"))
        #expect(!SystemProtection.isProtectedPath("/usr/local"))
        #expect(!SystemProtection.isProtectedPath("/Users/alex/Documents"))
        #expect(!SystemProtection.isProtectedPath("/System/Volumes/Data/Users/alex"))
        #expect(SystemProtection.isProtectedPath("/System/Volumes/Data/System/Library"))
        #expect(!SystemProtection.isProtectedPath("/Systematic/file"))
        #expect(!SystemProtection.isProtectedPath("/usrlocal"))
        #expect(SystemProtection.isProtected(URL(fileURLWithPath: "/System/Library")))
    }

    @Test func protectedItemsNeverOfferTheAdministratorPath() {
        let item = URL(fileURLWithPath: "/System/Library/Fonts/Keyboard.ttf")
        let failure = WriterRecovery.makeFailure(ExplorerError(.accessDenied, url: item), item: item, canElevate: true)
        #expect(failure.error.kind == .protectedBySystem)
        #expect(!failure.canRetryAsAdministrator)
        #expect(!failure.isRetryable)
        let own = URL(fileURLWithPath: "/Users/Shared/file.txt")
        let ordinary = WriterRecovery.makeFailure(ExplorerError(.accessDenied, url: own), item: own, canElevate: true)
        #expect(ordinary.canRetryAsAdministrator)
        #expect(!WriterRecovery.makeFailure(ExplorerError(.accessDenied, url: own), item: own, canElevate: false).canRetryAsAdministrator)
        #expect(!WriterRecovery.makeFailure(ExplorerError(.diskFull, url: own), item: own, canElevate: true).canRetryAsAdministrator)
    }

    // MARK: Jobs on the administrator path (fake executor)

    @Test func aRefusedChangeRunsThroughTheAdministratorPathOnlyAfterTheChoice() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("foreign.txt", contents: "x")
        try directory.setLocked("foreign.txt")
        let executor = RecordingPrivilegedExecutor()
        // Skip: the executor is never used.
        let skipping = WriterTestContext(recovery: { _ in .skip })
        let skipped = try await PermissionsJob(targets: [file], operation: .change([.mode(0o600)], recursive: false), privileged: executor).run(in: skipping)
        #expect(skipped.skippedItems == [file])
        #expect(skipping.failures.first?.canRetryAsAdministrator == true)
        #expect(skipping.administratorRequests.isEmpty)
        #expect(executor.requests.isEmpty)
        // Continue as Administrator: the engine confirms, then the vetted command runs.
        let elevating = WriterTestContext(recovery: { $0.canRetryAsAdministrator ? .retryAsAdministrator : .skip })
        let outcome = try await LocalizationOverride.withLanguage("en") {
            try await PermissionsJob(targets: [file], operation: .change([.mode(0o600)], recursive: false), privileged: executor).run(in: elevating)
        }
        #expect(outcome.affectedItems == [file])
        #expect(outcome.undo == nil, "administrator changes are not undoable (OPS-111)")
        #expect(elevating.administratorRequests == ["MacExplorer wants to change the permissions of “foreign.txt”."])
        #expect(executor.requests.flatMap(\.commands).map(\.description) == ["/bin/chmod -h 600 \(file.path)"])
    }

    @Test func decliningTheAdministratorPromptSkipsTheItem() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("declined.txt", contents: "x")
        try directory.setLocked("declined.txt")
        let executor = RecordingPrivilegedExecutor()
        let context = WriterTestContext(recovery: { $0.canRetryAsAdministrator ? .retryAsAdministrator : .skip }, administratorAllowed: false)
        let outcome = try await PermissionsJob(targets: [file], operation: .change([.mode(0o600)], recursive: false), privileged: executor).run(in: context)
        #expect(outcome.skippedItems == [file])
        #expect(executor.requests.isEmpty)
    }

    @Test func ownerChangesAlwaysUseTheAdministratorPath() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Owned")
        _ = try directory.createSymlink("Owned/link", to: "/etc/hosts")
        let executor = RecordingPrivilegedExecutor()
        let context = WriterTestContext()
        let outcome = try await PermissionsJob(targets: [folder], operation: .takeOwnership(uid: 0, recursive: true), privileged: executor).run(in: context)
        #expect(outcome.affectedItems == [folder])
        #expect(outcome.undo == nil)
        #expect(context.administratorRequests.count == 1)
        let command = try #require(executor.requests.first?.commands.first)
        #expect(command.executable == "/usr/sbin/chown")
        // -h: symbolic links themselves change, not their targets (PANE-122).
        #expect(command.arguments == ["-h", "-R", "--", "root", folder.path])
        let withGroup = RecordingPrivilegedExecutor()
        _ = try await PermissionsJob(targets: [folder], operation: .change([.owner(uid: 0), .group(gid: 0)], recursive: false), privileged: withGroup)
            .run(in: WriterTestContext())
        #expect(withGroup.requests.first?.commands.first?.arguments == ["-h", "--", "root:wheel", folder.path])
    }

    @Test func ownerChangesWithoutAnExecutorFailAndDeclinedPromptsCancel() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("f.txt", contents: "x")
        let noExecutor = try await PermissionsJob(targets: [file], operation: .takeOwnership(uid: 0, recursive: false)).run(in: WriterTestContext())
        #expect(noExecutor.failures.first?.error.kind == .accessDenied)
        #expect(noExecutor.skippedItems == [file])
        let declined = WriterTestContext(administratorAllowed: false)
        let outcome = try await PermissionsJob(targets: [file], operation: .takeOwnership(uid: 0, recursive: false), privileged: RecordingPrivilegedExecutor())
            .run(in: declined)
        #expect(outcome.wasCancelled)
        let protected = try await PermissionsJob(targets: [URL(fileURLWithPath: "/System/Library")], operation: .takeOwnership(uid: 0, recursive: false),
                                                 privileged: RecordingPrivilegedExecutor()).run(in: WriterTestContext())
        #expect(protected.failures.first?.error.kind == .protectedBySystem)
    }

    @Test func changesWithoutVettedCommandsNeverOfferTheAdministratorPath() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("flags.txt", contents: "x")
        try directory.setLocked("flags.txt")
        // A locked item refuses the comment; the administrator path is not offered for it
        // (only flag and quarantine changes have vetted commands).
        let executor = RecordingPrivilegedExecutor()
        let context = WriterTestContext(recovery: { $0.canRetryAsAdministrator ? .retryAsAdministrator : .skip })
        let outcome = try await PropertyWriteJob(targets: [file], changes: [.finderComment("x")], privileged: executor).run(in: context)
        #expect(outcome.skippedItems == [file])
        #expect(context.failures.first?.canRetryAsAdministrator == false)
        #expect(executor.requests.isEmpty)
    }
}
