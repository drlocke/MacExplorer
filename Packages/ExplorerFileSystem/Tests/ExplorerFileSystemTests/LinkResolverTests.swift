import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// LinkResolver: symbolic links, aliases, Windows shortcuts and internet shortcuts (NAV-005,
/// DEV-176, DEV-178, DEV-179, DEV-180, DEV-181).
struct LinkResolverTests {
    // MARK: Symbolic links

    @Test func symlinkChainsResolveToTheFirstNonLink() throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFolder("Target")
        try directory.createSymlink("one", to: "two")
        try directory.createSymlink("two", to: target.path)
        let resolved = try LinkResolver.resolveSymbolicLinkChain(at: directory.url("one"))
        #expect(resolved.path == target.path)
        #expect(try LinkResolver.resolveSymbolicLinkChain(at: target).path == target.path)
    }

    @Test func loopsAndBrokenLinksAreNotFoundQuickly() throws {
        let directory = try TemporaryDirectory()
        try directory.createSymlink("a", to: "b")
        try directory.createSymlink("b", to: "a")
        let start = ContinuousClock.now
        do {
            _ = try LinkResolver.resolveSymbolicLinkChain(at: directory.url("a"))
            Issue.record("A loop must fail")
        } catch {
            #expect(error.kind == .notFound)
        }
        #expect(ContinuousClock.now - start < .seconds(1))
        try directory.createSymlink("broken", to: "nowhere")
        #expect(throws: ExplorerError.self) { try LinkResolver.resolveSymbolicLinkChain(at: directory.url("broken")) }
    }

    @Test func chainsLongerThan32HopsFail() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("end.txt")
        try directory.createSymlink("link0", to: "end.txt")
        for index in 1...40 { try directory.createSymlink("link\(index)", to: "link\(index - 1)") }
        #expect(try LinkResolver.resolveSymbolicLinkChain(at: directory.url("link31")).lastPathComponent == "end.txt")
        #expect(throws: ExplorerError.self) { try LinkResolver.resolveSymbolicLinkChain(at: directory.url("link40")) }
    }

    @Test func destinationsAreStoredAndMadeAbsolute() throws {
        let directory = try TemporaryDirectory()
        let link = try directory.createSymlink("Sub/rel", to: "../target")
        #expect(try LinkResolver.destinationOfSymbolicLink(at: link) == "../target")
        #expect(LinkResolver.absoluteDestination("../target", ofLinkAt: link.path) == directory.url("target").path)
        #expect(LinkResolver.absoluteDestination("/abs/../x", ofLinkAt: "/a/b") == "/x")
        #expect(throws: ExplorerError.self) { try LinkResolver.destinationOfSymbolicLink(at: directory.url("missing")) }
    }

    // MARK: Opening (DEV-176, NAV-005)

    @Test func aliasesNavigateToTheTargetAndSymlinksKeepTheLinkPath() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Target Folder")
        let file = try directory.createFile("Target.txt", contents: "x")
        let folderAlias = try directory.createAlias("Folder Alias", to: folder)
        let fileAlias = try directory.createAlias("File Alias", to: file)
        let folderLink = try directory.createSymlink("Folder Link", to: folder.path)
        let fileLink = try directory.createSymlink("File Link", to: "Target.txt")
        let factory = FileItemFactory()
        let resolver = LinkResolver()

        if case .navigate(let url, let keepsLinkPath) = resolver.openAction(for: try factory.item(at: folderAlias)) {
            #expect(url.path == folder.path)
            #expect(!keepsLinkPath)
        } else {
            Issue.record("An alias to a folder navigates to the target")
        }
        if case .openFile(let url) = resolver.openAction(for: try factory.item(at: fileAlias)) {
            #expect(url.lastPathComponent == "Target.txt")
        } else {
            Issue.record("An alias to a file opens the file")
        }
        #expect(resolver.openAction(for: try factory.item(at: folderLink)) == .navigate(folderLink, keepsLinkPath: true))
        #expect(resolver.openAction(for: try factory.item(at: fileLink)) == .openFile(fileLink))
        if case .navigate(let url, false) = resolver.openAction(for: try factory.item(at: folder)) {
            #expect(url.path == folder.path)
        } else {
            Issue.record("A folder navigates to itself")
        }
        if case .openFile(let url) = resolver.openAction(for: try factory.item(at: file)) {
            #expect(url.path == file.path)
        } else {
            Issue.record("A file opens itself")
        }
    }

    @Test func brokenAliasesAndLinksReportTheRawTarget() throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFile("Doomed.txt")
        let alias = try directory.createAlias("Alias", to: target)
        try FileManager.default.removeItem(at: target)
        let link = try directory.createSymlink("Link", to: "gone.txt")
        let factory = FileItemFactory()
        let resolver = LinkResolver()
        if case .broken(let raw) = resolver.openAction(for: try factory.item(at: alias, details: [])) {
            #expect(raw?.hasSuffix("Doomed.txt") == true)
        } else {
            Issue.record("A broken alias reports broken")
        }
        #expect(resolver.openAction(for: try factory.item(at: link)) == .broken(rawTarget: "gone.txt"))
        #expect(try factory.item(at: alias, details: [.linkTarget]).extra[.linkStatus] == .string("broken"))
    }

    @Test func displayResolutionNeverShowsUIOrMounts() throws {
        let options = Mutex<[URL.BookmarkResolutionOptions]>([])
        let resolver = LinkResolver(
            resolveAliasFile: { url, option in
                options.withLock { $0.append(option) }
                return url
            },
            aliasTargetInfo: { _ in LinkResolver.AliasTargetInfo() },
            mountedVolumes: { [] }
        )
        _ = resolver.resolveAliasForDisplay(at: URL(filePath: "/tmp/alias"))
        #expect(options.withLock { $0 } == [[.withoutUI, .withoutMounting]])
    }

    @Test func unmountedServerAliasAsksToConnectBeforeMounting() throws {
        let options = Mutex<[URL.BookmarkResolutionOptions]>([])
        let info = LinkResolver.AliasTargetInfo(targetPath: "/Volumes/share/Projects", volumeName: "share",
                                                volumeURL: URL(filePath: "/Volumes/share"), serverURL: URL(string: "smb://fileserver/share"),
                                                targetIsDirectory: true)
        let resolver = LinkResolver(
            resolveAliasFile: { url, option in
                options.withLock { $0.append(option) }
                if option.contains(.withoutMounting) { throw CocoaError(.fileNoSuchFile) }
                return URL(filePath: "/Volumes/share/Projects")
            },
            aliasTargetInfo: { _ in info },
            mountedVolumes: { [] }
        )
        let alias = URL(filePath: "/tmp/Projects alias")
        #expect(resolver.resolveAliasForDisplay(at: alias) == .needsMount(info))
        let item = FileItem(url: alias, kind: .alias)
        #expect(resolver.openAction(for: item) == .connect(server: "fileserver", info))
        // Nothing mounts before the user answers.
        #expect(options.withLock { $0 }.allSatisfy { $0.contains(.withoutMounting) })
        #expect(throws: ExplorerError.self) { try resolver.resolveAliasForOpening(at: alias, allowsMounting: false) }
        #expect(options.withLock { $0 }.allSatisfy { $0.contains(.withoutMounting) })
        // After "Connect" the second resolution may mount.
        let opened = try resolver.resolveAliasForOpening(at: alias, allowsMounting: true)
        #expect(opened.path == "/Volumes/share/Projects")
        #expect(options.withLock { $0 }.last == [])
        #expect(info.serverName == "fileserver")
    }

    @Test func aliasTargetInfoReadsTheBookmark() throws {
        let directory = try TemporaryDirectory()
        let target = try directory.createFolder("Info Target")
        let alias = try directory.createAlias("Info Alias", to: target)
        let info = LinkResolver.targetInfo(ofAliasAt: alias)
        #expect(info.targetPath.map { PathInfo().comparisonPath($0) } == PathInfo().comparisonPath(target.path))
        #expect(info.targetIsDirectory == true)
        #expect(info.serverURL == nil)
        #expect(LinkResolver.targetInfo(ofAliasAt: directory.url("missing")) == LinkResolver.AliasTargetInfo())
    }

    // MARK: Windows shortcuts (DEV-181)

    @Test func windowsShortcutsResolveRelativeDriveLetterAndNetworkTargets() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("target.txt", contents: "t")
        try directory.createFolder("Mapped")
        try directory.createFile("Mapped/doc.txt")
        let relative = try directory.createFile("relative.lnk", data: ShellLinkBuilder.build(localBasePath: "C:\\Users\\alex\\target.txt",
                                                                                                relativePath: ".\\target.txt"))
        let resolver = LinkResolver(mountedVolumes: { [] })
        #expect(try resolver.resolveShellLink(at: relative) == .resolved(directory.url("target.txt")))

        let missing = try directory.createFile("missing.lnk", data: ShellLinkBuilder.build(localBasePath: "C:\\Missing\\x.txt"))
        #expect(try resolver.resolveShellLink(at: missing) == .unresolved(rawTarget: "C:\\Missing\\x.txt"))

        let mapped = try directory.createFile("mapped.lnk", data: ShellLinkBuilder.build(localBasePath: "Z:\\Mapped\\doc.txt"))
        #expect(try resolver.resolveShellLink(at: mapped, driveLetters: ["Z": directory.url]) == .resolved(directory.url("Mapped/doc.txt")))

        // A drive-letter path is also tried against the volume that holds the .lnk.
        let facts = try VolumeClassifier.mountFacts(forPath: directory.url.path)
        let realTarget = try POSIX.realPath(directory.url("target.txt").path)
        // The startup disk's volume group is addressed from "/" (firmlinks), other volumes from their mount point.
        let volumeRoot = facts.mountPoint == FirmlinkTable.dataVolumeRoot ? "/" : facts.mountPoint
        let relativeToVolume = String(realTarget.dropFirst(volumeRoot == "/" ? 1 : volumeRoot.count + 1))
        let sameVolume = try directory.createFile("volume.lnk", data: ShellLinkBuilder.build(localBasePath: "D:\\" + relativeToVolume.replacingOccurrences(of: "/", with: "\\")))
        if case .resolved(let url) = try resolver.resolveShellLink(at: sameVolume) {
            #expect(url.lastPathComponent == "target.txt")
        } else {
            Issue.record("The drive-letter path should resolve against the .lnk's volume")
        }
    }

    /// The shortcut that Windows created for MS-SHLLINK §3.1 (the same bytes as
    /// ExplorerCoreTests/ShellLinkParserTests.specificationExample): target `C:\test\a.txt`,
    /// relative path `.\a.txt`, working directory `C:\test`.
    static let windowsMadeShortcut: String = """
        4C 00 00 00 01 14 02 00 00 00 00 00 C0 00 00 00 00 00 00 46 9B 00 08 00 20 00 00 00 D0 E9 EE F2
        15 15 C9 01 D0 E9 EE F2 15 15 C9 01 D0 E9 EE F2 15 15 C9 01 00 00 00 00 00 00 00 00 01 00 00 00
        00 00 00 00 00 00 00 00 00 00 00 00 BD 00 14 00 1F 50 E0 4F D0 20 EA 3A 69 10 A2 D8 08 00 2B 30
        30 9D 19 00 2F 43 3A 5C 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 46 00 31 00 00
        00 00 00 2C 39 69 A3 10 00 74 65 73 74 00 00 32 00 07 00 04 00 EF BE 2C 39 65 A3 2C 39 69 A3 26
        00 00 00 03 1E 00 00 00 00 F5 1E 00 00 00 00 00 00 00 00 00 00 74 00 65 00 73 00 74 00 00 00 14
        00 48 00 32 00 00 00 00 00 2C 39 69 A3 20 00 61 2E 74 78 74 00 34 00 07 00 04 00 EF BE 2C 39 69
        A3 2C 39 69 A3 26 00 00 00 2D 6E 00 00 00 00 96 01 00 00 00 00 00 00 00 00 00 00 61 00 2E 00 74
        00 78 00 74 00 00 00 14 00 00 00 3C 00 00 00 1C 00 00 00 01 00 00 00 1C 00 00 00 2D 00 00 00 00
        00 00 00 3B 00 00 00 11 00 00 00 03 00 00 00 81 8A 7A 30 10 00 00 00 00 43 3A 5C 74 65 73 74 5C
        61 2E 74 78 74 00 00 07 00 2E 00 5C 00 61 00 2E 00 74 00 78 00 74 00 07 00 43 00 3A 00 5C 00 74
        00 65 00 73 00 74 00 60 00 00 00 03 00 00 A0 58 00 00 00 00 00 00 00 63 68 72 69 73 2D 78 70 73
        00 00 00 00 00 00 00 40 78 C7 94 47 FA C7 46 B3 56 5C 2D C6 B6 D1 15 EC 46 CD 7B 22 7F DD 11 94
        99 00 13 72 16 87 4A 40 78 C7 94 47 FA C7 46 B3 56 5C 2D C6 B6 D1 15 EC 46 CD 7B 22 7F DD 11 94
        99 00 13 72 16 87 4A 00 00 00 00
        """

    static func windowsMadeShortcutData() throws -> Data {
        try Data(windowsMadeShortcut.split(whereSeparator: \.isWhitespace).map { try #require(UInt8($0, radix: 16)) })
    }

    /// DEV-181 with a `.lnk` made on Windows: `a.txt` next to the shortcut opens through the
    /// relative path; without it (and without a drive-letter mapping) opening shows the
    /// can't-be-found alert with the raw target `C:\test\a.txt`.
    @Test func aShortcutMadeOnWindowsOpensItsRelativeTargetOrReportsTheRawPath() throws {
        let data = try Self.windowsMadeShortcutData()
        #expect(data.count == 0x1CB)
        let directory = try TemporaryDirectory()
        let resolver = LinkResolver(mountedVolumes: { [] })
        let factory = FileItemFactory()

        // The target next to the shortcut: resolved through `.\a.txt` and opened as a file.
        let present = try directory.createFile("Present/a.lnk", data: data)
        try directory.createFile("Present/a.txt", contents: "a")
        #expect(try resolver.resolveShellLink(at: present) == .resolved(directory.url("Present/a.txt")))
        #expect(resolver.openAction(for: try factory.item(at: present)) == .openFile(directory.url("Present/a.txt")))

        // Nothing next to it and no mapping for C: the alert shows the raw target.
        let missing = try directory.createFile("Missing/a.lnk", data: data)
        #expect(!POSIX.exists("/test/a.txt"), "the drive-letter path must not exist on the startup disk for this check")
        #expect(try resolver.resolveShellLink(at: missing) == .unresolved(rawTarget: "C:\\test\\a.txt"))
        #expect(resolver.openAction(for: try factory.item(at: missing)) == .broken(rawTarget: "C:\\test\\a.txt"))

        // A drive-letter mapping for C: reaches `test/a.txt` under the mapped folder.
        let mapped = try directory.createFolder("Drive C")
        try directory.createFile("Drive C/test/a.txt", contents: "c")
        #expect(try resolver.resolveShellLink(at: missing, driveLetters: ["C": mapped]) == .resolved(directory.url("Drive C/test/a.txt")))
        #expect(resolver.openAction(for: try factory.item(at: missing), driveLetters: ["C": mapped])
            == .openFile(directory.url("Drive C/test/a.txt")))
    }

    @Test func networkShortcutsMatchMountedShares() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Projects/plan.txt")
        var facts = try VolumeClassifier.mountFacts(forPath: directory.url.path)
        facts.mountPoint = directory.url.path
        facts.mountedFrom = "//alex@FileServer._smb._tcp.local/Team%20Share"
        facts.isLocal = false
        let unc = ShellLinkBuilder.build(netName: "\\\\fileserver\\Team Share", suffix: "Projects\\plan.txt")
        let link = try directory.createFile("network.lnk", data: unc)
        let share = facts
        let mounted = LinkResolver(mountedVolumes: { [share] })
        #expect(try mounted.resolveShellLink(at: link) == .resolved(directory.url("Projects/plan.txt")))
        let unmounted = LinkResolver(mountedVolumes: { [] })
        #expect(try unmounted.resolveShellLink(at: link) == .needsConnection(server: "fileserver", share: "Team Share", remainder: "Projects\\plan.txt"))
        let item = FileItem(url: link, kind: .file)
        #expect(unmounted.openAction(for: item) == .connectToShare(server: "fileserver", share: "Team Share", remainder: "Projects\\plan.txt"))
        let garbage = try directory.createFile("garbage.lnk", contents: "not a link")
        #expect(throws: ExplorerError.self) { try unmounted.resolveShellLink(at: garbage) }
    }

    @Test func pathHelpers() {
        #expect(LinkResolver.parseUNC("\\\\server\\share\\a\\b")?.remainder == "a\\b")
        #expect(LinkResolver.parseUNC("\\\\server") == nil)
        #expect(LinkResolver.driveLetterPath("E:\\Photos\\x.jpg")?.components == ["Photos", "x.jpg"])
        #expect(LinkResolver.driveLetterPath("relative\\x") == nil)
        #expect(LinkResolver.posixComponents(ofWindowsPath: "a\\\\b/c") == ["a", "b", "c"])
    }

}

