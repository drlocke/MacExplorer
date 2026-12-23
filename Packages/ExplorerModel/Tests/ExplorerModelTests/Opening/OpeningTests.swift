import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct OpenIntentResolverTests {
    private func folder(_ fixture: ModelFixture, _ name: String) -> FileItem { FileItem.folder(fixture.home + "/" + name) }

    // MARK: TAB-032, TAB-033

    @Test func foldersFollowBrowseFoldersOnlyInTheItemList() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.openIntents
        let documents = folder(fixture, "Documents")
        let location = fixture.location("Documents")
        #expect(resolver.intent(for: documents, gesture: .primary) == .navigate(location, selecting: []))
        #expect(resolver.intent(for: documents, gesture: .optionCommandDoubleClick) == .newWindow(location, selecting: []))
        try await fixture.set(.newTab, for: AppSettings.Keys.generalBrowseFolders)
        #expect(resolver.intent(for: documents, gesture: .primary) == .newTab(location, activate: true, selecting: []))
        #expect(resolver.intent(for: documents, gesture: .optionCommandDoubleClick) == .navigate(location, selecting: []))
        #expect(resolver.intent(for: documents, gesture: .primary, surface: .navigationPane) == .navigate(location, selecting: []))
        #expect(resolver.intent(for: location, gesture: .primary, surface: .breadcrumb) == .navigate(location, selecting: []))
        try await fixture.set(.newWindow, for: AppSettings.Keys.generalBrowseFolders)
        #expect(resolver.intent(for: documents, gesture: .primary, surface: .homeTile) == .newWindow(location, selecting: []))
        #expect(resolver.intent(for: location, gesture: .openInNewWindow) == .newWindow(location, selecting: []))
    }

    // MARK: TAB-028, D-32

    @Test func middleAndCommandClicksOpenTabsThatActivateUnlessInBackground() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.openIntents
        let location = fixture.location("Documents")
        #expect(resolver.intent(for: location, gesture: .middleClick) == .newTab(location, activate: true, selecting: []))
        #expect(resolver.intent(for: location, gesture: .commandClick, modifiers: [.shift]) == .newTab(location, activate: false, selecting: []))
        try await fixture.set(true, for: AppSettings.Keys.generalTabsOpenInBackground)
        #expect(resolver.intent(for: location, gesture: .middleClick) == .newTab(location, activate: false, selecting: []))
        #expect(resolver.intent(for: location, gesture: .middleClick, modifiers: [.shift]) == .newTab(location, activate: true, selecting: []))
        #expect(resolver.intent(for: location, gesture: .openInNewTab) == .newTab(location, activate: true, selecting: []), "keyboard and menu tabs always activate")
        #expect(resolver.intent(for: FileItem.file(fixture.home + "/a.txt"), gesture: .middleClick) == .ignore)
    }

    // MARK: NAV-006, DEV-033, DEV-080, NAV-007

    @Test func packagesArchivesDiskImagesAndLinks() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.openIntents
        let home = fixture.home
        let app = FileItem.file(home + "/Applications/Numbers.app", kind: .package)
        let bundle = FileItem.file(home + "/Documents/Report.pages", kind: .package)
        #expect(resolver.intent(for: app, gesture: .primary) == .launch(app.url))
        #expect(resolver.intent(for: bundle, gesture: .primary) == .openFiles([bundle.url]))
        #expect(resolver.intent(for: bundle, gesture: .middleClick) == .ignore)
        let alias = FileItem.file(home + "/Desktop/Projects alias", kind: .alias)
        #expect(resolver.intent(for: alias, gesture: .primary) == .resolveLink(alias))
        let shortcut = FileItem.file(home + "/Desktop/Site.webloc")
        #expect(resolver.intent(for: shortcut, gesture: .primary) == .resolveLink(shortcut))
        let image = FileItem.file(home + "/Downloads/Setup.dmg")
        #expect(resolver.intent(for: image, gesture: .primary) == .mountDiskImage(image.url))
        try await fixture.set(.defaultApp, for: AppSettings.Keys.filesDiskImagesOpen)
        #expect(resolver.intent(for: image, gesture: .primary) == .openFiles([image.url]))
        let zip = FileItem.file(home + "/Downloads/Photos.zip")
        #expect(resolver.intent(for: zip, gesture: .primary) == .navigate(.archive(archiveURL: zip.url, innerPath: ""), selecting: []))
        try await fixture.set(.archiveUtility, for: AppSettings.Keys.filesArchivesOpen)
        #expect(resolver.intent(for: zip, gesture: .primary) == .openFiles([zip.url]))
        var entry = FileItem.file(home + "/Downloads/Photos.zip", kind: .archiveEntry)
        entry.archivePath = "2024/beach.jpg"
        #expect(resolver.intent(for: entry, gesture: .primary) == .openArchiveEntry(archive: entry.url, entry: "2024/beach.jpg"))
        #expect(resolver.intent(for: entry, gesture: .middleClick) == .ignore)
        #expect(resolver.intent(for: FileItem(url: URL(filePath: "/net/host"), kind: .virtual), gesture: .primary) == .ignore)
    }

    // MARK: Performing (D-68, DEV-184, PANE-046)

    @Test func openingSeveralItemsNavigatesOnceOpensTabsAndFiles() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt", "b.txt"], in: "Documents")
        // Recent files are recorded with bookmarks, which need the files on disk.
        for file in files { try fixture.temp.createFile("root/Users/alex/Documents/" + file.name) }
        let window = try await fixture.openWindow(at: "Desktop")
        let tab = try #require(window.activeTab)
        await fixture.app.openIntents.open([folder(fixture, "Documents"), folder(fixture, "Music")] + files, in: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        #expect(window.tabs.count == 2)
        #expect(window.tabs.last?.location.isSameLocation(as: fixture.location("Music")) == true)
        #expect(window.activeTab === tab, "the extra folder opens in the background")
        #expect(fixture.fakes.applications.opened == files.map(\.url))
        let recent = await fixture.app.stores.recentItems.recentFiles(limit: 10)
        #expect(Set(recent.map(\.url.lastPathComponent)).isSuperset(of: ["a.txt", "b.txt"]))
    }

    @Test func manyItemsAskFirst() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files((0..<16).map { "f\($0).txt" }, in: "Documents")
        fixture.dialogs.openManyConfirmed = false
        await fixture.app.openIntents.open(files, in: nil)
        #expect(fixture.dialogs.callNames == ["confirmOpeningMany"])
        #expect(fixture.fakes.applications.opened.isEmpty)
        fixture.dialogs.openManyConfirmed = true
        await fixture.app.openIntents.open(files, in: nil)
        #expect(fixture.fakes.applications.opened.count == 16)
    }

    @Test func filesWithoutAnAppReportIt() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let file = fixture.files(["data.xyz"], in: "Documents")[0]
            fixture.fakes.applications.setUnassociated(file.url.path)
            await fixture.app.openIntents.openFiles([file.url], window: nil)
            #expect(fixture.fakes.sounds.sounds == ["beep"])
            #expect(fixture.app.feedback.message(for: nil)?.text == "There is no app set to open “data.xyz”.")
        }
    }

    /// DEV-085: an encrypted entry asks "Password needed" until the password works; a wrong
    /// password asks again as a retry, Cancel opens nothing and reports nothing.
    @Test func encryptedArchiveEntriesAskForThePassword() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.openIntents
        let archive = URL(filePath: fixture.home + "/Downloads/Locked.zip")
        fixture.fakes.quickLook.setRequiredPassword("right")
        var answers = ["wrong", "right"]
        fixture.dialogs.archivePasswordAnswer = { _ in
            ArchivePasswordAnswer(password: ArchivePassword(answers.removeFirst()), remembersForSession: false)
        }
        await resolver.perform(.openArchiveEntry(archive: archive, entry: "Notes/secret.txt"), in: nil)
        let requests = fixture.dialogs.calls.compactMap { call -> ArchivePasswordRequest? in
            if case .askArchivePassword(let request) = call { return request }
            return nil
        }
        #expect(requests.map(\.fileName) == ["secret.txt", "secret.txt"])
        #expect(requests.map(\.isRetry) == [false, true], "the second prompt says the password was wrong")
        #expect(requests.allSatisfy { $0.archive == archive })
        #expect(fixture.fakes.quickLook.triedPasswords == [nil, "wrong", "right"])
        #expect(fixture.fakes.applications.opened.last?.lastPathComponent == "secret.txt")

        let opened = fixture.fakes.applications.opened.count
        fixture.dialogs.archivePasswordAnswer = { _ in nil }
        await resolver.perform(.openArchiveEntry(archive: archive, entry: "Notes/secret.txt"), in: nil)
        #expect(fixture.fakes.applications.opened.count == opened, "Cancel opens nothing")
        #expect(fixture.app.feedback.message(for: nil) == nil, "and reports no error")
    }

    @Test func archiveEntriesDiskImagesAndOpenWith() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.openIntents
        let archive = URL(filePath: fixture.home + "/Downloads/Photos.zip")
        await resolver.perform(.openArchiveEntry(archive: archive, entry: "beach.jpg"), in: nil)
        #expect(fixture.fakes.quickLook.recordedCalls.contains("extract:beach.jpg"))
        #expect(fixture.fakes.applications.opened.last?.lastPathComponent == "beach.jpg")

        let image = URL(filePath: fixture.home + "/Downloads/Setup.dmg")
        await resolver.perform(.mountDiskImage(image), in: nil)
        #expect(fixture.fakes.applications.opened.last == image, "without the Commands hook the image opens with its app")
        var mounted: [URL] = []
        resolver.diskImageOpener = { url, _ in mounted.append(url) }
        await resolver.perform(.mountDiskImage(image), in: nil)
        #expect(mounted == [image])

        let textEdit = URL(filePath: "/Applications/TextEdit.app", directoryHint: .isDirectory)
        await resolver.open([archive], withApplication: textEdit, always: true, window: nil)
        #expect(fixture.fakes.applications.openedWithApplication.last?.always == true)
        await resolver.open([], withApplication: textEdit, window: nil)
        #expect(fixture.fakes.applications.openedWithApplication.count == 1)
    }

    @Test func showPackageContentsBrowsesThePackage() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Report.pages")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        await fixture.app.openIntents.showPackageContents(FileItem.file(fixture.home + "/Documents/Report.pages", kind: .package), in: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents/Report.pages")))
        await fixture.app.openIntents.showPackageContents(FileItem.file(fixture.home + "/a.txt"), in: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents/Report.pages")), "plain files have no contents")
    }

    /// MAC-G052: Open on a Safari `.download` bundle hands the bundle to the app that owns its
    /// type (Safari, which resumes the download) instead of browsing into it; Show Package
    /// Contents lists what the bundle holds.
    @Test func aSafariDownloadBundleOpensWithItsAppAndShowsItsContents() async throws {
        let fixture = try await ModelFixture.make()
        let path = fixture.home + "/Downloads/Installer.dmg.download"
        fixture.fileSystem.addFile(path, kind: .package)
        fixture.fileSystem.addFile(path + "/Info.plist", size: 600)
        fixture.fileSystem.addFile(path + "/Installer.dmg", size: 12_000_000)
        let window = try await fixture.openWindow(at: "Downloads")
        let tab = try #require(window.activeTab)
        let bundle = try #require(tab.contents.item(withID: fixture.id("Downloads/Installer.dmg.download")))
        #expect(PartialDownloadDetector.kind(of: bundle) == .safariBundle)
        #expect(fixture.app.openIntents.intent(for: bundle, gesture: .primary) == .openFiles([bundle.url]))

        await fixture.app.openIntents.open([bundle], in: tab)
        #expect(fixture.fakes.applications.opened == [bundle.url], "the bundle goes to its app")
        #expect(tab.location.isSameLocation(as: fixture.location("Downloads")), "Open does not browse into the bundle")

        await fixture.app.openIntents.showPackageContents(bundle, in: tab)
        #expect(tab.location.isSameLocation(as: fixture.location("Downloads/Installer.dmg.download")))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain(timeout: .seconds(30), "the bundle's contents are listed") {
            Set(tab.contents.snapshot.items.map(\.name)) == ["Info.plist", "Installer.dmg"]
        }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct LinkOpeningTests {
    private func setup() async throws -> (ModelFixture, TabModel) {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Desktop")
        return (fixture, try #require(window.activeTab))
    }

    // MARK: DEV-176, DEV-180

    @Test func aliasesToFoldersNavigateAndFilesOpen() async throws {
        let (fixture, tab) = try await setup()
        let alias = FileItem.file(fixture.home + "/Desktop/Docs alias", kind: .alias)
        fixture.fakes.links.setAction(.navigate(fixture.url("Documents"), keepsLinkPath: false), for: alias.url.path)
        #expect(await fixture.app.links.open(alias, in: tab) == .navigated(.folderLocation(fixture.url("Documents"))))
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        let fileAlias = FileItem.file(fixture.home + "/Desktop/Report alias", kind: .alias)
        fixture.fakes.links.setAction(.openFile(fixture.url("Documents/Report.pdf")), for: fileAlias.url.path)
        #expect(await fixture.app.links.open(fileAlias, in: tab) == .openedFile(fixture.url("Documents/Report.pdf")))
        #expect(fixture.fakes.applications.opened == [fixture.url("Documents/Report.pdf")])
    }

    // MARK: DEV-181

    @Test func internetShortcutsOpenTheirAddressAfterAskingForUnknownSchemes() async throws {
        let (fixture, tab) = try await setup()
        let shortcut = FileItem.file(fixture.home + "/Desktop/Tool.url")
        let address = try #require(URL(string: "custom-scheme://run"))
        fixture.fakes.links.setAction(.openAddress(address, requiresConfirmation: true), for: shortcut.url.path)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.app.links.open(shortcut, in: tab) == .cancelled)
        #expect(fixture.fakes.applications.openedAddresses.isEmpty)
        fixture.dialogs.alertResponse = { AlertResponse(buttonID: $0.buttons.first?.id ?? "") }
        #expect(await fixture.app.links.open(shortcut, in: tab) == .openedAddress(address))
        fixture.fakes.applications.handlesAddresses = false
        #expect(await fixture.app.links.open(shortcut, in: tab) == .failed)
        #expect(fixture.fakes.sounds.sounds == ["beep"])
    }

    // MARK: DEV-178 (servers)

    @Test func aliasesOnUnmountedServersAskToConnect() async throws {
        let (fixture, tab) = try await setup()
        let alias = FileItem.file(fixture.home + "/Desktop/Share alias", kind: .alias)
        fixture.fakes.links.setAction(.connect(server: "nas.local", ExplorerFileSystem.LinkResolver.AliasTargetInfo(targetPath: "/Volumes/share/Projects")), for: alias.url.path)
        fixture.dialogs.connectConfirmed = false
        #expect(await fixture.app.links.open(alias, in: tab) == .cancelled)
        fixture.dialogs.connectConfirmed = true
        fixture.fakes.links.setMountTarget(fixture.url("Documents"), for: alias.url.path)
        #expect(await fixture.app.links.open(alias, in: tab) == .navigated(.folderLocation(fixture.url("Documents"))))
        #expect(fixture.dialogs.calls.contains { call in
            if case .confirmConnect(let server, let itemName) = call { return server == "nas.local" && itemName == "Share alias" }
            return false
        })
    }

    @Test func windowsLinksToSharesMountThem() async throws {
        let (fixture, tab) = try await setup()
        let link = FileItem.file(fixture.home + "/Desktop/Budget.lnk")
        fixture.fakes.links.setAction(.connectToShare(server: "fileserver", share: "Finance", remainder: "2026\\Q3"), for: link.url.path)
        fixture.fileSystem.addFolder(fixture.home + "/Mounted/2026/Q3")
        fixture.fakes.mounter.setMountPoint(URL(filePath: fixture.home + "/Mounted", directoryHint: .isDirectory), for: try #require(URL(string: "smb://fileserver/Finance")))
        let result = await fixture.app.links.open(link, in: tab)
        guard case .navigated(let location) = result else {
            Issue.record("expected a navigation, got \(result)")
            return
        }
        #expect(location.folderURL?.modelPath == fixture.home + "/Mounted/2026/Q3")
    }

    // MARK: DEV-181 (Windows shortcuts)

    /// Real `.lnk` files resolved by the file system's resolver: a relative target next to the
    /// shortcut opens; an unresolvable drive-letter target shows the can't-be-found alert with
    /// the raw path and without Fix Alias.
    @Test func windowsShortcutsOpenTheirTargetOrSayItCannotBeFound() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let (fixture, tab) = try await setup()
            let directory = try TemporaryDirectory()
            let target = try directory.createFile("target.txt", contents: "t")
            let relative = try directory.createFile("relative.lnk", data: ShellLinkFile.build(localBasePath: "C:\\Users\\alex\\target.txt",
                                                                                                 relativePath: ".\\target.txt"))
            let missing = try directory.createFile("missing.lnk", data: ShellLinkFile.build(localBasePath: "C:\\Missing\\x.txt"))
            fixture.fakes.links.setUnscriptedResolver(LiveLinkResolver(resolver: ExplorerFileSystem.LinkResolver(mountedVolumes: { [] })))

            let opened = await fixture.app.links.open(FileItem.file(relative.path), in: tab)
            guard case .openedFile(let url) = opened else {
                Issue.record("expected the target to open, got \(opened)")
                return
            }
            #expect(url.resolvingSymlinksInPath().modelPath == target.resolvingSymlinksInPath().modelPath)
            #expect(fixture.fakes.applications.opened.map { $0.resolvingSymlinksInPath().modelPath } == [target.resolvingSymlinksInPath().modelPath])

            fixture.dialogs.brokenAliasChoice = .ok
            #expect(await fixture.app.links.open(FileItem.file(missing.path), in: tab) == .broken(.ok))
            guard case .showBrokenAlias(let request)? = fixture.dialogs.calls.last else {
                Issue.record("expected the can't-be-found alert")
                return
            }
            #expect(request.rawTarget == "C:\\Missing\\x.txt", "the raw target path")
            #expect(!request.isAlias, "a Windows shortcut offers no Fix Alias")
            #expect(request.message == "The alias “missing.lnk” can’t be opened because the original item can’t be found.")
        }
    }

    // MARK: DEV-178 (missing originals)

    @Test func brokenAliasesOfferDeleteAndFix() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let (fixture, tab) = try await setup()
            let alias = FileItem.file(fixture.home + "/Desktop/Old alias", kind: .alias)
            fixture.fakes.links.setAction(.broken(rawTarget: "/Volumes/Gone/Old"), for: alias.url.path)
            fixture.dialogs.brokenAliasChoice = .ok
            #expect(await fixture.app.links.open(alias, in: tab) == .broken(.ok))
            guard case .showBrokenAlias(let request)? = fixture.dialogs.calls.last else {
                Issue.record("expected the alert")
                return
            }
            #expect(request.message == "The alias “Old alias” can’t be opened because the original item can’t be found.")
            #expect(request.isAlias)

            fixture.dialogs.brokenAliasChoice = .deleteAlias
            #expect(await fixture.app.links.open(alias, in: tab) == .broken(.deleteAlias))
            #expect(fixture.fakes.jobs.deleteRequests.last?.items == [alias.url])

            var fixed: [ItemID] = []
            fixture.app.commands.register(BlockCommandHandler([.fileFixAlias]) { _, context in
                fixed += context.items.map(\.id)
                return .performed
            })
            fixture.dialogs.brokenAliasChoice = .fixAlias
            #expect(await fixture.app.links.open(alias, in: tab) == .broken(.fixAlias))
            #expect(fixed == [alias.id])
        }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct OpenRequestRouterTests {
    // MARK: TAB-034

    @Test func tabsThatShowTheFolderAreReused() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let other = window.openTab(at: fixture.location("Music"))
        try await fixture.waitUntilLoaded(other)
        var activated: [UUID] = []
        fixture.app.onWindowActivationRequested = { activated.append($0.id) }
        let documents = try #require(window.tabs.first)
        let results = await fixture.app.openRouter.route(.folders([fixture.url("Documents")]))
        #expect(results == [.reusedTab(documents.id)])
        #expect(window.activeTab === documents)
        #expect(activated == [window.id])
        #expect(fixture.app.openRouter.existingTab(showing: fixture.location("Music")) === other)
    }

    @Test func otherFoldersOpenAsTabsOfTheFrontWindowOrAsANewWindow() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let results = await fixture.app.openRouter.route(.folders([fixture.url("Music"), fixture.url("Movies")]))
        #expect(results.count == 2)
        #expect(window.tabs.count == 3)
        #expect(window.activeTab?.location.isSameLocation(as: fixture.location("Movies")) == true)

        try await fixture.set(false, for: AppSettings.Keys.generalOpenExternalFoldersInNewTab)
        try await fixture.set(false, for: AppSettings.Keys.generalReuseTabShowingFolder)
        let separate = await fixture.app.openRouter.route(.folders([fixture.url("Pictures"), fixture.url("Downloads")]))
        guard case .newWindow(let id)? = separate.first else {
            Issue.record("expected a new window, got \(separate)")
            return
        }
        #expect(separate.last == .newTab(try #require(fixture.app.window(withID: id)?.tabs.last?.id)), "one request shares one target window")
        #expect(fixture.app.windows.count == 2)
    }

    @Test func noWindowOnTheActiveSpaceMeansANewWindow() async throws {
        let fixture = try await ModelFixture.make()
        _ = try await fixture.openWindow(at: "Documents")
        fixture.app.openRouter.frontmostWindowOnActiveSpace = { nil }
        let results = await fixture.app.openRouter.route(.locations([fixture.location("Music")]))
        guard case .newWindow? = results.first else {
            Issue.record("expected a new window")
            return
        }
        #expect(fixture.app.windows.count == 2)
    }

    @Test func revealedFilesOpenTheirFolderSelected() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt", "b.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Music")
        _ = await fixture.app.openRouter.route(.reveal(files.map(\.url)))
        let tab = try #require(window.activeTab)
        #expect(tab.location.isSameLocation(as: fixture.location("Documents")))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain { tab.selection.selectedIDs == Set(files.map(\.id)) }
    }

    @Test func reopenActivatesOrOpensAWindow() async throws {
        let fixture = try await ModelFixture.make()
        let first = await fixture.app.openRouter.route(.reopen)
        guard case .newWindow(let id)? = first.first else {
            Issue.record("expected a new window")
            return
        }
        #expect(await fixture.app.openRouter.route(.reopen) == [.activatedWindow(id)])
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct QuickLookItemResolverTests {
    // MARK: MAC-G008

    /// DEV-085: the panel prepares every visible item, so it never asks for a password: an
    /// encrypted entry without a password remembered for the session previews nothing.
    @Test func encryptedEntriesNeverAskWhileThePanelPreparesThem() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        fixture.fakes.quickLook.setRequiredPassword("right")
        var entry = FileItem.file(fixture.home + "/Downloads/Locked.zip", kind: .archiveEntry)
        entry.archivePath = "beach.jpg"
        fixture.dialogs.archivePasswordAnswer = { _ in ArchivePasswordAnswer(password: ArchivePassword("right"), remembersForSession: true) }
        #expect(await resolver.item(for: entry, in: nil).url == nil)
        #expect(!fixture.dialogs.callNames.contains("askArchivePassword"))
        #expect(fixture.fakes.quickLook.triedPasswords == [nil])
    }

    @Test func itemsBecomeQuickLookItems() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.fileSystem.setUnreadable(true, path: root + "/Users/alex/.Trash/secret.pdf")
        }
        let resolver = fixture.app.quickLook
        let file = FileItem.file(fixture.home + "/Documents/Report.pdf")
        #expect(await resolver.item(for: file, in: fixture.location("Documents")).url == file.url)
        #expect(await resolver.item(for: FileItem(url: URL(filePath: "/net/host"), kind: .virtual), in: .network).url == nil)
        var entry = FileItem.file(fixture.home + "/Downloads/Photos.zip", kind: .archiveEntry)
        entry.archivePath = "beach.jpg"
        #expect(await resolver.item(for: entry, in: nil).url?.lastPathComponent == "beach.jpg")
        fixture.fileSystem.addFile(fixture.home + "/.Trash/secret.pdf")
        let trashed = FileItem.file(fixture.home + "/.Trash/secret.pdf")
        let clone = await resolver.item(for: trashed, in: .trash)
        #expect(clone.url?.path(percentEncoded: false).hasPrefix(fixture.fakes.quickLook.sessionFolder.path(percentEncoded: false)) == true)
        #expect(clone.title == "secret.pdf")
    }

    /// DEV-081 (test support): the fake's session folder can be a real folder, and an archive
    /// entry's extraction can write the entry there, so promised entries are real files.
    @Test func theFakePreviewFilesCanExtractIntoARealFolder() async throws {
        let directory = try TemporaryDirectory()
        let files = FakeQuickLookFiles(sessionFolder: directory.url("session"))
        files.setExtraction { _, _, destination in
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("beach".utf8).write(to: destination)
        }
        let extracted = try await files.extractArchiveEntry("Holiday/beach.jpg", of: URL(filePath: "/Downloads/Photos.zip"))
        #expect(extracted.path(percentEncoded: false).hasPrefix(directory.url("session").path(percentEncoded: false)))
        #expect(try String(contentsOf: extracted, encoding: .utf8) == "beach")
        files.sessionFolder = directory.url("other")
        files.setExtraction { _, _, _ in throw ExplorerError(.notFound, url: nil) }
        await #expect(throws: ExplorerError.self) { _ = try await files.extractArchiveEntry("x.txt", of: URL(filePath: "/a.zip")) }
        #expect(files.recordedCalls == ["extract:Holiday/beach.jpg", "extract:x.txt"])
    }

    /// MAC-G002: the panel title is the name the view shows, without the extension while file
    /// name extensions are hidden.
    @Test func thePanelTitleHidesTheExtensionLikeTheView() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        let report = FileItem.file(fixture.home + "/Documents/Report.pdf")
        #expect(await resolver.item(for: report, in: fixture.location("Documents")).title == "Report.pdf")
        try await fixture.set(false, for: AppSettings.Keys.viewShowFileNameExtensions)
        #expect(await resolver.item(for: report, in: fixture.location("Documents")).title == "Report")
        let shown = DisplayNameFormatter(showsExtensions: false).displayName(for: report)
        #expect(shown == "Report", "the view's name")
        var alias = FileItem.file(fixture.home + "/Desktop/Report.pdf", kind: .alias)
        alias.linkTarget = report.url
        #expect(await resolver.item(for: alias, in: nil).title == "Report", "an alias keeps the name shown in the view")
        let unknown = FileItem.file(fixture.home + "/Documents/notes.v2")
        #expect(await resolver.item(for: unknown, in: nil).title == "notes.v2", "only known extensions are hidden")
    }

    @Test func cloudOnlyFilesShowTheirThumbnailWhenDownloadsAreOff() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        let cloud = FileItem.file(fixture.home + "/Documents/Big.mov", flags: [.dataless])
        #expect(await resolver.item(for: cloud, in: nil).url == cloud.url)
        try await fixture.set(false, for: AppSettings.Keys.viewQuickLookDownloadCloudFiles)
        #expect(await resolver.item(for: cloud, in: nil).url?.lastPathComponent == "Big.mov.png")
    }

    /// An alias or link to a cloud-only file follows the same setting as the file itself.
    @Test func linksToCloudOnlyFilesShowTheThumbnailWhenDownloadsAreOff() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        let cloud = fixture.fileSystem.addFile(fixture.home + "/Documents/Big.mov", flags: [.dataless])
        let local = fixture.fileSystem.addFile(fixture.home + "/Documents/Small.mov")
        func link(to target: URL, _ name: String) -> FileItem {
            var item = FileItem.file(fixture.home + "/Desktop/" + name, kind: .alias)
            item.linkTarget = target
            return item
        }
        let unlisted = URL(filePath: fixture.home + "/Cloud/Clip.mov")
        fixture.fileSystem.setItemError(ExplorerError(.notDownloaded), for: fixture.home + "/Cloud/Clip.mov")
        #expect(await resolver.item(for: link(to: cloud.url, "Big"), in: nil).url == cloud.url)
        try await fixture.set(false, for: AppSettings.Keys.viewQuickLookDownloadCloudFiles)
        #expect(await resolver.item(for: link(to: cloud.url, "Big"), in: nil).url?.lastPathComponent == "Big.png")
        #expect(await resolver.item(for: link(to: unlisted, "Clip"), in: nil).url?.lastPathComponent == "Clip.png")
        #expect(await resolver.item(for: link(to: local.url, "Small"), in: nil).url == local.url)
    }

    // MARK: MAC-G010

    @Test func quarantinedWebFilesAreBlockedUntilPreviewAnyway() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.quickLook
        let page = FileItem.file(fixture.home + "/Downloads/page.html")
        fixture.fakes.quickLook.setBlockedWebFile(page.url.path)
        #expect(QuickLookItemResolver.isWebFileType(page.url))
        #expect(QuickLookItemResolver.isWebFileType(URL(filePath: "/x/archive.mhtml")))
        #expect(!QuickLookItemResolver.isWebFileType(URL(filePath: "/x/notes.txt")))
        #expect(await resolver.isBlocked(page.url))
        #expect(await resolver.item(for: page, in: nil).url?.lastPathComponent == "html.png")
        resolver.allowPreview(of: page.url, in: nil)
        #expect(!(await resolver.isBlocked(page.url)))
        #expect(await resolver.item(for: page, in: nil).url == page.url)
        LocalizationOverride.withLanguage("de") {
            #expect(QuickLookItemResolver.blockedWebFileText == "Vorschau für eine geladene Webdatei blockiert")
        }
    }

    @Test func spaceTogglesThePanelOrExplainsWhyNot() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let files = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
            let window = try await fixture.openWindow(at: "Documents")
            let tab = try #require(window.activeTab)
            let resolver = fixture.app.quickLook
            #expect(!(await resolver.toggle(in: tab)), "no panel controller yet")
            let preview = RecordingPreviewController()
            window.preview = preview
            #expect(!(await resolver.toggle(in: tab)))
            #expect(fixture.app.feedback.message(for: window.id)?.text == "Nothing to preview")
            #expect(fixture.fakes.sounds.sounds == ["beep"])

            tab.selection.select(files[1].id)
            #expect(await resolver.toggle(in: tab))
            #expect(preview.isQuickLookVisible)
            #expect(preview.snapshots.last?.items.map(\.itemID) == [files[1].id])
            tab.selection.select(files[2].id)
            await resolver.selectionDidChange(in: tab)
            #expect(preview.snapshots.last?.items.map(\.itemID) == [files[2].id])
            #expect(await resolver.toggle(in: tab))
            #expect(!preview.isQuickLookVisible)
            await resolver.panelDidClose()
            #expect(fixture.fakes.quickLook.recordedCalls.contains("cleanup:session"))
        }
    }

    @Test func theFolderScopeBrowsesEveryVisibleItem() async throws {
        let fixture = try await ModelFixture.make()
        let files = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await fixture.set(.folder, for: AppSettings.Keys.viewQuickLookScope)
        tab.selection.select(files[1].id)
        let snapshot = try #require(await fixture.app.quickLook.snapshot(for: tab))
        #expect(snapshot.items.map(\.itemID) == files.map(\.id))
        #expect(snapshot.startIndex == 1)
        #expect(snapshot.model == .folder)
    }
}

