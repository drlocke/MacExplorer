import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// PathInfo: true case (NAV-004), traverse-only folders (NAV-G024), firmlinks (NAV-008),
/// volumes, same-volume test, packages.
struct PathInfoTests {
    let info = PathInfo()

    // MARK: NAV-004

    @Test func typedPathsGetTheOnDiskCase() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Documents/Report Final.PDF")
        let typed = directory.url.path + "/documents/report final.pdf"
        #expect(try info.canonicalCasePath(typed) == directory.url.path + "/Documents/Report Final.PDF")
        #expect(try info.canonicalCasePath("/users") == "/Users")
        #expect(try info.canonicalCasePath("/") == "/")
        #expect(try info.canonicalCasePath(directory.url.path + "/./Documents/../documents") == directory.url.path + "/Documents")
    }

    @Test func symlinkComponentsKeepTheirLinkName() throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Real/Inner")
        try directory.createSymlink("MyLink", to: "Real")
        #expect(try info.canonicalCasePath(directory.url.path + "/mylink/inner") == directory.url.path + "/MyLink/Inner")
    }

    @Test func missingComponentsFailWithNotFound() throws {
        let directory = try TemporaryDirectory()
        do {
            _ = try info.canonicalCasePath(directory.url.path + "/nothing/here")
            Issue.record("Missing paths must fail")
        } catch {
            #expect(error.kind == .notFound)
        }
    }

    // MARK: NAV-G024

    @Test func traverseOnlyAncestorsDoNotPreventResolution() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("t/known/file.txt", contents: "x")
        let traverse = directory.url("t")
        TestFiles.chmod(traverse, 0o100)
        defer { TestFiles.chmod(traverse, 0o755) }
        #expect(try info.canonicalCasePath(directory.url.path + "/t/KNOWN/FILE.TXT") == directory.url.path + "/t/known/file.txt")
        #expect(info.childExists(named: "known", inFolder: traverse))
        #expect(!info.childExists(named: "kno", inFolder: traverse))
        #expect(try FolderAccessClass.classify(folderAtPath: traverse.path) == .traverseOnly)
        // The breadcrumb reads the segment's attributes with search permission alone.
        let segment = try FileItemFactory().item(at: traverse, details: [])
        #expect(segment.name == "t")
        #expect(segment.kind == .folder)
        #expect(LocalizationOverride.withLanguage("en") { ListingBatch.contentsNotVisibleText } == "Contents not visible")
        #expect(LocalizationOverride.withLanguage("de") { ListingBatch.contentsNotVisibleText } == "Inhalt nicht sichtbar")
    }

    @Test func missingSearchPermissionNamesTheAncestor() throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("closed/inner/file.txt")
        let closed = directory.url("closed")
        TestFiles.chmod(closed, 0o600)
        defer { TestFiles.chmod(closed, 0o755) }
        do {
            _ = try info.canonicalCasePath(closed.path + "/inner/file.txt")
            Issue.record("Missing x must fail")
        } catch {
            #expect(error.kind == .accessDenied)
            #expect(error.url?.path == closed.path)
        }
        #expect(PathInfo.firstUnsearchableAncestor(of: closed.path + "/inner/file.txt") == closed.path)
    }

    // MARK: NAV-008

    @Test func firmlinkedSystemPathsBecomeUserFacing() {
        let table = FirmlinkTable.current
        #expect(info.userFacingPath("/System/Volumes/Data/Users/alex") == "/Users/alex")
        #expect(info.userFacingPath("/System/Volumes/Data/Applications/Safari.app") == "/Applications/Safari.app")
        #expect(info.userFacingPath("/System/Volumes/Data") == "/System/Volumes/Data")
        #expect(info.userFacingPath("/System/Volumes/Data/private/tmp/x") == "/private/tmp/x")
        #expect(info.userFacingPath("/System/Volumes/Data/SomethingElse") == "/System/Volumes/Data/SomethingElse")
        #expect(info.userFacingPath("/tmp") == "/tmp")
        #expect(table.entries.contains { $0.linkPath == "/Users" && $0.dataRelativePath == "Users" })
    }

    @Test func tmpVarAndEtcCompareEqualToPrivate() {
        #expect(info.comparisonPath("/private/tmp/x") == "/tmp/x")
        #expect(info.comparisonPath("/tmp/x") == "/tmp/x")
        #expect(info.comparisonPath("/private/var/folders") == "/var/folders")
        #expect(info.comparisonPath("/private/etc/hosts") == "/etc/hosts")
        #expect(info.comparisonPath("/System/Volumes/Data/private/tmp") == "/tmp")
        #expect(info.comparisonPath("/privateX/tmp") == "/privateX/tmp")
        #expect(info.isSameItem(URL(filePath: "/tmp"), URL(filePath: "/private/tmp")))
    }

    @Test func firmlinkFileParsing() throws {
        let table = FirmlinkTable(fileContents: "/Users\tUsers\n/usr/local\tusr/local\n\nbroken line\n/Applications\tApplications\n")
        #expect(table.entries.count == 3)
        #expect(table.userFacingPath("/System/Volumes/Data/usr/local/bin") == "/usr/local/bin")
        #expect(table.userFacingPath("/System/Volumes/Data/UsersX") == "/System/Volumes/Data/UsersX")
        let directory = try TemporaryDirectory()
        #expect(FirmlinkTable.load(from: directory.url("missing")) == .builtIn)
        let empty = try directory.createFile("firmlinks", contents: "")
        #expect(FirmlinkTable.load(from: empty) == .builtIn)
    }

    // MARK: Volumes

    @Test func startupVolumeFacts() throws {
        let directory = try TemporaryDirectory()
        let volume = try info.volumeInfo(for: directory.url)
        #expect(volume.mountPoint.path == "/")
        #expect(volume.isLocal)
        #expect(!volume.isReadOnly)
        #expect(volume.fileSystemType == "apfs")
        #expect(volume.volumeClass == .localFast)
        #expect(volume.maximumNameLength == 255)
        #expect(volume.volumeUUID != nil)
        #expect(!volume.name.isEmpty)
        let capacity = try info.capacity(of: directory.url)
        #expect(capacity.total > 0)
        #expect(capacity.available > 0)
        #expect(try info.volumeRoot(for: directory.url).path == "/")
        #expect(try info.volumeInfo(for: directory.url("does/not/exist")).mountPoint.path == "/")
    }

    @Test func sameVolumeAndItemIdentity() throws {
        let directory = try TemporaryDirectory()
        let a = try directory.createFile("a.txt")
        let b = try directory.createFile("b.txt")
        #expect(try info.isSameVolume(a, b))
        #expect(try info.isSameVolume(a, directory.url("new/destination")))
        #expect(!info.isSameItem(a, b))
        #expect(info.isSameItem(a, directory.url("./a.txt")))
        let volumes = try info.isSameVolume(a, URL(filePath: "/dev"))
        #expect(!volumes)
    }

    @Test func packagesAreRecognized() throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("App.app/Contents")
        try directory.createFolder("Doc.rtfd")
        try directory.createFolder("Plain")
        let bundled = try directory.createFolder("Custom")
        var info32 = [UInt8](repeating: 0, count: 32)
        info32[8] = 0x20 // kHasBundle
        try TestFiles.setFinderInfo(info32, at: bundled)
        #expect(info.isPackage(directory.url("App.app")))
        #expect(info.isPackage(directory.url("Doc.rtfd")))
        #expect(!info.isPackage(directory.url("Plain")))
        #expect(info.isPackage(bundled))
        #expect(!info.isPackage(try directory.createFile("file.app")))
    }

    @Test func nearestExistingAncestor() throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("a/b")
        #expect(info.nearestExistingAncestor(of: directory.url("a/b/c/d")).path == directory.url("a/b").path)
        #expect(info.nearestExistingAncestor(of: URL(filePath: "/nonexistent/x")).path == "/")
    }

    @Test func volumeClassification() {
        #expect(VolumeClassifier.volumeClass(fileSystemType: "apfs", isLocal: true) == .localFast)
        #expect(VolumeClassifier.volumeClass(fileSystemType: "apfs", isLocal: true, isRotational: true) == .localRotational)
        #expect(VolumeClassifier.volumeClass(fileSystemType: "exfat", isLocal: true) == .localSlow)
        #expect(VolumeClassifier.volumeClass(fileSystemType: "msdos", isLocal: true) == .localSlow)
        #expect(VolumeClassifier.volumeClass(fileSystemType: "smbfs", isLocal: false) == .network)
        #expect(VolumeClassifier.volumeClass(fileSystemType: "apfs", isLocal: true, isCloud: true) == .cloud)
        #expect(VolumeClassifier.usesNetworkPolicy(fileSystemType: "exfat", isLocal: true))
        #expect(!VolumeClassifier.usesNetworkPolicy(fileSystemType: "hfs", isLocal: true))
        #expect(VolumeClassifier.changeNotificationMechanism(fileSystemType: "smbfs", isLocal: false) == .vnodeEvents)
        #expect(VolumeClassifier.changeNotificationMechanism(fileSystemType: "nfs", isLocal: false) == .polling)
        #expect(VolumeClassifier.changeNotificationMechanism(fileSystemType: "webdav", isLocal: false) == .polling)
        #expect(VolumeClassifier.changeNotificationMechanism(fileSystemType: "apfs", isLocal: true) == .fileSystemEvents)
        let mounted = VolumeClassifier.mountedVolumes()
        #expect(mounted.contains { $0.mountPoint == "/" })
        #expect(mounted.contains { $0.mountPoint == "/System/Volumes/Data" })
    }

    static let canAttachImages = TestFiles.toolExists("/usr/bin/hdiutil")

    @Test(.enabled(if: PathInfoTests.canAttachImages))
    func caseSensitiveVolumesUseTheExactCaseOrAUniqueMatch() throws {
        guard let image = DiskImage.make(fileSystem: "Case-sensitive APFS", sizeMB: 32, volumeName: "CASE") else { return }
        let root = image.mountPoint.path
        for name in ["a", "A", "Foo", "FOO", "Only"] { #expect(mkdir(root + "/" + name, 0o755) == 0, "\(name)") }
        #expect(try info.volumeInfo(for: image.mountPoint).isCaseSensitive)
        // The exact case wins.
        #expect(try info.canonicalCasePath(root + "/a") == root + "/a")
        #expect(try info.canonicalCasePath(root + "/A") == root + "/A")
        // A unique case-insensitive match is used.
        #expect(try info.canonicalCasePath(root + "/ONLY") == root + "/Only")
        // Two case-insensitive matches without an exact one: the can't-find error (NAV-052).
        do {
            _ = try info.canonicalCasePath(root + "/foo")
            Issue.record("An ambiguous name must not resolve")
        } catch {
            #expect(error.kind == .notFound)
        }
        #expect(image.detach())
    }

    @Test func descriptorLimits() {
        let current = DescriptorLimit.current()
        #expect(current != nil)
        #expect(DescriptorLimit.openDescriptorCount() > 0)
        // Other tests open descriptors in parallel, so the check looks for this one.
        let descriptor = open("/dev/null", O_RDONLY)
        #expect(DescriptorLimit.openDescriptors().contains(descriptor))
        close(descriptor)
        // Raising never lowers the limit and never exceeds the hard limit.
        let soft = DescriptorLimit.raiseSoftLimit(to: current?.soft ?? 256)
        #expect(soft >= current?.soft ?? 0)
        #expect(soft <= current?.hard ?? rlim_t.max)
    }
}