/// InternetShortcutReader: `.url`, `.webloc`, `.inetloc` (DEV-180).
struct InternetShortcutReaderTests {
    @Test func internetShortcutsOpenTheirAddress() throws {
        let directory = try TemporaryDirectory()
        let url = try directory.createFile("Site.url", contents: "[InternetShortcut]\r\nURL=https://example.com/\r\nIconFile=C:\\icon.ico\r\n")
        let webloc = try directory.createFile("Site.webloc", data: try TestFiles.plist(["URL": "https://example.org/page"]))
        let inetloc = try directory.createFile("Mail.inetloc", data: try TestFiles.plist(["URL": "mailto:alex@example.com"]))
        let custom = try directory.createFile("Custom.url", contents: "[InternetShortcut]\nURL=x-custom:foo\n")
        let resolver = LinkResolver()
        let factory = FileItemFactory()
        #expect(resolver.openAction(for: try factory.item(at: url)) == .openAddress(URL(string: "https://example.com/")!, requiresConfirmation: false))
        #expect(resolver.openAction(for: try factory.item(at: webloc)) == .openAddress(URL(string: "https://example.org/page")!, requiresConfirmation: false))
        #expect(resolver.openAction(for: try factory.item(at: inetloc)) == .openAddress(URL(string: "mailto:alex@example.com")!, requiresConfirmation: false))
        #expect(resolver.openAction(for: try factory.item(at: custom)) == .openAddress(URL(string: "x-custom:foo")!, requiresConfirmation: true))
        let shortcut = try InternetShortcutReader.read(at: url)
        #expect(shortcut.iconFile == "C:\\icon.ico")
        #expect(try factory.item(at: url, details: [.internetShortcut]).extra[.url] == .string("https://example.com/"))
        #expect(LocalizationOverride.withLanguage("en") { (try? factory.item(at: url))?.typeDescription } == "Internet Shortcut")
    }

