import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// VIEWS-G232, VIEWS-G233, PANE-018: the lazily loaded folder hierarchy.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct DirectoryTreeTests {
    private final class Harness {
        let fileSystem = FakeFileSystem()
        let watcher = FakeFolderWatcher()
        let scheduler = ManualScheduler()
        var polled: Set<String> = []
        lazy var tree = DirectoryTree(lister: fileSystem, watcher: watcher, subfolders: FakeSubfolderProbe(fileSystem: fileSystem), archives: nil,
                                      scheduler: scheduler, options: DirectoryTreeOptions(watchLimit: 2),
                                      usesPolling: { [unowned self] url in self.polled.contains(url.modelPath) })

        init() {
            fileSystem.addFolder("/data")
        }
    }

    @Test func childrenAreFilteredAndNaturallySorted() {
        let items = [
            FileItem(url: URL(filePath: "/d/10", directoryHint: .isDirectory), kind: .folder),
            FileItem(url: URL(filePath: "/d/2", directoryHint: .isDirectory), kind: .folder),
            FileItem(url: URL(filePath: "/d/.hidden", directoryHint: .isDirectory), kind: .folder, flags: .hidden),
            FileItem(url: URL(filePath: "/d/System", directoryHint: .isDirectory), kind: .folder, flags: .system),
            FileItem(url: URL(filePath: "/d/App.app"), kind: .package, flags: .package),
            FileItem(url: URL(filePath: "/d/a.zip"), kind: .file),
            FileItem(url: URL(filePath: "/d/b.txt"), kind: .file),
            FileItem(url: URL(filePath: "/d/link"), kind: .symlink, flags: .linkTargetIsDirectory),
        ]
        let entries = DirectoryTree.entries(for: items, options: DirectoryTreeOptions())
        #expect(entries.map(\.item.name) == ["2", "10", "a.zip", "link"])
        #expect(entries.first { $0.item.name == "a.zip" }?.key == .archive("/d/a.zip", inner: ""))
        let noArchives = DirectoryTree.entries(for: items, options: DirectoryTreeOptions(includesArchives: false))
        #expect(!noArchives.contains { $0.item.name == "a.zip" })
        let hidden = DirectoryTree.entries(for: items, options: DirectoryTreeOptions(showsHiddenItems: true))
        #expect(hidden.map(\.item.name).contains(".hidden") && hidden.map(\.item.name).contains("System"))
        let everything = DirectoryTree.entries(for: items, options: DirectoryTreeOptions(foldersOnly: false))
        #expect(everything.map(\.item.name).contains("b.txt") && everything.map(\.item.name).contains("App.app"))
    }

    // MARK: Automounter triggers (an unanswered auto_home map blocks every open of /home)

    @Test func automountTriggersAreNeverProbedListedOrWatched() async throws {
        await Task.yield()
        let fileSystem = FakeFileSystem()
        let watcher = FakeFolderWatcher()
        let probe = FakeSubfolderProbe(fileSystem: fileSystem)
        fileSystem.addFolder("/Users/alex")
        fileSystem.addFile("/home", kind: .symlink, flags: [.linkTargetIsDirectory, .hidden])
        fileSystem.addFolder("/System/Volumes/Data/home/alex")
        fileSystem.addFolder("/net/server")
        fileSystem.addFolder("/mnt/auto/share")
        fileSystem.addFolder("/mnt/local/data")
        let options = DirectoryTreeOptions(includesArchives: false, showsHiddenItems: true)
        let tree = DirectoryTree(lister: fileSystem, watcher: watcher, subfolders: probe, archives: nil, scheduler: ManualScheduler(),
                                 options: options, automountTriggers: AutomountTriggers(autofsMountPoints: ["/mnt/auto"]))
        defer { tree.tearDown() }
        let triggers = ["/home", "/net", "/mnt/auto", "/System/Volumes/Data/home"]
        func isTrigger(_ path: String) -> Bool { triggers.contains { path == $0 || path.hasPrefix($0 + "/") } }

        // The root lists; its triggers are folders without subfolders (no disclosure triangle).
        let root = DirectoryTreeKey.folder(URL(filePath: "/", directoryHint: .isDirectory))
        tree.expand(root)
        await tree.waitUntilLoaded(root)
        let children = Dictionary(uniqueKeysWithValues: tree.children(of: root).map { ($0.item.name, $0) })
        #expect(children["home"]?.isExpandable == false)
        #expect(children["net"]?.isExpandable == false)
        #expect(children["Users"]?.isExpandable == true)
        #expect(children["mnt"]?.isExpandable == true)
        let mnt = DirectoryTreeKey.folder(URL(filePath: "/mnt", directoryHint: .isDirectory))
        tree.expand(mnt)
        await tree.waitUntilLoaded(mnt)
        #expect(tree.children(of: mnt).first { $0.item.name == "auto" }?.isExpandable == false, "an autofs mount point is a trigger too")
        #expect(tree.children(of: mnt).first { $0.item.name == "local" }?.isExpandable == true)

        // Probes answer at once without opening them.
        let keys = triggers.map { DirectoryTreeKey.folder(URL(filePath: $0, directoryHint: .isDirectory)) }
        tree.probe(keys + [DirectoryTreeKey.folder(URL(filePath: "/Users", directoryHint: .isDirectory))])
        try await eventuallyOnMain("the probes answer") { (keys + [.folder(URL(filePath: "/Users"))]).allSatisfy { tree.hasChildren($0) != nil } }
        for key in keys { #expect(tree.hasChildren(key) == false, "\(key)") }
        #expect(tree.hasChildren(.folder(URL(filePath: "/Users"))) == true)

        // Expanding one (a restored expansion) shows it empty, unlisted and unwatched.
        for key in keys {
            tree.expand(key)
            await tree.waitUntilLoaded(key)
            #expect(tree.state(of: key) == .loaded)
            #expect(tree.children(of: key).isEmpty)
        }
        #expect(!fileSystem.listedFolderPaths.contains(where: isTrigger), "\(fileSystem.listedFolderPaths)")
        #expect(!probe.probedFolders.contains(where: isTrigger), "\(probe.probedFolders)")
        for path in triggers { #expect(watcher.contentSubscriptionCount(for: path) == 0, "\(path) is not watched") }
        #expect(AutomountTriggers.isStandardTrigger("/home/alex") && AutomountTriggers.isStandardTrigger("/Network/Servers/nas"))
        #expect(!AutomountTriggers.isStandardTrigger("/homework") && !AutomountTriggers.isStandardTrigger("/Users/alex/home"))
    }

    @Test func probesUseTheBoundedSubfolderProbeBeforeListing() async throws {
        await Task.yield()
        let fileSystem = FakeFileSystem()
        let probe = FakeSubfolderProbe(fileSystem: fileSystem)
        fileSystem.addFolder("/data/WithFolder/Sub")
        fileSystem.addFolder("/data/WithArchive")
        fileSystem.addFile("/data/WithArchive/a.zip")
        fileSystem.addFolder("/data/Empty")
        let tree = DirectoryTree(lister: fileSystem, watcher: FakeFolderWatcher(), subfolders: probe, archives: nil, scheduler: ManualScheduler(),
                                 options: DirectoryTreeOptions(includesArchives: true), automountTriggers: AutomountTriggers(autofsMountPoints: []))
        defer { tree.tearDown() }
        let keys = ["WithFolder", "WithArchive", "Empty"].map { DirectoryTreeKey.folder(URL(filePath: "/data/" + $0, directoryHint: .isDirectory)) }
        tree.probe(keys)
        try await eventuallyOnMain("the probes answer") { keys.allSatisfy { tree.hasChildren($0) != nil } }
        #expect(keys.map { tree.hasChildren($0) } == [true, true, false])
        // A folder with a subfolder is not listed; one without is, because an archive counts.
        #expect(!fileSystem.listedFolderPaths.contains("/data/WithFolder"))
        #expect(fileSystem.listedFolderPaths.contains("/data/WithArchive"))
        #expect(Set(probe.probedFolders) == ["/data/WithFolder", "/data/WithArchive", "/data/Empty"])
    }

    @Test func slowFoldersShowTheLoadingRowAfter150Milliseconds() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/Sub")
        let gate = harness.fileSystem.holdListing(of: "/data")
        let key = DirectoryTreeKey.folder(URL(filePath: "/data"))
        harness.tree.expand(key)
        #expect(harness.tree.state(of: key) == .loading(showsPlaceholder: false))
        harness.scheduler.advance(by: 0.1)
        #expect(harness.tree.state(of: key) == .loading(showsPlaceholder: false))
        harness.scheduler.advance(by: 0.06)
        #expect(harness.tree.state(of: key) == .loading(showsPlaceholder: true))
        #expect(LocalizationOverride.withLanguage("de") { DirectoryTree.loadingText } == "Wird geladen\u{00A0}…")
        gate.open()
        await harness.tree.waitUntilLoaded(key)
        #expect(harness.tree.state(of: key) == .loaded)
        #expect(harness.tree.children(of: key).map(\.item.name) == ["Sub"])
        harness.tree.tearDown()
    }

    @Test func unreadableFoldersShowTheAccessDeniedRow() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/Locked")
        harness.fileSystem.setListingError(ExplorerError(.accessDenied, url: URL(filePath: "/data/Locked")), for: "/data/Locked")
        let key = DirectoryTreeKey.folder(URL(filePath: "/data/Locked"))
        harness.tree.expand(key)
        await harness.tree.waitUntilLoaded(key)
        #expect(harness.tree.state(of: key) == .accessDenied)
        #expect(harness.tree.hasChildren(key) == true, "the row with the message is its child")
        #expect(LocalizationOverride.withLanguage("de") { DirectoryTree.accessDeniedText } == "Du hast keine Berechtigung, den Inhalt anzuzeigen.")
        #expect(LocalizationOverride.withLanguage("en") { DirectoryTree.accessDeniedText } == "You don’t have permission to see its contents.")
        harness.tree.tearDown()
    }

    @Test func changesInExpandedFoldersAreListedAndCollapsedOnesStayQuiet() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/A")
        let key = DirectoryTreeKey.folder(URL(filePath: "/data"))
        var changes: [DirectoryTreeChange] = []
        let token = harness.tree.addObserver { changes.append($0) }
        harness.tree.expand(key)
        await harness.tree.waitUntilLoaded(key)
        try await eventuallyOnMain("watching") { harness.watcher.contentSubscriptionCount(for: "/data") == 1 }
        harness.fileSystem.addFolder("/data/B")
        harness.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: "/data/B")]), in: "/data")
        try await eventuallyOnMain("the change is scheduled") {
            harness.scheduler.advance(by: 0.05)
            return harness.tree.children(of: key).count == 2
        }
        #expect(changes.contains(.children(key, renamed: [])))
        token.cancel()
        harness.tree.tearDown()
    }

    @Test func atMostTheLimitOfWatchersStaysOpenCollapsedFoldersFirst() async throws {
        await Task.yield()
        let harness = Harness()
        for name in ["A", "B", "C"] { harness.fileSystem.addFolder("/data/" + name) }
        let keys = ["A", "B", "C"].map { DirectoryTreeKey.folder(URL(filePath: "/data/" + $0)) }
        harness.tree.expand(keys[0])
        harness.tree.expand(keys[1])
        harness.tree.collapse(keys[0])
        harness.tree.expand(keys[2])
        #expect(harness.tree.watcherCount == 2)
        #expect(!harness.tree.isLoaded(keys[0]), "the oldest collapsed folder is released")
        #expect(harness.tree.isExpanded(keys[1]) && harness.tree.isExpanded(keys[2]))
        harness.tree.tearDown()
    }

    @Test func networkFoldersArePolledWhileExpandedAndActive() async throws {
        await Task.yield()
        let harness = Harness()
        harness.polled = ["/data"]
        let key = DirectoryTreeKey.folder(URL(filePath: "/data"))
        harness.tree.expand(key)
        await harness.tree.waitUntilLoaded(key)
        let before = harness.fileSystem.listedFolderPaths.filter { $0 == "/data" }.count
        harness.scheduler.advance(by: 10.5)
        try await eventuallyOnMain("polled") { harness.fileSystem.listedFolderPaths.filter { $0 == "/data" }.count > before }
        harness.tree.setActive(false)
        let paused = harness.fileSystem.listedFolderPaths.filter { $0 == "/data" }.count
        harness.scheduler.advance(by: 30)
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.fileSystem.listedFolderPaths.filter { $0 == "/data" }.count == paused, "hidden trees do not poll")
        harness.tree.tearDown()
    }

    @Test func probesDecideTheDisclosureTriangles() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/Empty")
        harness.fileSystem.addFile("/data/Empty/x.txt")
        harness.fileSystem.addFolder("/data/Full")
        harness.fileSystem.addFolder("/data/Full/Child")
        let empty = DirectoryTreeKey.folder(URL(filePath: "/data/Empty"))
        let full = DirectoryTreeKey.folder(URL(filePath: "/data/Full"))
        #expect(harness.tree.hasChildren(empty) == nil)
        harness.tree.probe([empty, full])
        try await eventuallyOnMain("probes") { harness.tree.hasChildren(empty) != nil && harness.tree.hasChildren(full) != nil }
        #expect(harness.tree.hasChildren(empty) == false && harness.tree.hasChildren(full) == true)
        harness.tree.tearDown()
    }

    @Test func recursiveExpansionStopsAtItsLimits() async throws {
        await Task.yield()
        let harness = Harness()
        var path = "/data"
        for level in 0..<20 {
            path += "/L\(level)"
            harness.fileSystem.addFolder(path)
        }
        let root = DirectoryTreeKey.folder(URL(filePath: "/data"))
        let deep = await harness.tree.expandRecursively(from: root)
        #expect(deep.expanded.count == 16, "at most 16 levels")
        #expect(!deep.reachedLimit && !deep.wasCancelled)
        let wide = Harness()
        for index in 0..<30 { wide.fileSystem.addFolder("/data/F\(index)") }
        let limited = await wide.tree.expandRecursively(from: root, rowLimit: 10)
        #expect(limited.reachedLimit && limited.rowCount >= 10)
        #expect(LocalizationOverride.withLanguage("en") { limited.limitMessage } == "Expanded 30 items. Press ⌥→ again to continue.")
        #expect(LocalizationOverride.withLanguage("de") { limited.limitMessage } == "30 Objekte erweitert. Drücke ⌥→ erneut, um fortzufahren.")
        harness.tree.tearDown()
        wide.tree.tearDown()
    }

    @Test func recursiveExpansionSkipsLinksAndOtherVolumes() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/Real")
        harness.fileSystem.addFolder("/data/Real/Inner")
        harness.fileSystem.add(FileItem(url: URL(filePath: "/data/Link"), kind: .symlink, flags: .linkTargetIsDirectory))
        harness.fileSystem.addFolder("/data/Mount", flags: .mountPoint)
        harness.fileSystem.addFolder("/data/Mount/Inside")
        let result = await harness.tree.expandRecursively(from: .folder(URL(filePath: "/data")))
        let expanded = Set(result.expanded)
        #expect(expanded.contains(.folder(URL(filePath: "/data/Real"))))
        #expect(!expanded.contains(.folder(URL(filePath: "/data/Link"))))
        #expect(!expanded.contains(.folder(URL(filePath: "/data/Mount"))))
        harness.tree.tearDown()
    }

    // MARK: Folders that are only in the cloud (DEV-067)

    @Test func onlyAnExpansionByTheUserLoadsACloudOnlyFolder() async throws {
        await Task.yield()
        let harness = Harness()
        let fileSystem = harness.fileSystem
        fileSystem.addCloudOnlyFolder("/data/Cloud")
        fileSystem.addCloudOnlyFolder("/data/Cloud/Deep")
        let tree = harness.tree
        defer { tree.tearDown() }
        let root = DirectoryTreeKey.folder(URL(filePath: "/data"))
        let cloud = DirectoryTreeKey.folder(URL(filePath: "/data/Cloud"))
        tree.expand(root)
        await tree.waitUntilLoaded(root)
        tree.probe([cloud])
        try await eventuallyOnMain("the probe answers") { tree.hasChildren(cloud) != nil }
        #expect(tree.hasChildren(cloud) == true, "the triangle offers to load the folder")

        // A restored or revealed expansion.
        tree.expand(cloud)
        await tree.waitUntilLoaded(cloud)
        #expect(tree.state(of: cloud) == .cloudOnly)
        #expect(!tree.isLoaded(cloud) && tree.hasChildren(cloud) == true)
        #expect(fileSystem.loadedCloudFolderPaths.isEmpty)

        tree.collapse(cloud)
        tree.expand(cloud, loadsCloudOnly: true)
        await tree.waitUntilLoaded(cloud)
        #expect(tree.state(of: cloud) == .loaded)
        #expect(tree.children(of: cloud).map(\.item.name) == ["Deep"])
        #expect(fileSystem.loadedCloudFolderPaths == ["/data/Cloud"])
    }

    @Test func aListingProbeKeepsTheTriangleOfACloudOnlyFolder() async throws {
        await Task.yield()
        let fileSystem = FakeFileSystem()
        fileSystem.addCloudOnlyFolder("/data/Cloud")
        let tree = DirectoryTree(lister: fileSystem, watcher: FakeFolderWatcher(), subfolders: nil, archives: nil, scheduler: ManualScheduler())
        defer { tree.tearDown() }
        let cloud = DirectoryTreeKey.folder(URL(filePath: "/data/Cloud"))
        tree.probe([cloud])
        try await eventuallyOnMain("the probe answers") { tree.hasChildren(cloud) != nil }
        #expect(tree.hasChildren(cloud) == true)
        #expect(fileSystem.isCloudOnly("/data/Cloud"))
    }

    @Test func recursiveExpansionLoadsOnlyTheFolderItStartsAt() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addCloudOnlyFolder("/data/Cloud")
        harness.fileSystem.addFolder("/data/Cloud/Here")
        harness.fileSystem.addCloudOnlyFolder("/data/Cloud/Deep")
        harness.fileSystem.addFolder("/data/Cloud/Deep/Deeper")
        let cloud = DirectoryTreeKey.folder(URL(filePath: "/data/Cloud"))
        let result = await harness.tree.expandRecursively(from: cloud)
        #expect(Set(result.expanded) == [cloud, .folder(URL(filePath: "/data/Cloud/Here"))])
        #expect(harness.fileSystem.loadedCloudFolderPaths == ["/data/Cloud"])
        harness.tree.tearDown()
    }

    @Test func cancellingARecursiveExpansionStopsIt() async throws {
        await Task.yield()
        let harness = Harness()
        harness.fileSystem.addFolder("/data/A")
        let gate = harness.fileSystem.holdListing(of: "/data/A")
        harness.fileSystem.addFolder("/data/A/B")
        let task = Task { await harness.tree.expandRecursively(from: .folder(URL(filePath: "/data"))) }
        try await eventuallyOnMain("waiting on A") { harness.tree.isExpanded(.folder(URL(filePath: "/data/A"))) }
        task.cancel()
        gate.open()
        let result = await task.value
        #expect(result.wasCancelled || !result.expanded.contains(.folder(URL(filePath: "/data/A/B"))))
        harness.tree.tearDown()
    }
}
