import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// PANE-002 … PANE-037, MAC-G020: the navigation tree.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct NavigationTreeModelTests {
    static let standardFolders = ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"]

    private func makeFixture(settings: [String: SettingValue] = [:], configure: @escaping (FakeServices, String) -> Void = { _, _ in }) async throws -> ModelFixture {
        try await ModelFixture.make(settings: settings) { fakes, root in
            for name in Self.standardFolders {
                try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + name, withIntermediateDirectories: true)
            }
            configure(fakes, root)
        }
    }

    private func tree(_ fixture: ModelFixture) async throws -> (WindowModel, NavigationTreeModel) {
        let window = try await fixture.openWindow(at: "Documents")
        let tree = window.navigationTree
        tree.activate()
        await tree.waitUntilReady()
        return (window, tree)
    }

    private func kinds(_ tree: NavigationTreeModel) -> [String] {
        tree.rootNodes.map { node in
            switch node.kind {
            case .separator: "|"
            case .heading(let section): "#" + section.rawValue
            default: "\(node.kind)"
            }
        }
    }

    private func pin(_ tree: NavigationTreeModel, named name: String) throws -> NavigationNode {
        try #require(tree.rootNodes.first { $0.kind == .pin && $0.title == name })
    }

    // MARK: Roots

    @Test func defaultRootsFollowTheWindows11Order() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        #expect(kinds(tree) == ["home", "gallery", "|", "pin", "pin", "pin", "pin", "pin", "pin", "pin", "|", "thisMac", "network", "|", "tags", "trash", "#workspaces", "#servers"])
        #expect(tree.rootNodes.filter { $0.kind == .pin }.dropFirst().map(\.title) == ["Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
        #expect(tree.rootNodes.filter { $0.kind == .pin }.allSatisfy { $0.isPinned && $0.isAvailable })
        #expect(!tree.rootNodes.contains { $0.kind == .libraries || $0.kind == .systemRoot })
    }

    @Test func cloudRootsFollowGalleryInTheirOrder() async throws {
        let fixture = try await makeFixture { fakes, root in
            fakes.cloudRoots.set(roots: [
                .init(path: root + "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs", name: "iCloud Drive"),
                .init(path: root + "/Users/alex/Library/CloudStorage/Dropbox", name: "Dropbox"),
                .init(path: root + "/Users/alex/Library/CloudStorage/OneDrive-Personal", name: "OneDrive \u{2013} Personal"),
            ], iCloudDrive: nil)
        }
        let (_, tree) = try await tree(fixture)
        try await eventuallyOnMain("cloud roots") { tree.rootNodes.contains { $0.kind == .cloudRoot } }
        #expect(tree.rootNodes.prefix(2).map(\.kind) == [.home, .gallery])
        #expect(tree.rootNodes[2..<5].map(\.title) == ["iCloud Drive", "Dropbox", "OneDrive \u{2013} Personal"])
        #expect(tree.rootNodes[2].symbolName == "icloud" && tree.rootNodes[3].symbolName == "cloud")
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowCloudProviders)
        try await fixture.advance(until: "cloud roots hide") { !tree.rootNodes.contains { $0.kind == .cloudRoot } }
    }

    @Test func cloudDomainsAppearAndDisappearLive() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        #expect(!tree.rootNodes.contains { $0.kind == .cloudRoot })
        let storage = fixture.home + "/Library/CloudStorage"
        try await eventuallyOnMain("the CloudStorage folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: storage) > 0 }
        fixture.fakes.cloudRoots.set(roots: [.init(path: storage + "/GoogleDrive-a@b.c", name: "Google Drive \u{2013} a@b.c")], iCloudDrive: nil)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: storage + "/GoogleDrive-a@b.c")]), in: storage)
        try await fixture.advance(until: "the domain appears") { tree.rootNodes.contains { $0.kind == .cloudRoot } }
        fixture.fakes.cloudRoots.set(roots: [], iCloudDrive: nil)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [URL(filePath: storage + "/GoogleDrive-a@b.c")]), in: storage)
        try await fixture.advance(until: "the domain leaves") { !tree.rootNodes.contains { $0.kind == .cloudRoot } }
    }

    @Test func hiddenRootsNeverLeaveDoubleOrOuterSeparators() async throws {
        let keys = [AppSettings.Keys.navigationPaneShowHome, AppSettings.Keys.navigationPaneShowGallery, AppSettings.Keys.navigationPaneShowQuickAccess,
                    AppSettings.Keys.navigationPaneShowThisMac, AppSettings.Keys.navigationPaneShowNetwork, AppSettings.Keys.navigationPaneShowTags,
                    AppSettings.Keys.navigationPaneShowTrash]
        for mask in [0b0000011, 0b0000100, 0b0011000, 0b1100000, 0b0011111, 0b1111011, 0b1110111] {
            var settings: [String: SettingValue] = [:]
            for (index, key) in keys.enumerated() where mask & (1 << index) != 0 { settings[key.name] = .bool(false) }
            let fixture = try await makeFixture(settings: settings)
            let (_, tree) = try await tree(fixture)
            let rows = kinds(tree)
            #expect(rows.first != "|" && rows.last != "|", "mask \(mask): \(rows)")
            #expect(!zip(rows, rows.dropFirst()).contains { $0 == "|" && $1 == "|" }, "mask \(mask): \(rows)")
        }
    }

    @Test func everyVisibilityKeyHidesExactlyItsRoot() async throws {
        let cases: [(SettingKey<Bool>, NavigationNodeKind)] = [
            (AppSettings.Keys.navigationPaneShowHome, .home), (AppSettings.Keys.navigationPaneShowGallery, .gallery),
            (AppSettings.Keys.navigationPaneShowQuickAccess, .pin), (AppSettings.Keys.navigationPaneShowThisMac, .thisMac),
            (AppSettings.Keys.navigationPaneShowNetwork, .network), (AppSettings.Keys.navigationPaneShowTags, .tags),
            (AppSettings.Keys.navigationPaneShowTrash, .trash), (AppSettings.Keys.navigationPaneShowServers, .heading(.servers)),
        ]
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        let before = tree.rootNodes.filter { $0.kind != .separator }.count
        for (key, kind) in cases {
            try await fixture.set(false, for: key)
            try await fixture.advance(until: "\(key.name) hides") { !tree.rootNodes.contains { $0.kind == kind } }
            try await fixture.set(true, for: key)
            try await fixture.advance(until: "\(key.name) returns") { tree.rootNodes.filter { $0.kind != .separator }.count == before }
        }
        #expect(fixture.app.stores.quickAccess.pins.count == 7, "hiding Quick access keeps the pins")
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneShowLibraries)
        try await fixture.advance(until: "libraries show") { tree.rootNodes.contains { $0.kind == .libraries } }
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneShowSystemRoot)
        try await fixture.advance(until: "the system root shows") { tree.rootNodes.contains { $0.kind == .systemRoot } }
    }

    @Test func frequentFoldersNeverBecomeRows() async throws {
        let fixture = try await makeFixture()
        let projects = try fixture.realFolder("Projects")
        for _ in 0..<5 { _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user) }
        let (_, tree) = try await tree(fixture)
        #expect(!tree.rootNodes.contains { $0.title == "Projects" || $0.kind == .frequentFolder })
    }

    @Test func headingsReplaceTheSeparators() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.navigationPaneSectionStyle.name: .string("headings")])
        let (_, tree) = try await tree(fixture)
        #expect(kinds(tree) == ["home", "gallery", "#quickAccess", "#locations", "#tags", "#workspaces", "#servers"])
        #expect(tree.isExpanded("heading:quickAccess"))
        #expect(tree.children(of: "heading:quickAccess").count == 7)
        #expect(tree.children(of: "heading:locations").map(\.kind) == [.thisMac, .network, .trash])
        #expect(LocalizationOverride.withLanguage("de") { NavigationSection.allCases.map(\.title) } == ["Cloud", "Schnellzugriff", "Orte", "Tags", "Arbeitsbereiche", "Server"])
        #expect(LocalizationOverride.withLanguage("en") { NavigationSection.allCases.map(\.title) } == ["Cloud", "Quick access", "Locations", "Tags", "Workspaces", "Servers"])
        tree.collapse("heading:quickAccess")
        #expect(!tree.isExpanded("heading:quickAccess"))
    }

    @Test func homeAndGalleryAreLeavesThatCannotBeChanged() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        let home = try #require(tree.node(NavigationTreeModel.RootID.home))
        #expect(!home.isExpandable && home.location == .home && home.symbolName == "house")
        #expect(!home.capabilities.canRename && !home.capabilities.canCut && !home.capabilities.canMoveToTrash && !home.capabilities.canDrag)
        #expect(home.dropDestination == .refuse)
        let gallery = try #require(tree.node(NavigationTreeModel.RootID.gallery))
        #expect(!gallery.isExpandable && gallery.location == .gallery)
        let german = LocalizationOverride.withLanguage("de") { NavigationTreeModel(app: fixture.app).rootNodes.prefix(2).map(\.title) }
        #expect(german == ["Start", "Katalog"])
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowHome)
        try await fixture.advance(until: "Home hides") { !tree.rootNodes.contains { $0.kind == .home } }
        #expect(tree.node(NavigationTreeModel.RootID.home) == nil)
    }

    @Test func removableDrivesAppearAtTheTopLevelAndUnderThisMac() async throws {
        let fixture = try await makeFixture()
        var image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage)
        image.capacity = VolumeCapacity(total: 2 * 1_073_741_824, available: 1_073_741_824)
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        try await fixture.setVolumes([startup, image])
        let (_, tree) = try await tree(fixture)
        let index = try #require(tree.rootNodes.firstIndex { $0.kind == .thisMac })
        let drive = tree.rootNodes[index + 1]
        #expect(drive.kind == .volume && drive.title == "Installer" && drive.isEjectable && drive.capabilities.canEject)
        guard case .folder(let destination) = drive.dropDestination else {
            Issue.record("a volume takes drops into its root")
            return
        }
        #expect(destination.modelPath == "/Volumes/Installer")
        #expect(LocalizationOverride.withLanguage("de") { tree.ejectAccessibilityLabel(for: drive) } == "„Installer“ auswerfen")
        let tooltip = LocalizationOverride.withLanguage("de") { NavigationTreeModel(app: fixture.app).rootNodes.first { $0.kind == .volume }?.toolTip }
        #expect(tooltip?.hasPrefix("Freier Speicher: 1") == true && tooltip?.contains("Gesamtgröße: 2") == true, "\(tooltip ?? "")")
        await tree.expandAndWait(NavigationTreeModel.RootID.thisMac)
        let children = tree.children(of: NavigationTreeModel.RootID.thisMac)
        #expect(children.prefix(6).map(\.title) == ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"])
        #expect(children.filter { $0.kind == .volume }.map(\.title) == ["Macintosh HD", "Installer"])
        #expect(children.first { $0.title == "Macintosh HD" }?.isEjectable == false)
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneRemovableDrivesAtTopLevel)
        try await fixture.advance(until: "only under This Mac") { !tree.rootNodes.contains { $0.kind == .volume } }
        try await fixture.setVolumes([startup])
        try await fixture.advance(until: "the ejected image leaves This Mac") {
            !tree.children(of: NavigationTreeModel.RootID.thisMac).contains { $0.title == "Installer" }
        }
    }

    /// PANE-008: external drives stand between This Mac and Network, whether they were there at
    /// launch or were connected later, in both section styles.
    @Test(arguments: ["separators", "headings"])
    func externalDrivesStandBetweenThisMacAndNetwork(style: String) async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.navigationPaneSectionStyle.name: .string(style)])
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        let ssd = FakeVolumeEvents.volume(name: "T7", mountPoint: "/Volumes/T7", uuid: "T7", kind: .externalDisk)
        let stick = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick", uuid: "STICK")
        try await fixture.setVolumes([startup, ssd])
        let (_, tree) = try await tree(fixture)
        func rows() -> [String] {
            let nodes = style == "headings" ? tree.children(of: "heading:locations") : tree.rootNodes
            guard let start = nodes.firstIndex(where: { $0.kind == .thisMac }), let end = nodes.firstIndex(where: { $0.kind == .network }), start < end
            else { return [] }
            return nodes[(start + 1)..<end].map(\.title)
        }
        #expect(rows() == ["T7"])
        try await fixture.setVolumes([startup, ssd, stick])
        try await fixture.advance(until: "the connected drive appears") { rows() == ["Stick", "T7"] }
        try await fixture.setVolumes([startup, stick])
        try await fixture.advance(until: "the ejected drive leaves") { rows() == ["Stick"] }
    }

    /// DEV-024: a locked encrypted volume is listed under This Mac with its padlock even while
    /// empty drives are hidden (the default), and opening the node asks for the password.
    @Test func aLockedEncryptedVolumeIsListedUnderThisMacWithItsPadlock() async throws {
        let fixture = try await makeFixture()
        #expect(fixture.app.settings[AppSettings.Keys.viewHideEmptyDrives])
        let startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/", uuid: "BOOT", kind: .startup)
        try await fixture.setVolumes([startup], unmounted: [
            UnmountedDisk(bsdName: "disk5s1", volumeName: "Vault", volumeKind: "apfs", isLockedEncryptedVolume: true),
            UnmountedDisk(bsdName: "disk4s1", volumeName: "CARD", volumeKind: "msdos", isMountable: true),
        ])
        let (window, tree) = try await tree(fixture)
        await tree.expandAndWait(NavigationTreeModel.RootID.thisMac)
        let children = tree.children(of: NavigationTreeModel.RootID.thisMac)
        let vault = try #require(children.first { $0.title == "Vault" })
        #expect(!children.contains { $0.title == "CARD" }, "an empty drive stays hidden")
        #expect(vault.symbolName == ThisMacContents.lockedVolumeSymbolName && vault.location == nil && !vault.isExpandable)
        #expect(vault.status == .notMounted && vault.dropDestination == .refuse && !vault.isEjectable)
        #expect(vault.accessibilityLabel == "Vault, " + ThisMacContents.lockedVolumeText, "VoiceOver reads the name, then Locked")
        var performed: [CommandID] = []
        fixture.app.commands.register(BlockCommandHandler([.driveUnlock]) { id, _ in
            performed.append(id)
            return .performed
        })
        await fixture.app.openIntents.open([vault.item], gesture: .primary, surface: .navigationPane, modifiers: [], in: window.activeTab)
        #expect(performed == [.driveUnlock], "opening the node asks for the password")
    }

    @Test func showAllFoldersRootsTheTreeAtTheDesktop() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.navigationPaneShowAllFolders.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Desktop/Screenshots")
        fixture.fileSystem.addFolder(fixture.home + "/Desktop/.hidden")
        let (_, tree) = try await tree(fixture)
        #expect(kinds(tree) == ["home", "gallery", "|", "pin", "pin", "pin", "pin", "pin", "pin", "pin", "|", "desktopRoot", "#workspaces", "#servers"])
        await tree.expandAndWait(NavigationTreeModel.RootID.desktop)
        let children = tree.children(of: NavigationTreeModel.RootID.desktop)
        #expect(children.map(\.kind) == [.folder, .thisMac, .libraries, .network, .systemSettings, .trash, .folder])
        #expect(children.first?.item.url.modelPath == fixture.home)
        #expect(children.last?.title == "Screenshots", "hidden desktop folders stay hidden")
        let settings = try #require(children.first { $0.kind == .systemSettings })
        #expect(settings.location == nil && VirtualItems.target(of: settings.item) == .openURL(SpecialFolders.systemSettingsURL))
    }

    @Test func theWindows10LayoutStartsWithQuickAccess() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.navigationPaneLayout.name: .string("windows10")])
        let projects = try fixture.realFolder("Projects")
        for _ in 0..<3 { _ = await fixture.app.stores.recentItems.recordFolderVisit(projects, origin: .user) }
        let (_, tree) = try await tree(fixture)
        #expect(kinds(tree) == ["quickAccessGroup", "|", "thisMac", "network", "|", "tags", "trash", "#workspaces", "#servers"])
        #expect(!tree.rootNodes.contains { $0.kind == .home || $0.kind == .gallery || $0.kind == .pin })
        let group = try #require(tree.rootNodes.first)
        #expect(group.location == .home && group.symbolName == "star")
        try await eventuallyOnMain("frequent folders load") {
            tree.expand(group.id)
            return tree.children(of: group.id).contains { $0.kind == .frequentFolder }
        }
        let children = tree.children(of: group.id)
        #expect(children.prefix(6).allSatisfy { $0.kind == .pin && $0.isPinned })
        #expect(children.last?.title == "Projects" && children.last?.isPinned == false)
    }

    // MARK: Children (PANE-018)

    @Test func foldersExpandToTheirSubfoldersInNaturalOrder() async throws {
        let fixture = try await makeFixture()
        for name in ["10", "2", "Alpha"] { fixture.fileSystem.addFolder(fixture.home + "/Documents/" + name) }
        for index in 0..<10 { fixture.fileSystem.addFile(fixture.home + "/Documents/file\(index).txt") }
        fixture.fileSystem.addFile(fixture.home + "/Documents/Tool.app", kind: .package)
        fixture.fileSystem.addFile(fixture.home + "/Documents/Photos Library.photoslibrary", kind: .package)
        fixture.fileSystem.addFile(fixture.home + "/Documents/Archive.zip")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/.git", flags: .hidden)
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        await tree.expandAndWait(documents.id)
        #expect(tree.children(of: documents.id).map(\.title) == ["2", "10", "Alpha", "Archive.zip"])
        #expect(tree.children(of: documents.id).last?.kind == .archive)
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneArchivesAsFolders)
        try await fixture.advance(until: "archives leave") { tree.children(of: documents.id).map(\.title) == ["2", "10", "Alpha"] }
        try await fixture.set(true, for: AppSettings.Keys.viewShowHiddenItems)
        try await fixture.advance(until: "dot folders show") { tree.children(of: documents.id).map(\.title).contains(".git") }
    }

    @Test func criticalMemoryPressureReleasesCollapsedChildrenOnly() async throws {
        // VIEWS-G284: collapsed-but-cached children go; expanded nodes keep theirs.
        let fixture = try await makeFixture()
        for name in ["A", "B"] { fixture.fileSystem.addFolder(fixture.home + "/Documents/" + name) }
        fixture.fileSystem.addFolder(fixture.home + "/Documents/A/Inner")
        fixture.fileSystem.addFolder(fixture.home + "/Desktop/Work")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        let desktop = try pin(tree, named: "Desktop")
        await tree.expandAndWait(documents.id)
        await tree.expandAndWait(desktop.id)
        let folderA = try #require(tree.children(of: documents.id).first { $0.title == "A" })
        await tree.expandAndWait(folderA.id)
        tree.collapse(desktop.id)
        tree.collapse(folderA.id)
        let cached = tree.tree.cachedNodeCount
        #expect(cached >= 3)
        fixture.app.resources.handle(memoryLevel: .critical)
        #expect(tree.tree.cachedNodeCount < cached)
        #expect(tree.children(of: documents.id).map(\.title) == ["A", "B"], "the expanded Documents keeps its children")
        await tree.expandAndWait(desktop.id)
        #expect(tree.children(of: desktop.id).map(\.title) == ["Work"], "a released node lists again when expanded")
        fixture.app.resources.handle(memoryLevel: .normal)
    }

    @Test func foldersWithoutSubfoldersLoseTheirTriangle() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Empty")
        fixture.fileSystem.addFile(fixture.home + "/Documents/Empty/only.txt")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Full")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Full/Child")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        await tree.expandAndWait(documents.id)
        let ids = tree.children(of: documents.id).map(\.id)
        tree.probe(ids)
        try await eventuallyOnMain("probes finish") {
            tree.children(of: documents.id).first { $0.title == "Empty" }?.isExpandable == false
        }
        #expect(tree.children(of: documents.id).first { $0.title == "Full" }?.isExpandable == true)
    }

    @Test func archivesExpandToTheirFolders() async throws {
        let fixture = try await makeFixture { fakes, root in
            let archive = URL(filePath: root + "/Users/alex/Documents/Archive.zip")
            fakes.fileSystem.addFile(archive.modelPath, size: 100)
            fakes.archiveListing.setEntries([ArchiveEntry(path: "docs/a.txt", size: 1), ArchiveEntry(path: "b.txt", size: 1)], of: archive)
        }
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        await tree.expandAndWait(documents.id)
        let archive = try #require(tree.children(of: documents.id).first { $0.kind == .archive })
        #expect(archive.location == .archive(archiveURL: URL(filePath: fixture.home + "/Documents/Archive.zip"), innerPath: ""))
        await tree.expandAndWait(archive.id)
        #expect(tree.children(of: archive.id).map(\.title) == ["docs"])
        #expect(tree.children(of: archive.id).first?.location == .archive(archiveURL: URL(filePath: fixture.home + "/Documents/Archive.zip"), innerPath: "docs"))
    }

    // MARK: Live updates (PANE-037)

    @Test func expandedFoldersFollowCreationAndRenames() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Old")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        await tree.expandAndWait(documents.id)
        var changes: [NavigationTreeChange] = []
        let token = tree.addObserver { changes.append($0) }
        try await eventuallyOnMain("watching") { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        fixture.fileSystem.move(fixture.home + "/Documents/Old", to: fixture.home + "/Documents/New")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [fixture.url("Documents/New")], removed: [fixture.url("Documents/Old")]),
                                          in: fixture.home + "/Documents")
        try await fixture.advance(until: "the rename arrives") { tree.children(of: documents.id).map(\.title) == ["New"] }
        let renames = changes.compactMap { change -> [NavigationRename]? in
            if case .children(let parent, let renamed) = change, parent == documents.id, !renamed.isEmpty { return renamed }
            return nil
        }.flatMap { $0 }
        #expect(renames == [NavigationRename(from: documents.id + "/Old", to: documents.id + "/New")])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Later")
        tree.refresh()
        try await eventuallyOnMain("refresh re-lists") { tree.children(of: documents.id).map(\.title) == ["Later", "New"] }
        token.cancel()
    }

    @Test func aCloudOnlyFolderIsLoadedOnlyWhenItIsExpandedByHand() async throws {
        let fixture = try await makeFixture()
        let path = fixture.home + "/Documents/Cloud"
        fixture.fileSystem.addCloudOnlyFolder(path)
        fixture.fileSystem.addFolder(path + "/Inner")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        await tree.expandAndWait(documents.id)
        let cloud = documents.id + "/Cloud"
        // The way a tab's saved expansion and Expand to Open Folder expand: the row collapses again.
        await tree.expandAndWait(cloud)
        #expect(!tree.isExpanded(cloud))
        #expect(tree.node(cloud)?.isExpandable == true)
        #expect(fixture.fileSystem.isCloudOnly(path))
        tree.expand(cloud)
        try await eventuallyOnMain("the listing is loaded") { tree.children(of: cloud).map(\.title) == ["Inner"] }
        #expect(tree.isExpanded(cloud))
        #expect(fixture.fileSystem.loadedCloudFolderPaths == [path])
    }

    @Test func pinsAddedInOneWindowAppearInEveryWindow() async throws {
        let fixture = try await makeFixture()
        let (_, first) = try await tree(fixture)
        let second = await fixture.app.openWindow(at: fixture.location("Downloads")).navigationTree
        second.activate()
        await second.waitUntilReady()
        let projects = try fixture.realFolder("Projects")
        _ = await fixture.app.stores.quickAccess.pin(projects)
        try await eventuallyOnMain("both windows show the pin") {
            first.rootNodes.contains { $0.title == "Projects" } && second.rootNodes.contains { $0.title == "Projects" }
        }
    }

    @Test func missingPinsStayDimmedWithTheirPath() async throws {
        let fixture = try await makeFixture()
        let gone = try fixture.realFolder("Temporary")
        _ = await fixture.app.stores.quickAccess.pin(gone)
        try FileManager.default.removeItem(at: gone)
        let (_, tree) = try await tree(fixture)
        let node = try #require(tree.rootNodes.first { $0.kind == .pin && !$0.isAvailable })
        #expect(node.toolTip == gone.modelPath && !node.isExpandable && node.capabilities.canUnpin && !node.capabilities.canPaste)
        #expect(LocalizationOverride.withLanguage("en") { node.accessibilityLabel }.hasPrefix("Temporary"))
    }

    // MARK: Tags, Trash, Network

    @Test func theTagsGroupListsSidebarTagsRecentTagsAndAllTags() async throws {
        let fixture = try await makeFixture()
        _ = fixture.app.stores.tags.add("Rot", color: .red)
        _ = fixture.app.stores.tags.add("Work", showInSidebar: false)
        fixture.app.stores.tags.recordUsage(of: ["Work"])
        let (_, tree) = try await tree(fixture)
        await tree.expandAndWait(NavigationTreeModel.RootID.tags)
        let rows = tree.children(of: NavigationTreeModel.RootID.tags)
        #expect(rows.map(\.title).first == "Rot" || rows.map(\.title).contains("Rot"))
        let red = try #require(rows.first { $0.title == "Rot" })
        #expect(red.tagColor == .red && red.location == .tag(TagRef(name: "Rot")) && red.dropDestination == .tag(TagRef(name: "Rot")))
        #expect(rows.contains { $0.title == "Work" && $0.id.contains("recentTag:") })
        #expect(rows.last?.kind == .allTags && rows.last?.location == .allTags)
        #expect(LocalizationOverride.withLanguage("de") { loc("navigationPane.allTags") } == "Alle Tags\u{00A0}…")
        try await fixture.set(false, for: AppSettings.Keys.navigationPaneShowRecentTags)
        try await fixture.advance(until: "recent tags hide") { !tree.children(of: NavigationTreeModel.RootID.tags).contains { $0.title == "Work" } }
    }

    @Test func theTrashNodeTakesDropsAndShowsItsState() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        let trash = try #require(tree.node(NavigationTreeModel.RootID.trash))
        #expect(trash.dropDestination == .trash && trash.symbolName == "trash" && trash.location == .trash)
        #expect(trash.capabilities.canPin && !trash.capabilities.canRename)
    }

    @Test func networkExpandsToHostsAndHostsToShares() async throws {
        let fixture = try await makeFixture()
        fixture.fakes.networkBrowser.setHosts([DiscoveredHost(id: "nas", name: "NAS", category: .computer, symbolName: "server.rack", hostNames: ["nas.local"])])
        fixture.fakes.shareLister.setShares([NetworkShare(name: "Public", kind: .disk)], for: "nas.local")
        let (_, tree) = try await tree(fixture)
        tree.expand(NavigationTreeModel.RootID.network)
        try await eventuallyOnMain("hosts") { tree.children(of: NavigationTreeModel.RootID.network).count == 1 }
        try await eventuallyOnMain("browsing starts") { fixture.fakes.networkBrowser.receivedCalls.contains("start") }
        let host = try #require(tree.children(of: NavigationTreeModel.RootID.network).first)
        #expect(host.kind == .networkHost && host.title == "NAS")
        await tree.expandAndWait(host.id)
        try await eventuallyOnMain("shares") { tree.children(of: host.id).map(\.title) == ["Public"] }
        tree.collapse(NavigationTreeModel.RootID.network)
        try await eventuallyOnMain("browsing stops") { fixture.fakes.networkBrowser.receivedCalls.contains("stop") }
    }

    // MARK: Expansion, reveal, drags, pins

    @Test func expandToOpenFolderSelectsThePinOrWalksThisMac() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Projects")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Projects/2026")
        try await fixture.setVolumes([FakeVolumeEvents.volume(name: "Data", mountPoint: fixture.root, uuid: "DATA", kind: .externalDisk)])
        fixture.fileSystem.addFolder(fixture.root + "/Users")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        #expect(await tree.follow(fixture.location("Documents/Projects/2026")) == nil, "off: the tree keeps its expansion")
        #expect(tree.expandedIDs.isEmpty || !tree.expandedIDs.contains(documents.id))
        #expect(await tree.reveal(fixture.location("Documents")) == documents.id, "a pinned folder selects its pin")
        try await fixture.set(true, for: AppSettings.Keys.navigationPaneExpandToOpenFolder)
        let target = try #require(await tree.follow(fixture.location("Documents/Projects/2026")))
        #expect(tree.node(target)?.item.url.modelPath == fixture.home + "/Documents/Projects/2026")
        #expect(target.hasPrefix(NavigationTreeModel.RootID.thisMac))
        var ancestor = tree.parentID(of: target)
        while let id = ancestor {
            #expect(tree.isExpanded(id))
            ancestor = tree.parentID(of: id)
        }
        #expect(tree.visibleNodeID(for: fixture.location("Documents/Projects/2026")) != nil)
        #expect(await tree.reveal(.trash) == NavigationTreeModel.RootID.trash)
        #expect(await tree.reveal(.home) == NavigationTreeModel.RootID.home)
    }

    @Test func dragExpandedNodesCollapseAfterTheDrag() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        let (_, tree) = try await tree(fixture)
        let documents = try pin(tree, named: "Documents")
        let downloads = try pin(tree, named: "Downloads")
        tree.expand(downloads.id)
        tree.expandForDrag(documents.id)
        tree.expandForDrag(downloads.id)
        #expect(tree.isExpanded(documents.id))
        tree.endDrag()
        #expect(!tree.isExpanded(documents.id))
        #expect(tree.isExpanded(downloads.id), "nodes expanded before the drag stay expanded")
    }

    @Test func pinsAreInsertedAndReorderedInTheirArea() async throws {
        let fixture = try await makeFixture()
        let (_, tree) = try await tree(fixture)
        let first = try #require(tree.rootNodes.firstIndex { $0.kind == .pin })
        #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first) == 0)
        #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first + 7) == 7)
        #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first - 1) == nil)
        #expect(tree.pinInsertionIndex(parentID: nil, childIndex: first + 8) == nil)
        #expect(tree.pinInsertionIndex(parentID: NavigationTreeModel.RootID.thisMac, childIndex: 0) == nil)
        let projects = try fixture.realFolder("Projects")
        await tree.pinFolders([projects], at: 1)
        try await eventuallyOnMain("inserted") { tree.rootNodes.filter { $0.kind == .pin }.dropFirst().map(\.title).prefix(1) == ["Projects"] }
        let movies = try pin(tree, named: "Movies")
        tree.movePin(try #require(movies.pinID), to: 0)
        try await eventuallyOnMain("moved") { tree.rootNodes.first { $0.kind == .pin }?.title == "Movies" }
    }

    @Test func eachTabKeepsItsOwnExpansion() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Sub")
        let (window, tree) = try await tree(fixture)
        let first = try #require(window.activeTab)
        let documents = try pin(tree, named: "Documents")
        tree.expand(documents.id)
        #expect(first.navigationPaneExpansion.contains(documents.id))
        let second = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(second)
        tree.collapse(documents.id)
        #expect(!second.navigationPaneExpansion.contains(documents.id))
        window.select(first)
        try await eventuallyOnMain("the first tab's expansion returns") { tree.isExpanded(documents.id) }
    }
}