    @Test func schemeAllowlist() {
        for scheme in ["http", "https", "mailto", "ftp", "file", "smb", "afp", "vnc", "HTTPS"] {
            #expect(InternetShortcutReader.opensWithoutAsking(URL(string: "\(scheme)://host/")!), "\(scheme)")
        }
        for scheme in ["x-custom", "javascript", "ssh", "tel"] {
            #expect(!InternetShortcutReader.opensWithoutAsking(URL(string: "\(scheme):thing")!), "\(scheme)")
        }
        #expect(InternetShortcutReader.isInternetShortcut(name: "A.WEBLOC"))
        #expect(!InternetShortcutReader.isInternetShortcut(name: "A.txt"))
    }

    @Test func malformedAndOversizedShortcutsFail() throws {
        let directory = try TemporaryDirectory()
        let empty = try directory.createFile("Empty.url", contents: "[InternetShortcut]\n")
        #expect(throws: ExplorerError.self) { try InternetShortcutReader.read(at: empty) }
        let large = try directory.createFile("Large.url", size: InternetShortcutReader.maximumFileSize + 10)
        do {
            _ = try InternetShortcutReader.read(at: large)
            Issue.record("Oversized shortcut must fail")
        } catch {
            #expect(error.kind == .fileTooLarge)
        }
        #expect(throws: ExplorerError.self) { try InternetShortcutReader.parse(Data(), fileExtension: "txt") }
        #expect(throws: ExplorerError.self) { try InternetShortcutReader.read(at: directory.url("missing.url")) }
    }
}