/// Builds minimal MS-SHLLINK files (header, LinkInfo with a local base path, StringData with a
/// relative path), as Windows writes them for DEV-181.
nonisolated enum ShellLinkFile {
    static func build(localBasePath: String, relativePath: String? = nil) -> Data {
        func le32(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt32(value).littleEndian) { Array($0) } }
        func le16(_ value: Int) -> [UInt8] { withUnsafeBytes(of: UInt16(value).littleEndian) { Array($0) } }
        func ansi(_ text: String) -> [UInt8] { Array(text.data(using: .windowsCP1252) ?? Data()) + [0] }
        // IsUnicode, HasLinkInfo and (optionally) HasRelativePath.
        let flags = 0x80 | 0x2 | (relativePath == nil ? 0 : 0x8)
        var data: [UInt8] = le32(0x4C) + [0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46]
        data += le32(flags) + le32(0x20) + [UInt8](repeating: 0, count: 24) + le32(0) + le32(0) + le32(1) + le16(0) + le16(0) + le32(0) + le32(0)
        let headerSize = 0x1C
        var body: [UInt8] = []
        let volumeOffset = headerSize + body.count
        body += le32(0x11) + le32(3) + le32(0x1234) + le32(0x10) + [0]
        let localOffset = headerSize + body.count
        body += ansi(localBasePath)
        let suffixOffset = headerSize + body.count
        body += ansi("")
        data += le32(headerSize + body.count) + le32(headerSize) + le32(1) + le32(volumeOffset) + le32(localOffset) + le32(0) + le32(suffixOffset) + body
        if let relativePath {
            data += le16(relativePath.utf16.count)
            for unit in relativePath.utf16 { data += le16(Int(unit)) }
        }
        data += le32(0)
        return Data(data)
    }
}
