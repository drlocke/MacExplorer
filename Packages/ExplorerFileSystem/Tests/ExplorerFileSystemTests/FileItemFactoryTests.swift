import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// FileItemFactory: T0/T1 items, flags, display names (NAV-003, DEV-115), legacy iCloud stubs
/// (DEV-074), busy markers (OPS-G013).
@Suite(.timeLimit(.minutes(3)))
struct FileItemFactoryTests {
    let factory = FileItemFactory()

    @Test func regularFileHasNameSizesDatesAndType() throws {
        let directory = try TemporaryDirectory()
        let date = Date(timeIntervalSince1970: 1_600_000_000)
        let url = try directory.createFile("Report.pdf", contents: "12345", modified: date)
        let item = try factory.item(at: url)
        #expect(item.name == "Report.pdf")
        #expect(item.displayName == "Report.pdf")
        #expect(item.kind == .file)
        #expect(item.size == 5)
        #expect((item.allocatedSize ?? 0) >= 0)
        #expect(item.dateModified == date)
        #expect(item.dateCreated != nil)
        #expect(item.contentType == .pdf)
        #expect(item.id == ItemID(url: url))
        #expect(!item.flags.contains(.hidden))
        #expect(try LocalizationOverride.withLanguage("en") { try factory.item(at: url, details: []) }.typeDescription.isEmpty == false)
    }

    @Test func folderPackageAliasSymlinkKinds() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let app = try directory.createFolder("Tool.app/Contents")
        _ = app
        let rtfd = try directory.createFolder("Notes.rtfd")
        let target = try directory.createFile("target.txt", contents: "t")
        let alias = try directory.createAlias("Alias", to: target)
        let link = try directory.createSymlink("Link", to: "Folder")
        let brokenLink = try directory.createSymlink("Broken", to: "missing")