/// Builds minimal MS-SHLLINK files (header, LinkInfo, StringData).
enum ShellLinkBuilder {
    static func build(localBasePath: String? = nil, netName: String? = nil, suffix: String = "", relativePath: String? = nil) -> Data {
        func le32(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(value).littleEndian) { Array($0) } }
        func le16(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt16(value).littleEndian) { Array($0) } }
        func ansi(_ text: String) -> [UInt8] { Array((text.data(using: .windowsCP1252) ?? Data())) + [0] }
        var flags = 0x80
        let hasInfo = localBasePath != nil || netName != nil
        if hasInfo { flags |= 0x2 }
        if relativePath != nil { flags |= 0x8 }
        var header: [UInt8] = le32(0x4C) + [0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46]
        header += le32(flags) + le32(0x20) + [UInt8](repeating: 0, count: 24) + le32(0) + le32(0) + le32(1) + le16(0) + le16(0) + le32(0) + le32(0)
        var data = header
        if hasInfo {
            var body: [UInt8] = []
            let headerSize = 0x1C
            var volumeOffset = 0, localOffset = 0, networkOffset = 0
            if let localBasePath {
                volumeOffset = headerSize + body.count
                body += le32(0x11) + le32(3) + le32(0x1234) + le32(0x10) + [0]
                localOffset = headerSize + body.count
                body += ansi(localBasePath)
            }
            if let netName {
                networkOffset = headerSize + body.count
                let name = ansi(netName)
                body += le32(0x14 + name.count) + le32(0) + le32(0x14) + le32(0) + le32(0) + name
            }
            let suffixOffset = headerSize + body.count
            body += ansi(suffix)
            let infoFlags = (localBasePath != nil ? 1 : 0) | (netName != nil ? 2 : 0)
            let info = le32(headerSize + body.count) + le32(headerSize) + le32(infoFlags) + le32(volumeOffset) + le32(localOffset)
                + le32(networkOffset) + le32(suffixOffset) + body
            data += info
        }
        if let relativePath {
            data += le16(relativePath.utf16.count)
            for unit in relativePath.utf16 { data += le16(Int(unit)) }
        }
        data += le32(0)
        return Data(data)
    }
}
