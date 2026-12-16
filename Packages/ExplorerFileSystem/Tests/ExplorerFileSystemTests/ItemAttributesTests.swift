import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// ItemAttributes: folder access classes (NAV-G020), protected system files (VIEW-110),
/// permissions and ACLs (DEV-157), quarantine (DEV-169), hard links (DEV-179), busy markers
/// (OPS-G013).
@Suite(.timeLimit(.minutes(3)))
struct ItemAttributesTests {
    // MARK: NAV-G020

    @Test(arguments: [
        (0o700, FolderAccessClass.normal), (0o500, .readOnly), (0o300, .writeOnly), (0o100, .traverseOnly), (0o000, .noAccess),
        (0o400, .listOnly), (0o600, .listOnly), (0o200, .noAccess),
    ])
    func folderModesClassify(mode: Int, expected: FolderAccessClass) throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("f")
        TestFiles.chmod(folder, mode_t(mode))
        defer { TestFiles.chmod(folder, 0o755) }
        #expect(try FolderAccessClass.classify(folderAtPath: folder.path) == expected)
        let attributes = try ItemAttributes.read(at: folder)
        #expect(attributes.folderAccess == expected)
    }

    @Test func classificationTable() {
        #expect(FolderAccessClass.classify(canRead: true, canWrite: true, canSearch: true) == .normal)
        #expect(FolderAccessClass.classify(canRead: true, canWrite: false, canSearch: true) == .readOnly)
        #expect(FolderAccessClass.classify(canRead: false, canWrite: true, canSearch: true) == .writeOnly)
        #expect(FolderAccessClass.classify(canRead: false, canWrite: false, canSearch: true) == .traverseOnly)
        #expect(FolderAccessClass.classify(canRead: true, canWrite: true, canSearch: false) == .listOnly)
        #expect(FolderAccessClass.classify(canRead: false, canWrite: true, canSearch: false) == .noAccess)
        #expect(FolderAccessClass.classify(userAccess: UInt32(R_OK | X_OK)) == .readOnly)
        #expect(FolderAccessClass.writeOnly.canCreateItems)
        #expect(!FolderAccessClass.writeOnly.canList)
        #expect(FolderAccessClass.traverseOnly.resolvesKnownChildren)
        #expect(!FolderAccessClass.listOnly.resolvesKnownChildren)
        #expect(FolderAccessClass.traverseOnly.showsRestrictionBadge)
        #expect(!FolderAccessClass.readOnly.showsRestrictionBadge)
        #expect(!FolderAccessClass.noAccess.allowsSpringLoading)
    }

    @Test func aclDenialClassifiesLikeTheMode() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("acl")
        let me = AccountNames.shared.userName(getuid())
        guard Fixtures.runAllowingFailure("/bin/chmod", ["+a", "user:\(me) deny list", folder.path]) else { return }
        defer { Fixtures.runAllowingFailure("/bin/chmod", ["-N", folder.path]) }
        #expect(try FolderAccessClass.classify(folderAtPath: folder.path) == .writeOnly)
        guard Fixtures.runAllowingFailure("/bin/chmod", ["+a", "user:\(me) deny add_file,add_subdirectory", folder.path]) else { return }
        #expect(try FolderAccessClass.classify(folderAtPath: folder.path) == .traverseOnly)
    }

    @Test func privacyDenialIsNotNoAccess() {
        // A simulated TCC denial (EPERM) is an error, not the no-access class.
        do {
            _ = try FolderAccessClass.classify(path: "/tmp/protected") { _, _ in EPERM }
            Issue.record("EPERM must throw")
        } catch {
            #expect(error.kind == .privacyDenied)
            #expect(error.posixCode == EPERM)
        }
        #expect((try? FolderAccessClass.classify(path: "/x") { _, mode in mode == X_OK ? 0 : EACCES }) == .traverseOnly)
        do {
            _ = try FolderAccessClass.classify(path: "/missing") { _, _ in ENOENT }
            Issue.record("ENOENT must throw")
        } catch {
            #expect(error.kind == .notFound)
        }
    }

    // MARK: DEV-162

    /// The owner check behind the "You don't currently have permission to access this folder"
    /// page: a 0700 folder of another user answers true, the user's own folders false, and a
    /// missing folder or an automount map root has no answer.
    @Test func foldersOfAnotherUserAreRecognizedByTheirOwner() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Their Home")
        TestFiles.chmod(folder, 0o700)
        defer { TestFiles.chmod(folder, 0o755) }
        let owner = try POSIX.stat(folder.path).st_uid
        #expect(FolderOwnership.isOwnedByAnotherUser(path: folder.path) == false, "the test's own folder")
        #expect(FolderOwnership.isOwnedByAnotherUser(path: folder.path, userID: owner) == false)
        // Seen from another account, the folder belongs to someone else.
        #expect(FolderOwnership.isOwnedByAnotherUser(path: folder.path, userID: owner &+ 1) == true)
        #expect(FolderOwnership.isOwnedByAnotherUser(path: directory.url("missing").path) == nil)
        // A symbolic link answers for its target.
        let link = try directory.createSymlink("Link", to: folder.path)
        #expect(FolderOwnership.isOwnedByAnotherUser(path: link.path, userID: owner &+ 1) == true)

        // The service runs it on the metadata lane and never touches an automount map root.
        let map = try directory.createFolder("home")
        let service = FileSystemService(scheduler: IOScheduler(labelPrefix: "test.ownership", automountMaps: AutomountMaps(mountPoints: [map.path])))
        #expect(await service.isOwnedByAnotherUser(folder) == false)
        #expect(await service.isOwnedByAnotherUser(folder, userID: owner &+ 1) == true)
        #expect(await service.isOwnedByAnotherUser(directory.url("missing")) == nil)
        #expect(await service.isOwnedByAnotherUser(map, userID: owner &+ 1) == nil)
        let scheduler = IOScheduler(labelPrefix: "test.ownership.static", automountMaps: .none)
        #expect(await FolderOwnership.isOwnedByAnotherUser(folder, userID: owner &+ 1, scheduler: scheduler) == true)
        #expect(await FolderOwnership.isOwnedByAnotherUser(map, userID: owner &+ 1, scheduler: scheduler) == true, "an ordinary folder outside maps")
    }

    // MARK: VIEW-110

    @Test func protectedItemsFromNamesPathsAndFlags() {
        for name in [".DS_Store", ".localized", ".fseventsd", ".Spotlight-V100", ".DocumentRevisions-V100", ".TemporaryItems", ".Trashes",
                     ".VolumeIcon.icns", "Icon\r", "._x", ".com.apple.timemachine.donotpresent"] {
            #expect(ProtectedItems.isProtected(name: name, path: "/Users/alex/" + name, bsdFlags: 0), "\(name)")
        }
        #expect(!ProtectedItems.isProtected(name: "._", path: "/Users/alex/._", bsdFlags: 0))
        #expect(!ProtectedItems.isProtected(name: ".zshrc", path: "/Users/alex/.zshrc", bsdFlags: 0))
        #expect(ProtectedItems.isProtected(name: "x", path: "/Users/alex/x", bsdFlags: UInt32(SF_RESTRICTED)))
        #expect(ProtectedItems.isOnSealedSystemVolume("/System/Library/Kernels"))
        #expect(ProtectedItems.isOnSealedSystemVolume("/usr/bin"))
        #expect(ProtectedItems.isOnSealedSystemVolume("/bin"))
        #expect(ProtectedItems.isOnSealedSystemVolume("/sbin/mount"))
        #expect(!ProtectedItems.isOnSealedSystemVolume("/usr/local/bin"))
        #expect(!ProtectedItems.isOnSealedSystemVolume("/System/Volumes/Data/Users"))
        #expect(!ProtectedItems.isOnSealedSystemVolume("/Users/alex"))
        #expect(!ProtectedItems.isOnSealedSystemVolume("/usrx"))
    }

    @Test func visibilityFollowsBothSettings() {
        func item(_ name: String, flags: ItemFlags = []) -> FileItem {
            FileItem(url: URL(filePath: "/tmp/" + name), kind: .file, flags: flags)
        }
        let dsStore = item(".DS_Store", flags: [.hidden, .system])
        let dotFile = item(".profile", flags: [.hidden])
        let restrictedVisible = item("Calculator.app", flags: [.system])
        let normal = item("a.txt")
        // Hidden items shown, protected hidden (default): protected stay invisible.
        #expect(!ProtectedItems.isVisible(dsStore, showHiddenItems: true, hideProtectedSystemFiles: true))
        #expect(ProtectedItems.isVisible(dotFile, showHiddenItems: true, hideProtectedSystemFiles: true))
        // Both settings: protected items appear.
        #expect(ProtectedItems.isVisible(dsStore, showHiddenItems: true, hideProtectedSystemFiles: false))
        // Hidden items not shown: neither appears, even with the protected option off.
        #expect(!ProtectedItems.isVisible(dsStore, showHiddenItems: false, hideProtectedSystemFiles: false))
        #expect(!ProtectedItems.isVisible(dotFile, showHiddenItems: false, hideProtectedSystemFiles: true))
        #expect(ProtectedItems.isVisible(restrictedVisible, showHiddenItems: false, hideProtectedSystemFiles: true))
        #expect(ProtectedItems.isVisible(normal, showHiddenItems: false, hideProtectedSystemFiles: true))
        #expect(!ProtectedItems.isVisible(item("Icon\r", flags: [.system]), showHiddenItems: true, hideProtectedSystemFiles: true))
    }

    @Test func listedMetadataFilesCarryTheSystemFlag() async throws {
        let directory = try TemporaryDirectory()
        try directory.createTree([".DS_Store": "", "._x": "", ".fseventsd/": "", "x": ""])
        let items = try await DirectoryLister().items(in: directory.url)
        #expect(items.filter { $0.flags.contains(.system) }.map(\.name).sorted() == [".DS_Store", "._x", ".fseventsd"])
        #expect(items.first { $0.name == "x" }?.flags.contains(.system) == false)
        let restricted = try await DirectoryLister().items(in: URL(filePath: "/System"))
        #expect(restricted.allSatisfy { $0.flags.contains(.system) || $0.name == "Volumes" || $0.name == "Library" })
    }

    // MARK: DEV-157

    @Test func securityPrincipalsFromModeAndACL() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("secured.txt")
        TestFiles.chmod(file, 0o640)
        guard Fixtures.runAllowingFailure("/bin/chmod", ["+a", "user:nobody allow read", file.path]) else { return }
        let attributes = try ItemAttributes.read(at: file)
        #expect(attributes.permissionString == "rw-r-----+")
        #expect(attributes.hasACL)
        let principals = attributes.principals
        #expect(principals.map(\.role) == [.owner, .group, .everyone, .accessControlEntry])
        #expect(principals.map(\.privilege) == [.readWrite, .readOnly, .noAccess, .readOnly])
        #expect(principals[0].name == AccountNames.shared.userName(getuid()))
        #expect(principals[3].name == "nobody")
        #expect(principals[0].allowed.contains(.fullControl))
        #expect(principals[1].allowed == [.read])
        #expect(principals[2].allowed.isEmpty)
        #expect(principals[3].allowed.contains(.read))
        #expect(LocalizationOverride.withLanguage("de") { attributes.principals[2].name } == "jeder")
        let entry = try #require(attributes.accessControlEntries.first)
        #expect(entry.isAllow)
        #expect(entry.permissions.contains(.readData))
        #expect(entry.principal == .user(id: UInt32(bitPattern: -2), name: "nobody"))
    }

    @Test func denyEntriesAndEveryoneGroup() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Drop")
        guard Fixtures.runAllowingFailure("/bin/chmod", ["+a", "group:everyone deny delete", folder.path]) else { return }
        let attributes = try ItemAttributes.read(at: folder)
        let row = try #require(attributes.principals.last)
        #expect(row.role == .accessControlEntry)
        #expect(LocalizationOverride.withLanguage("en") { attributes.principals.last?.name } == "everyone")
        #expect(!row.denied.isEmpty)
        #expect(attributes.accessControlEntries.first?.principal.isEveryone == true)
        #expect(WindowsPermission.rows(isDirectory: true).contains(.listFolderContents))
        #expect(!WindowsPermission.rows(isDirectory: false).contains(.listFolderContents))
    }

    @Test func permissionStrings() {
        #expect(PermissionString.string(mode: 0o644) == "rw-r--r--")
        #expect(PermissionString.string(mode: 0o755, hasACL: true) == "rwxr-xr-x+")
        #expect(PermissionString.string(mode: 0o4755) == "rwsr-xr-x")
        #expect(PermissionString.string(mode: 0o2644) == "rw-r-Sr--")
        #expect(PermissionString.string(mode: 0o1777) == "rwxrwxrwt")
        #expect(PermissionString.string(mode: 0o100640) == "rw-r-----")
        #expect(AccountNames().userName(4_000_000_123) == "4000000123")
        #expect(AccountNames().groupName(0) == "wheel")
    }

    @Test func windowsMatrixFromPermissions() {
        let full = WindowsPermission.granted(by: .all, isDirectory: false)
        #expect(full.contains(.fullControl))
        #expect(!full.contains(.specialPermissions))
        let read = WindowsPermission.granted(by: .windowsRead, isDirectory: false)
        #expect(read == [.read])
        let special = WindowsPermission.granted(by: [.readData, .changeOwner], isDirectory: false)
        #expect(special.contains(.specialPermissions))
        #expect(WindowsPermission.granted(read: true, write: true, execute: true, isOwner: false, isDirectory: true)
            == [.read, .write, .readAndExecute, .listFolderContents, .modify])
        #expect(LocalizationOverride.withLanguage("de") { WindowsPermission.fullControl.localizedName } == "Vollzugriff")
    }

    // MARK: DEV-169

    @Test func quarantineAndWhereFrom() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("download.zip")
        let stamp = 0x66F2_A1B0
        try TestFiles.setXattr(QuarantineInfo.attributeName, Data("0083;\(String(stamp, radix: 16));Safari;F643CD5F-6071-46AB-83AB-390BA944DEC5".utf8), at: file)
        try TestFiles.setXattr(WhereFrom.attributeName, try TestFiles.plist(["https://example.com/download.zip", "https://example.com/"]), at: file)
        let attributes = try ItemAttributes.read(at: file)
        let quarantine = try #require(attributes.quarantine)
        #expect(quarantine.agentName == "Safari")
        #expect(quarantine.timestamp == Date(timeIntervalSince1970: TimeInterval(stamp)))
        #expect(attributes.dateDownloaded == quarantine.timestamp)
        #expect(attributes.whereFrom == ["https://example.com/download.zip", "https://example.com/"])
        #expect(quarantine.rawValue?.isEmpty == false)
        var withURL = quarantine
        withURL.dataURL = URL(string: "https://example.com/download.zip")
        #expect(LocalizationOverride.withLanguage("en") { withURL.downloadedFromText(dateText: "9/24/2026 10:02 AM") }
            == "Downloaded from: https://example.com/download.zip by Safari on 9/24/2026 10:02 AM")
        #expect(LocalizationOverride.withLanguage("de") { withURL.downloadedFromText(dateText: "24.09.2026 10:02") }
            == "Geladen von: https://example.com/download.zip mit Safari am 24.09.2026 10:02")
        #expect(quarantine.downloadedFromText(dateText: nil) == nil)
        #expect(attributes.customExtendedAttributeNames.isEmpty)
    }

    @Test func quarantineParsingAndMerging() {
        let info = QuarantineInfo.parse(rawValue: Data("0081;5f5e1000;Chrome;".utf8))
        #expect(info.agentName == "Chrome")
        #expect(info.timestamp == Date(timeIntervalSince1970: TimeInterval(0x5F5E_1000)))
        var merged = info
        merged.merge(properties: ["LSQuarantineAgentName": "Safari", "LSQuarantineDataURL": URL(string: "https://a.example/x")!,
                                  "LSQuarantineOriginURL": "https://a.example/", "LSQuarantineType": "LSQuarantineTypeWebDownload"])
        #expect(merged.agentName == "Safari")
        #expect(merged.sourceURL == URL(string: "https://a.example/x"))
        #expect(merged.originURL == URL(string: "https://a.example/"))
        #expect(merged.type == "LSQuarantineTypeWebDownload")
        #expect(WhereFrom.parse(Data()) == [])
        #expect(WhereFrom.parse((try? TestFiles.plist("https://single.example")) ?? Data()) == ["https://single.example"])
        #expect(QuarantineInfo.parse(rawValue: Data("garbage".utf8)).agentName == nil)
    }

    // MARK: DEV-179

    @Test func hardLinksAndSymlinks() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("original.txt", contents: "x")
        #expect(link(file.path, directory.url("b.txt").path) == 0)
        #expect(link(file.path, directory.url("c.txt").path) == 0)
        let attributes = try ItemAttributes.read(at: file)
        #expect(attributes.hardLinkCount == 3)
        #expect(attributes.linkCount == 3)
        let single = try ItemAttributes.read(at: try directory.createFile("single.txt"))
        #expect(single.hardLinkCount == nil)
        let link = try directory.createSymlink("Link", to: "original.txt")
        let linkAttributes = try ItemAttributes.read(at: link)
        #expect(linkAttributes.isSymbolicLink)
        #expect(try LinkResolver.destinationOfSymbolicLink(at: link) == "original.txt")
        #expect(try ItemAttributes.read(at: directory.url).hardLinkCount == nil)
    }

    @Test func flagsOfItemAttributes() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("flags.txt")
        try directory.setHidden("flags.txt")
        try directory.setLocked("flags.txt")
        let attributes = try ItemAttributes.read(at: file)
        #expect(attributes.isHidden)
        #expect(attributes.isLocked)
        #expect(!attributes.isSystemImmutable)
        #expect(!attributes.isDataless)
        #expect(!attributes.isRestricted)
        #expect(attributes.mode == 0o644)
        #expect(attributes.ownerID == getuid())
    }

    // MARK: OPS-G013

    @Test func busyMarkers() throws {
        let directory = try TemporaryDirectory()
        let typed = try directory.createFile("typed.bin")
        try TestFiles.setFinderInfo(TestFiles.fourCC("bzy?") + TestFiles.fourCC("????"), at: typed)
        #expect(try ItemAttributes.read(at: typed).isBusy)

        let dated = try directory.createFile("dated.bin")
        try FileManager.default.setAttributes([.creationDate: BusyMarker.magicBusyCreationDate], ofItemAtPath: dated.path)
        #expect(try ItemAttributes.read(at: dated).isBusy)

        let flagged = try directory.createFolder("Flagged")
        var info = [UInt8](repeating: 0, count: 32)
        info[25] = 0x80 // kExtendedFlagObjectIsBusy
        try TestFiles.setFinderInfo(info, at: flagged)
        #expect(try ItemAttributes.read(at: flagged).isBusy)
        #expect(try FileItemFactory().item(at: flagged).flags.contains(.busy))

        let finderCopy = try directory.createFile("copy.bin")
        try TestFiles.setFinderInfo(TestFiles.fourCC("brok") + TestFiles.fourCC("MACS"), at: finderCopy)
        #expect(try ItemAttributes.read(at: finderCopy).isBusy)

        let normal = try directory.createFile("normal.bin")
        #expect(!(try ItemAttributes.read(at: normal).isBusy))
        // Folders ignore the type bytes (they hold window data there).
        let folder = try directory.createFolder("Folder")
        try TestFiles.setFinderInfo(TestFiles.fourCC("bzy "), at: folder)
        #expect(!(try ItemAttributes.read(at: folder).isBusy))
        // The invalid bit disables the extended flags.
        var invalid = [UInt8](repeating: 0, count: 32)
        invalid[24] = 0x80
        invalid[25] = 0x80
        #expect(!BusyMarker.isBusy(finderInfo: FinderInfo(bytes: invalid), creationDate: nil, isDirectory: true))
        #expect(BusyMarker.magicBusyCreationDate == Date(timeIntervalSince1970: -753_578_704))
    }

    // MARK: Tags

    @Test func tagsRoundTrip() throws {
        let tags = [FinderTag(name: "Red", color: .red), FinderTag(name: "Plain"), FinderTag(name: "Grün", color: .green)]
        #expect(TagReader.parse(TagReader.encode(tags)) == tags)
        #expect(TagReader.parse(entry: "Name\n6") == FinderTag(name: "Name", color: .red))
        #expect(TagReader.parse(entry: "Name\n99") == FinderTag(name: "Name"))
        #expect(TagReader.parse(entry: "Multi\nLine\n2") == FinderTag(name: "Multi\nLine", color: .green))
        let duplicates = (try? TestFiles.plist(["A\n1", "a\n2", "", 5])) ?? Data()
        #expect(TagReader.parse(duplicates) == [FinderTag(name: "A", color: .gray)])
        #expect(TagReader.parse(Data("junk".utf8)).isEmpty)
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("t.txt")
        #expect(try TagReader.tags(at: file).isEmpty)
        try TestFiles.setXattr(TagReader.attributeName, TagReader.encode(tags), at: file)
        #expect(try TagReader.tags(at: file) == tags)
    }
}