        #expect(try factory.item(at: folder).kind == .folder)
        #expect(try factory.item(at: folder).size == nil)
        let appItem = try factory.item(at: directory.url("Tool.app"))
        #expect(appItem.kind == .package)
        #expect(appItem.flags.contains(.package))
        #expect(try factory.item(at: rtfd).kind == .package)
        #expect(try factory.item(at: alias).kind == .alias)
        let linkItem = try factory.item(at: link)
        #expect(linkItem.kind == .symlink)
        #expect(linkItem.flags.contains(.linkTargetIsDirectory))
        #expect(linkItem.sortsAsFolder)
        #expect(linkItem.linkTarget?.path == folder.path)
        #expect(linkItem.extra[.linkTarget] == .string("Folder"))
        #expect(linkItem.extra[.linkStatus] == PropertyValue.none)
        let broken = try factory.item(at: brokenLink)
        #expect(broken.extra[.linkStatus] == .string("broken"))
        #expect(!broken.flags.contains(.linkTargetIsDirectory))
        #expect(LocalizationOverride.withLanguage("de") { (try? factory.item(at: link))?.typeDescription } == "Symbolischer Link")
    }

    @Test func flagsFromBSDFlagsFinderInfoAndPermissions() throws {
        let directory = try TemporaryDirectory()
        let hidden = try directory.createFile("hidden.txt")
        try directory.setHidden("hidden.txt")
        let dot = try directory.createFile(".dotfile")
        let locked = try directory.createFile("locked.txt")
        try directory.setLocked("locked.txt")
        let script = try directory.createFile("run.sh", contents: "#!/bin/sh\n")
        try directory.setPermissions("run.sh", 0o755)
        let readOnly = try directory.createFile("readonly.txt")
        try directory.setPermissions("readonly.txt", 0o444)
        let customIcon = try directory.createFile("custom.txt")
        var info = [UInt8](repeating: 0, count: 32)
        info[8] = 0x04 // kHasCustomIcon (0x0400) high byte
        try TestFiles.setFinderInfo(info, at: customIcon)
        let excluded = try directory.createFile("excluded.txt")
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excludedURL = excluded
        try excludedURL.setResourceValues(values)

        #expect(try factory.item(at: hidden).flags.contains(.hidden))
        #expect(try factory.item(at: dot).flags.contains(.hidden))
        let lockedItem = try factory.item(at: locked)
        #expect(lockedItem.flags.contains(.locked))
        #expect(lockedItem.attributeLetters.contains("L"))
        #expect(try factory.item(at: script).flags.contains(.executable))
        #expect(!(try factory.item(at: readOnly).flags.contains(.executable)))
        #expect(try factory.item(at: readOnly).flags.contains(.readOnly))
        #expect(try factory.item(at: customIcon).flags.contains(.customIcon))
        #expect(try factory.item(at: excluded, details: [.excludedFromBackup]).flags.contains(.excludedFromBackup))
        #expect(!(try factory.item(at: excluded, details: []).flags.contains(.excludedFromBackup)))
    }

    @Test func compressedFlagFromDecmpfs() throws {
        let directory = try TemporaryDirectory()
        let source = try directory.createFile("plain.txt", contents: String(repeating: "compress me ", count: 4_000))
        let target = directory.url("compressed.txt")
        // ditto --hfsCompression writes a transparently compressed copy (UF_COMPRESSED).
        guard (try? Fixtures.run("/usr/bin/ditto", ["--hfsCompression", source.path, target.path])) != nil else { return }
        let item = try factory.item(at: target)
        let info = try #require(try? POSIX.lstat(target.path))
        #expect(item.flags.contains(.compressed) == (info.st_flags & UInt32(UF_COMPRESSED) != 0))
    }

    @Test func extensionHiddenFlagDoesNotHideTheExtension() throws {
        // NAV-003: the extension is hidden only by the view setting, never by Finder's flag.
        let directory = try TemporaryDirectory()
        var url = try directory.createFile("Notes: v2.rtf")
        var values = URLResourceValues()
        values.hasHiddenExtension = true
        try url.setResourceValues(values)
        let item = try factory.item(at: url)
        #expect(item.flags.contains(.extensionHidden))
        #expect(item.displayName == "Notes/ v2.rtf")
        #expect(item.name == "Notes: v2.rtf")
    }

    @Test func colonNamesDisplayWithSlashes() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("AC:DC.txt")
        let folder = try directory.createFolder("Q1:Q2 Folder")
        let colon = try directory.createFile(":")
        #expect(try factory.item(at: file).displayName == "AC/DC.txt")
        #expect(try factory.item(at: folder).displayName == "Q1/Q2 Folder")
        #expect(try factory.item(at: colon).displayName == "/")
        #expect(try factory.item(at: file).name == "AC:DC.txt")
    }

    @Test func localizedBundleFolderShowsItsLocalizedName() throws {
        // DEV-115: `.localized` bundles are honoured (the name follows the process languages).
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Projects.localized/.localized")
        _ = folder
        try directory.createFile("Projects.localized/.localized/en.strings", contents: "\"Projects\" = \"My Projects\";")
        try directory.createFile("Projects.localized/.localized/de.strings", contents: "\"Projects\" = \"Meine Projekte\";")
        let url = directory.url("Projects.localized")
        let listed = try factory.item(at: url, details: [])
        #expect(listed.displayName == "Projects.localized")
        let detailed = try factory.item(at: url, details: [.localizedName])
        let expected = FileManager.default.displayName(atPath: url.path)
        #expect(detailed.displayName == expected)
        #expect(["My Projects", "Meine Projekte"].contains(detailed.displayName))
        #expect(detailed.name == "Projects.localized")
    }

    @Test func plainFoldersNeverUseLocalizedNames() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Desktop")
        #expect(try factory.item(at: folder, details: .all).displayName == "Desktop")
        #expect(!LocalizedNames.qualifies(try factory.item(at: folder, details: [])))
        // A folder with the `.localized` marker qualifies (like ~/Desktop).
        try directory.createFile("Desktop/.localized")
        #expect(LocalizedNames.qualifies(try factory.item(at: folder, details: [])))
    }

    @Test func systemFoldersMatchTheSystemDisplayName() throws {
        // NAV-003 / DEV-115: the display name of localized system folders comes from the system.
        for path in ["/Applications", "/Users", "/Library"] where FileManager.default.fileExists(atPath: path) {
            let item = try factory.item(at: URL(filePath: path), details: [.localizedName])
            #expect(item.displayName == FileManager.default.displayName(atPath: path))
            #expect(item.name == (path as NSString).lastPathComponent)
        }
    }

    @Test func appsKeepTheirExtensionInTheDisplayName() throws {
        let calculator = URL(filePath: "/System/Applications/Calculator.app")
        guard FileManager.default.fileExists(atPath: calculator.path) else { return }
        let item = try factory.item(at: calculator, details: [.localizedName])
        #expect(item.displayName.hasSuffix(".app"))
        #expect(item.kind == .package)
    }

    @Test func volumeRootShowsTheVolumeName() throws {
        let root = try factory.item(at: URL(filePath: "/"))
        let expected = try URL(filePath: "/").resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeNameKey])
        #expect(root.displayName == expected.volumeLocalizedName ?? expected.volumeName)
        #expect(root.displayName != "/")
    }

    @Test func networkPolicySkipsLocalOnlyDetails() throws {
        let directory = try TemporaryDirectory()
        let link = try directory.createSymlink("Link", to: "missing")
        let item = try factory.item(at: link, details: [])
        let details = ItemDetailsLoader().details(for: item, keys: .all, usesNetworkPolicy: true)
        #expect(details.loadedKeys.isDisjoint(with: .localOnly))
        #expect(details.isLinkBroken == nil)
        let forced = ItemDetailsLoader().details(for: item, keys: .all, usesNetworkPolicy: true, forcesLocalOnlyKeys: true)
        #expect(forced.isLinkBroken == true)
    }

    @Test func detailKeysForColumns() {
        #expect(ItemDetailKeys.keys(for: [.tags]) == [.tags])
        #expect(ItemDetailKeys.keys(for: [.linkStatus]).contains(.linkTarget))
        #expect(ItemDetailKeys.keys(for: [.permissions]) == [.accessControlList])
        #expect(ItemDetailKeys.keys(for: [.attributes]).isSuperset(of: [.quarantine, .extendedAttributes, .excludedFromBackup]))
        #expect(ItemDetailKeys.keys(for: [.size, .dateModified]).isEmpty)
    }

    @Test func tagsQuarantineAndCustomAttributesAsDetails() throws {
        let directory = try TemporaryDirectory()
        let url = try directory.createFile("tagged.txt")
        try TestFiles.setXattr(TagReader.attributeName, TagReader.encode([FinderTag(name: "Work", color: .red), FinderTag(name: "Home")]), at: url)
        try TestFiles.setXattr(QuarantineInfo.attributeName, Data("0083;66f2a1b0;Safari;".utf8), at: url)
        try TestFiles.setXattr("com.example.custom", Data("x".utf8), at: url)
        let item = try factory.item(at: url, details: .all)
        #expect(item.tags == [FinderTag(name: "Work", color: .red), FinderTag(name: "Home")])
        #expect(item.flags.contains(.quarantined))
        #expect(item.flags.contains(.hasExtendedAttributes))
        #expect(item.attributeLetters.contains("Q"))
        #expect(item.attributeLetters.contains("X"))
        #expect(item.extra[.dateDownloaded] == .date(Date(timeIntervalSince1970: TimeInterval(0x66F2_A1B0))))
        let plain = try factory.item(at: try directory.createFile("plain.txt"), details: .all)
        #expect(!plain.flags.contains(.quarantined))
        #expect(!plain.flags.contains(.hasExtendedAttributes))
    }

    @Test func permissionsOwnerGroupAndHardLinksInExtra() throws {
        let directory = try TemporaryDirectory()
        let url = try directory.createFile("linked.txt")
        try directory.setPermissions("linked.txt", 0o640)
        #expect(link(url.path, directory.url("second.txt").path) == 0)
        #expect(link(url.path, directory.url("third.txt").path) == 0)
        let item = try factory.item(at: url, details: [.accessControlList])
        #expect(item.extra[.permissions] == .string("rw-r-----"))
        #expect(item.extra[.hardLinkCount] == .integer(3))
        #expect(item.extra[.owner] == .string(AccountNames.shared.userName(getuid())))
        #expect(item.extra[.group] != nil)
        #expect(item.extra[.dateAttributesChanged] != nil)
        #expect(chmod(url.path, 0o640) == 0)
        _ = Fixtures.runAllowingFailure("/bin/chmod", ["+a", "user:nobody allow read", url.path])
        let withACL = try factory.item(at: url, details: [.accessControlList])
        if AccessControlList.hasExtendedEntries(atPath: url.path) {
            #expect(withACL.extra[.permissions] == .string("rw-r-----+"))
            #expect(withACL.flags.contains(.hasACL))
        }
    }

    @Test func busyMarkersSetTheBusyFlag() throws {
        // OPS-G013: 'bzy ' file type.
        let directory = try TemporaryDirectory()
        let busy = try directory.createFile("busy.bin")
        try TestFiles.setFinderInfo(TestFiles.fourCC("bzy ") + TestFiles.fourCC("????"), at: busy)
        #expect(try factory.item(at: busy).flags.contains(.busy))
        let normal = try directory.createFile("normal.bin")
        #expect(!(try factory.item(at: normal).flags.contains(.busy)))
    }

    // MARK: DEV-074

    @Test func legacyCloudStubIsPresentedAsTheRealItem() async throws {
        let directory = try TemporaryDirectory()
        let stub = try TestFiles.plist(["NSURLNameKey": "Report.pdf", "NSURLFileSizeKey": 123_456, "NSURLFileResourceTypeKey": "NSURLFileResourceTypeRegular"])
        try directory.createFile(".Report.pdf.icloud", data: stub)
        try directory.createFile("Other.txt")
        let items = try await DirectoryLister().items(in: directory.url)
        let names = items.map(\.name).sorted()
        #expect(names == ["Other.txt", "Report.pdf"])
        let report = try #require(items.first { $0.name == "Report.pdf" })
        #expect(report.cloudStatus == .cloudOnly)
        #expect(report.flags.contains(.dataless))
        #expect(report.size == 123_456)
        #expect(report.url.lastPathComponent == "Report.pdf")
        #expect(!report.flags.contains(.hidden))
    }

    @Test func legacyStubIsHiddenWhenTheRealFileExists() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile(".Report.pdf.icloud", data: try TestFiles.plist(["NSURLNameKey": "Report.pdf"]))
        try directory.createFile("Report.pdf", contents: "downloaded")
        let items = try await DirectoryLister().items(in: directory.url)
        #expect(items.map(\.name) == ["Report.pdf"])
        #expect(items.first?.cloudStatus == nil)
    }

    @Test func legacyStubParsingIsTolerant() {
        #expect(LegacyCloudPlaceholder.realName(fromStubName: ".Report.pdf.icloud") == "Report.pdf")
        #expect(LegacyCloudPlaceholder.realName(fromStubName: "Report.pdf.icloud") == nil)
        #expect(LegacyCloudPlaceholder.realName(fromStubName: ".icloud") == nil)
        let fallback = LegacyCloudPlaceholder.parse(Data("garbage".utf8), stubName: ".A b.txt.icloud")
        #expect(fallback?.name == "A b.txt")
        #expect(fallback?.size == nil)
        let slash = LegacyCloudPlaceholder.parse((try? TestFiles.plist(["NSURLNameKey": "../evil"])) ?? Data(), stubName: ".safe.icloud")
        #expect(slash?.name == "safe")
        let folder = LegacyCloudPlaceholder.parse((try? TestFiles.plist(["NSURLNameKey": "Dir", "NSURLFileResourceTypeKey": "NSURLFileResourceTypeDirectory"])) ?? Data(),
                                                  stubName: ".Dir.icloud")
        #expect(folder?.isDirectory == true)
    }

    /// The `cloudStatus` detail from the ubiquity resource values (Appendix C, DEV-062): an
    /// error wins, then excluded, transfers, waiting to upload, the pin and the downloading
    /// status.
    @Test func cloudStatusFollowsTheUbiquityValues() {
        typealias Values = CloudStatusReader.Values
        func status(_ values: Values, pinned: Bool = false, dataless: Bool = false) -> CloudItemStatus? {
            CloudStatusReader.status(values, isPinned: pinned, isDataless: dataless)
        }
        let current = Values(isUbiquitous: true, downloadingStatus: .current, isUploaded: true)
        // Outside cloud folders only a dataless item has a status.
        #expect(status(Values()) == nil)
        #expect(status(Values(), dataless: true) == .cloudOnly)
        #expect(status(current) == .downloaded)
        #expect(status(Values(isUbiquitous: true, downloadingStatus: .downloaded, isUploaded: true)) == .downloaded)
        #expect(status(Values(isUbiquitous: true, downloadingStatus: .notDownloaded, isUploaded: true)) == .cloudOnly)
        #expect(status(Values(isUbiquitous: true), dataless: true) == .cloudOnly)
        #expect(status(Values(isUbiquitous: true)) == .downloaded)
        #expect(status(current, pinned: true) == .pinned)
        var downloading = current
        downloading.isDownloading = true
        #expect(status(downloading, pinned: true) == .downloading(progress: nil))
        var uploading = current
        uploading.isUploading = true
        uploading.isUploaded = false
        #expect(status(uploading) == .uploading(progress: nil))
        var excluded = uploading
        excluded.isExcludedFromSync = true
        #expect(status(excluded) == .excluded)
        var failed = excluded
        failed.errorMessage = "The quota is exceeded."
        #expect(status(failed) == .error(message: "The quota is exceeded."))
        // Not uploaded while no upload runs: Finder's "Waiting to Upload" (OPS-G024), also for
        // a pinned item; a provider that does not report the value never shows it.
        let waiting = Values(isUbiquitous: true, downloadingStatus: .current, isUploaded: false)
        #expect(status(waiting) == .waitingToUpload)
        #expect(status(waiting, pinned: true) == .waitingToUpload)
        #expect(status(Values(isUbiquitous: true, downloadingStatus: .downloaded, isUploaded: false)) == .waitingToUpload)
        #expect(status(Values(isUbiquitous: true, downloadingStatus: .current, isUploaded: nil)) == .downloaded)
        #expect(status(Values(isUbiquitous: true, downloadingStatus: .notDownloaded, isUploaded: false)) == .cloudOnly)
        #expect(status(Values(isUbiquitous: true, isUploaded: false), dataless: true) == .cloudOnly)
        // An error, exclusion, a download or a running upload still wins.
        var waitingFailed = waiting
        waitingFailed.errorMessage = "The network connection was lost."
        #expect(status(waitingFailed) == .error(message: "The network connection was lost."))
        var waitingExcluded = waiting
        waitingExcluded.isExcludedFromSync = true
        #expect(status(waitingExcluded) == .excluded)
        var waitingDownloading = waiting
        waitingDownloading.isDownloading = true
        #expect(status(waitingDownloading) == .downloading(progress: nil))
        var waitingUploading = waiting
        waitingUploading.isUploading = true
        #expect(status(waitingUploading) == .uploading(progress: nil))
    }

    @Test func openingAPlaceholderRequestsTheDownloadOfTheRealFile() throws {
        let item = FileItem(url: URL(filePath: "/tmp/cloud/Report.pdf"), kind: .file, flags: [.dataless], cloudStatus: .cloudOnly)
        let requested = Collector<URL>()
        try LegacyCloudPlaceholder.requestDownload(of: item) { requested.append($0) }
        #expect(requested.values == [URL(filePath: "/tmp/cloud/Report.pdf")])
        #expect(throws: ExplorerError.self) {
            try LegacyCloudPlaceholder.requestDownload(of: item) { _ in throw CocoaError(.fileReadNoPermission) }
        }
    }
}

extension Fixtures {
    /// Runs a tool and ignores failures (optional platform features such as ACLs).
    @discardableResult
    static func runAllowingFailure(_ executable: String, _ arguments: [String]) -> Bool {
        (try? run(executable, arguments)) != nil
    }
}
