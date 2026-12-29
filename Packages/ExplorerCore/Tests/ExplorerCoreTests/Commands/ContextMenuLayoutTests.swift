import Foundation
import Testing
@testable import ExplorerCore

/// Context menus per target kind and their construction rules (Appendix A §5, CMD-511, CMD-256,
/// CMD-270…CMD-282, DEV-010, PANE-029…PANE-036, PANE-065, D-56, D-68).
struct ContextMenuLayoutTests {
    private func resolved(_ kind: ContextMenuLayout.TargetKind, count: Int = 1, facts: Set<MenuLayout.Fact> = [], options: ContextMenuLayout.Options = .init()) -> [MenuLayout.Element] {
        ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: kind, itemCount: count, facts: facts), options: options).elements
    }

    private func text(_ kind: ContextMenuLayout.TargetKind, count: Int = 1, facts: Set<MenuLayout.Fact> = [], options: ContextMenuLayout.Options = .init()) -> String {
        MenuText.render(resolved(kind, count: count, facts: facts, options: options))
    }

    // MARK: Integrity

    @Test(arguments: ContextMenuLayout.TargetKind.allCases)
    func everyTargetHasAValidMenu(kind: ContextMenuLayout.TargetKind) {
        let elements = ContextMenuLayout.elements(for: kind)
        #expect(!elements.isEmpty)
        for id in MenuLayout.commandIDs(in: elements) {
            #expect(CommandCatalog.contains(id), "\(kind): \(id)")
            #expect(CommandCatalog.descriptor(for: id)?.isProvided == true, "\(kind): \(id)")
        }
        #expect(!MenuLayout.commandIDs(in: elements).contains(.imageEraseObjects), "D-56")
        let menu = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: kind))
        #expect(menu.elements.first != .separator && menu.elements.last != .separator)
        #expect(menu.iconRow.isEmpty)
        let defaults = MenuLayout.commandIDs(in: elements).count
        #expect(defaults > 0)
        // At most one default (bold) item per menu, and it starts its group.
        let bold = elements.enumerated().filter { if case .item(let item) = $0.element { item.isDefault } else { false } }
        #expect(bold.count <= 1)
        if let index = bold.first?.offset { #expect(index == 0 || elements[index - 1] == .separator, "\(kind)") }
    }

    // MARK: Item menus (§5.2–§5.10), compact style

    @Test func singleFile() {
        #expect(text(.file) == "file.open file.openWith file.quickLook | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        #expect(text(.file, facts: [.editorConfigured]).hasPrefix("file.open file.openWith file.edit file.quickLook |"))
        let open = MenuText.topLevelItem(.fileOpen, in: resolved(.file))
        #expect(open?.isDefault == true)
    }

    @Test(arguments: [
        (MenuLayout.Fact.font, "tools.installFont tools.installFontForAllUsers"),
        (.script, "tools.runInTerminal tools.runInTerminalAsAdmin"),
        (.audioOrVideo, "media.play media.playAll media.playOnAirPlay media.addToMusicPlaylist"),
        (.package, "file.showPackageContents"),
        (.cloudItem, "cloud.providerMenu"),
    ])
    func typeSpecificGroupOfFiles(fact: MenuLayout.Fact, group: String) {
        let menu = text(.file, facts: [fact])
        #expect(menu.contains("compare.withRemembered compare.remember | \(group) | file.tags"), "\(menu)")
        #expect(!text(.file).contains(group))
    }

    @Test func aiActionsNeedAvailabilityAndAnEligibleType() {
        #expect(!text(.file, facts: [.appleIntelligenceAvailable]).contains("tools.intelligenceMenu"))
        #expect(text(.file, facts: [.appleIntelligenceAvailable, .aiEligibleType]).contains("compare.withRemembered compare.remember | tools.intelligenceMenu | file.tags"))
        let ai = MenuText.item(.toolsIntelligenceMenu, in: resolved(.file, facts: [.appleIntelligenceAvailable, .aiEligibleType]))
        #expect(MenuText.render(ai?.children ?? []) == "tools.summarize tools.createFAQ tools.askAboutFile")
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.title(of: .toolsIntelligenceMenu) == "AI Actions") }
        LocalizationOverride.withLanguage("de") { #expect(CommandCatalog.title(of: .toolsIntelligenceMenu) == "KI-Aktionen") }
    }

    /// DEV-130: Remove Background, Blur Background and Visual Look Up run on Vision, not on Apple
    /// Intelligence: AI Actions ▸ of images needs only the eligible type (master switch on and
    /// an action turned on); the document actions still need Apple Intelligence.
    @Test func visionImageActionsDoNotNeedAppleIntelligence() {
        for kind: ContextMenuLayout.TargetKind in [.image, .galleryItem] {
            let ai = MenuText.item(.toolsIntelligenceMenu, in: resolved(kind, facts: [.aiEligibleType]))
            #expect(MenuText.render(ai?.children ?? []) == "image.removeBackground image.blurBackground image.visualLookUp", "\(kind)")
            #expect(!text(kind, facts: [.appleIntelligenceAvailable]).contains("tools.intelligenceMenu"), "switched off or no action applies")
        }
        #expect(!text(.file, facts: [.aiEligibleType]).contains("tools.intelligenceMenu"), "documents need Apple Intelligence")
        #expect(text(.file, facts: [.aiEligibleType, .appleIntelligenceAvailable]).contains("tools.intelligenceMenu"))
    }

    /// DEV-028, DEV-029: cameras, iPhones and iPads offer Open, Import Pictures and Videos… and
    /// Properties; iPhones and iPads also Show in Finder for their app documents.
    @Test func devicesOfferImportAndShowInFinderForPhones() {
        #expect(text(.device) == "file.open | drive.importPictures | file.properties")
        #expect(text(.device, facts: [.mobileDevice]) == "file.open | drive.importPictures file.showInFinder | file.properties")
        #expect(MenuText.topLevelItem(.fileOpen, in: resolved(.device))?.isDefault == true)
        LocalizationOverride.withLanguage("en") { #expect(CommandCatalog.title(of: .driveImportPictures) == "Import Pictures and Videos…") }
        LocalizationOverride.withLanguage("de") { #expect(CommandCatalog.title(of: .fileShowInFinder) == "Im Finder zeigen") }
    }

    /// CMD-256: More Options ▸ holds the classic verbs in this order.
    @Test func moreOptionsOfFiles() throws {
        let more = try #require(MenuText.item(.fileMoreOptionsMenu, in: resolved(.file)))
        #expect(MenuText.render(more.children) == "file.print share.sendToMenu file.createAlias edit.copyPathAsMenu | share.giveAccessMenu file.restorePreviousVersions tools.checkSecurity | file.showInFinder")
        #expect(!MenuLayout.menuBarContains(.fileMoreOptionsMenu))
    }

    @Test func moreOptionsDisappearsWhenAllChildrenAreHidden() {
        let hidden: Set<CommandID> = [.filePrint, .shareSendToMenu, .fileCreateAlias, .editCopyPathAsMenu, .shareGiveAccessMenu,
                                       .fileRestorePreviousVersions, .toolsCheckSecurity, .fileShowInFinder]
        let menu = text(.file, options: .init(hiddenCommands: hidden))
        #expect(!menu.contains("file.moreOptionsMenu"))
        #expect(menu.hasSuffix("file.moveToTrash | file.properties | app.services"))
    }

    @Test func folder() throws {
        #expect(text(.folder) == "file.open file.openInNewTab file.openInNewWindow | edit.cut edit.copy file.rename file.duplicate | file.pinToQuickAccess share.shareMenu archive.compressToMenu edit.copyAsPath | compare.withRemembered compare.remember | tools.openInTerminal tools.analyzeDiskSpace | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        let withFiles = resolved(.folder, facts: [.pasteboardHasFiles])
        #expect(MenuText.render(withFiles).contains("edit.cut edit.copy edit.paste file.rename"))
        #expect(MenuText.topLevelItem(.editPaste, in: withFiles)?.title == .variant(.pasteIntoFolder))
        let more = try #require(MenuText.item(.fileMoreOptionsMenu, in: withFiles))
        #expect(MenuText.render(more.children) == "share.sendToMenu file.createAlias file.includeInLibrary edit.copyPathAsMenu | share.giveAccessMenu file.restorePreviousVersions file.customizeFolder drive.newDiskImageFromFolder tools.folderActionsSetup tools.createRuleForFolder | file.showInFinder")
        #expect(text(.folder, facts: [.partialCopy]).hasPrefix("file.open file.openInNewTab file.openInNewWindow file.resumeCopy |"))
    }

    @Test func multipleItems() {
        #expect(text(.multipleItems, count: 3) == "file.open file.quickLook | edit.cut edit.copy file.rename file.batchRename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.newFolderWithSelection | compare.selection | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        let folders = text(.multipleItems, count: 3, facts: [.allFolders])
        #expect(folders.hasPrefix("file.open file.openInNewTab file.quickLook |"))
        #expect(folders.contains("file.newFolderWithSelection | compare.selection | file.pinToQuickAccess |"))
        let files = text(.multipleItems, count: 2, facts: [.allFiles, .allFilesShareAnApp, .allImages])
        #expect(files.hasPrefix("file.open file.openWith file.quickLook |"))
        #expect(files.contains("| file.addToFavorites | image.rotateLeft image.rotateRight image.setDesktopPicture | file.tags"))
        // Count-aware titles for the targets, not for Paste.
        let elements = resolved(.multipleItems, count: 3, facts: [.allFolders])
        #expect(MenuText.topLevelItem(.fileOpen, in: elements)?.title == .count(3))
        #expect(MenuText.topLevelItem(.fileOpenInNewTab, in: elements)?.title == .count(3))
        #expect(MenuText.topLevelItem(.archiveCompressToMenu, in: elements)?.title == .count(3))
        #expect(MenuText.topLevelItem(.fileMoveToTrash, in: elements)?.title == .count(3))
        #expect(MenuText.item(.fileCreateAlias, in: elements)?.title == .count(3))
        #expect(MenuText.topLevelItem(.editCopyAsPath, in: elements)?.title == nil)
        LocalizationOverride.withLanguage("en") {
            #expect(CommandCatalog.descriptor(for: .fileOpenInNewTab)?.title(for: .count(3)) == "Open 3 Folders in New Tabs")
        }
        #expect(!ContextMenuLayout.targetCountCommands.contains(.editPaste))
    }

    @Test func folderBackground() throws {
        #expect(text(.folderBackground) == "view.layoutMenu sort.menu group.menu view.refresh | edit.paste edit.pasteAlias | file.newMenu file.newFolder | tools.openInTerminal tools.analyzeDiskSpace compare.withTab | file.moreOptionsMenu | file.customizeFolder view.viewOptions | file.properties")
        #expect(text(.folderBackground, facts: [.pasteboardHasTextOrImage, .canUndo, .canRedo, .continuityCameraAvailable]) == "view.layoutMenu sort.menu group.menu view.refresh | edit.paste edit.pasteAlias edit.pasteAsNewFile | edit.undo edit.redo | file.newMenu file.newFolder | tools.openInTerminal tools.analyzeDiskSpace compare.withTab | image.importFromDevice | file.moreOptionsMenu | file.customizeFolder view.viewOptions | file.properties")
        let layout = try #require(MenuText.item(.viewLayoutMenu, in: resolved(.folderBackground)))
        #expect(MenuText.render(layout.children) == "view.layoutExtraLargeIcons view.layoutLargeIcons view.layoutMediumIcons view.layoutSmallIcons view.layoutList view.layoutDetails view.layoutTiles view.layoutContent | view.compact")
        let more = try #require(MenuText.item(.fileMoreOptionsMenu, in: resolved(.folderBackground)))
        #expect(MenuText.render(more.children) == "file.pinToQuickAccess share.giveAccessMenu address.copyAddress tools.folderActionsSetup tools.createRuleForFolder | file.showInFinder")
        let sortChildren = MenuLayout.filtered(MenuLayout.children(of: .sortMenu) ?? [], in: MenuLayout.Context())
        #expect(MenuText.item(.sortMenu, in: resolved(.folderBackground))?.children == sortChildren)
    }

    @Test func applicationBundle() {
        #expect(text(.application) == "file.open file.showPackageContents tools.addToDock | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath | tools.checkSecurity | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        let installed = text(.application, facts: [.inApplicationsFolder, .universalAppOnAppleSilicon])
        #expect(installed.hasPrefix("file.open file.showPackageContents tools.openUsingRosetta tools.addToDock |"))
        #expect(installed.contains("| tools.uninstallApp | file.properties"))
        #expect(!installed.contains("file.moveToTrash"))
    }

    @Test func alias() throws {
        #expect(text(.alias, facts: [.aliasTargetIsFolder]) == "file.open file.openFileLocation file.quickLook | edit.cut edit.copy file.rename file.duplicate | edit.copyAsPath file.pinToQuickAccess | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        #expect(text(.alias, facts: [.aliasTargetIsFile]).contains("| share.shareMenu edit.copyAsPath file.addToFavorites |"))
        #expect(text(.alias, facts: [.brokenAlias]).hasPrefix("file.open file.openFileLocation file.fixAlias file.quickLook |"))
        #expect(MenuText.topLevelItem(.fileOpenFileLocation, in: resolved(.alias))?.title == .variant(.showOriginal))
    }

    @Test func image() {
        #expect(text(.image) == "file.open file.openWith file.edit file.quickLook | image.rotateLeft image.rotateRight image.setDesktopPicture | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | image.convert image.createPDF | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        let ai = MenuText.item(.toolsIntelligenceMenu, in: resolved(.image, facts: [.appleIntelligenceAvailable, .aiEligibleType]))
        #expect(MenuText.render(ai?.children ?? []) == "image.removeBackground image.blurBackground image.visualLookUp")
    }

    @Test func archive() {
        #expect(text(.archive) == "file.open file.openInNewTab archive.extractAll archive.extractToMenu | file.openWith file.quickLook | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        #expect(text(.archive, facts: [.extraExtractCommands]).hasPrefix("file.open file.openInNewTab archive.extractAll archive.extractHere archive.extractToFolderNamed archive.extractToMenu |"))
        #expect(text(.archiveEntry) == "file.open file.quickLook archive.extractToMenu | edit.copy | archive.deleteFromArchive | file.properties")
    }

    @Test func diskImage() {
        #expect(text(.diskImage) == "drive.mount file.openWith drive.verifyImage file.quickLook | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
        #expect(text(.diskImage, facts: [.burnerPresent]).hasPrefix("drive.mount file.openWith drive.verifyImage drive.burnImage file.quickLook |"))
        #expect(MenuText.topLevelItem(.driveMount, in: resolved(.diskImage))?.isDefault == true)
    }

    /// CMD-511: the group order of every item menu.
    @Test(arguments: [ContextMenuLayout.TargetKind.file, .folder, .multipleItems, .application, .alias, .image, .archive, .diskImage])
    func itemMenusFollowTheGroupOrder(kind: ContextMenuLayout.TargetKind) {
        let order: [CommandID] = [.fileOpen, .editCut, .editCopyAsPath, .fileTags, .toolsQuickActions, .fileMoreOptionsMenu, .fileProperties, .appServices]
        let commands = MenuText.commands(resolved(kind, facts: [.inApplicationsFolder]))
        let positions = order.compactMap { commands.firstIndex(of: $0) }
        #expect(positions == positions.sorted(), "\(kind): \(commands)")
        #expect(commands.last == .appServices, "D-68: Services at the end")
    }

    // MARK: Volumes and network (DEV-010, PANE-031…PANE-033)

    @Test func internalVolume() throws {
        #expect(text(.internalVolume, facts: [.volumeRenamable, .supportsEncryption]) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess file.rename | drive.format drive.encrypt drive.firstAid | tools.openInTerminal tools.analyzeDiskSpace edit.copyAsPath share.sendToDesktop | file.moreOptionsMenu | file.properties")
        let boot = text(.internalVolume, facts: [.bootVolume, .volumeRenamable, .supportsEncryption, .encrypted])
        #expect(!boot.contains("drive.format") && !boot.contains("drive.encrypt") && !boot.contains("drive.decrypt") && !boot.contains("drive.eject"))
        #expect(boot.contains("drive.changePassword drive.firstAid"))
        let more = try #require(MenuText.item(.fileMoreOptionsMenu, in: resolved(.internalVolume)))
        #expect(MenuText.render(more.children) == "share.advancedSharing file.restorePreviousVersions file.includeInLibrary drive.cleanUp | file.showInFinder")
        let elements = resolved(.internalVolume, facts: [.volumeRenamable])
        #expect(MenuText.topLevelItem(.fileRename, in: elements)?.title == .variant(.renameVolume))
        #expect(MenuText.topLevelItem(.shareSendToDesktop, in: elements)?.title == .variant(.createAliasOnDesktop))
    }

    @Test func removableVolume() {
        #expect(text(.removableVolume, facts: [.supportsEncryption]) == "file.open file.openInNewTab file.openInNewWindow drive.eject | file.pinToQuickAccess file.rename | drive.openAutoPlay | drive.format drive.encrypt drive.firstAid | tools.openInTerminal tools.analyzeDiskSpace edit.copyAsPath share.sendToDesktop | file.moreOptionsMenu | file.properties")
        let optical = text(.removableVolume, facts: [.optical, .hasDCIM, .mountedDiskImage, .encrypted, .locked])
        #expect(optical.contains("drive.openAutoPlay drive.importPictures drive.burnToDisc drive.finishBurning drive.eraseDisc file.openFileLocation |"))
        #expect(optical.contains("drive.format drive.decrypt drive.unlock drive.firstAid"))
        #expect(MenuText.topLevelItem(.fileOpenFileLocation, in: resolved(.removableVolume, facts: [.mountedDiskImage]))?.title == .variant(.showDiskImage))
    }

    @Test func ejectForWindowsIsTheOptionAlternateOnFATVolumes() throws {
        let fat = try #require(MenuText.topLevelItem(.driveEject, in: resolved(.removableVolume, facts: [.fatOrExFAT])))
        #expect(fat.alternate?.command == .driveEjectForWindows)
        #expect(fat.alternate?.suppressesKeyEquivalents == true)
        let apfs = try #require(MenuText.topLevelItem(.driveEject, in: resolved(.removableVolume)))
        #expect(apfs.alternate == nil)
    }

    @Test func networkVolumeAndHost() {
        #expect(text(.networkVolume, facts: [.smb, .passwordSaved]) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess server.add network.reconnectAtLogin network.forgetPassword | network.copyServerAddress edit.copyAsUNCPath edit.copyAsPath | tools.openInTerminal tools.analyzeDiskSpace | network.disconnect | file.properties")
        #expect(text(.networkHost) == "file.open file.openInNewTab file.openInNewWindow | network.connectAs network.mapNetworkDrive | server.add file.pinToQuickAccess network.copyServerAddress | file.properties")
        #expect(text(.networkHost, facts: [.offersScreenSharing, .offersRemoteDesktop, .offersSSH, .offersWebpage, .connected]) == "file.open file.openInNewTab file.openInNewWindow | network.connectAs network.mapNetworkDrive network.shareScreen network.remoteDesktop network.connectSSH network.openDeviceWebpage | server.add file.pinToQuickAccess network.copyServerAddress | network.disconnect | file.properties")
        #expect(text(.savedNetworkLocation) == "file.open file.openInNewTab file.openInNewWindow | file.rename network.removeNetworkLocation | network.copyServerAddress | file.properties")
        #expect(text(.networkBackground) == "view.layoutMenu sort.menu view.refresh | network.connectToServer network.mapNetworkDrive network.disconnectNetworkDrive | network.settings")
    }

    // MARK: Trash, Home, This Mac

    @Test func trash() {
        #expect(text(.trashBackground) == "view.layoutMenu sort.menu group.menu view.refresh | edit.undo edit.redo | trash.restoreAll trash.empty | trash.settings")
        #expect(text(.trashItem) == "trash.restore trash.restoreTo | file.quickLook edit.cut | file.deletePermanently | file.properties")
        #expect(MenuText.topLevelItem(.trashRestore, in: resolved(.trashItem))?.isDefault == true)
    }

    @Test func homePage() {
        #expect(text(.homePinnedFolder) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess nav.movePinUp nav.movePinDown | edit.copy edit.paste | edit.copyAsPath share.shareMenu tools.openInTerminal | file.tags file.editTags | file.properties")
        #expect(MenuText.topLevelItem(.filePinToQuickAccess, in: resolved(.homePinnedFolder))?.title == .variant(.alternate))
        #expect(text(.homeFrequentFolder) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess file.removeFromQuickAccess | edit.copyAsPath tools.openInTerminal | file.properties")
        #expect(text(.homeFavorite) == "file.open file.openWith file.openFileLocation file.quickLook | file.addToFavorites | share.shareMenu edit.copyAsPath | file.tags file.editTags | file.properties")
        #expect(MenuText.topLevelItem(.fileAddToFavorites, in: resolved(.homeFavorite))?.title == .variant(.alternate))
        #expect(text(.homeRecentItem) == "file.open file.openWith file.openFileLocation file.quickLook | file.removeFromRecent file.addToFavorites | share.shareMenu edit.copyAsPath | file.tags file.editTags | file.properties")
        #expect(text(.homeRecommended) == "file.open file.openFileLocation | file.removeFromRecent")
        #expect(text(.homeQuickAccessHeader) == "nav.resetDefaultPins nav.importFinderFavorites | view.customizeHome")
        #expect(text(.homeRecentHeader) == "tools.clearHistory | view.customizeHome")
        #expect(text(.homeSectionHeader) == "view.customizeHome")
        #expect(text(.homeBackground) == "view.filterMenu view.refresh | view.customizeHome | tools.clearHistory")
    }

    @Test func thisMac() {
        #expect(text(.thisMacStandardFolder) == "file.open file.openInNewTab file.openInNewWindow | edit.copy edit.paste | file.pinToQuickAccess share.shareMenu archive.compressToMenu edit.copyAsPath | tools.openInTerminal tools.analyzeDiskSpace | file.moreOptionsMenu | file.properties")
        #expect(text(.thisMacBackground) == "view.layoutMenu sort.menu group.menu view.refresh | network.connectToServer network.mapNetworkDrive network.disconnectNetworkDrive network.addNetworkLocation | drive.ejectAll | tools.diskUtility tools.aboutThisMac")
    }

    // MARK: Navigation pane (§5.19)

    @Test func navigationPaneNodes() {
        #expect(text(.navigationHome) == "file.openInNewTab file.openInNewWindow | view.customizeHome | nav.showHome")
        #expect(text(.navigationGallery) == "file.openInNewTab file.openInNewWindow | view.manageCollection | nav.showGallery")
        #expect(text(.navigationCloudRoot) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess | cloud.downloadNow cloud.keepOnDevice cloud.freeUpSpaceInCloud | cloud.openProviderApp | edit.copyAsPath tools.openInTerminal | file.properties")
        #expect(text(.navigationCloudRoot, facts: [.iCloud]).contains("cloud.openProviderApp cloud.iCloudSettings |"))
        #expect(text(.navigationThisMac) == "nav.expand | file.openInNewTab file.openInNewWindow | file.pinToQuickAccess | network.connectToServer network.mapNetworkDrive network.disconnectNetworkDrive network.addNetworkLocation | drive.ejectAll | tools.diskUtility tools.aboutThisMac | nav.showThisMac")
        #expect(text(.navigationNetwork, facts: [.nodeExpanded]) == "nav.collapse | file.openInNewTab file.openInNewWindow | file.pinToQuickAccess | network.connectToServer network.mapNetworkDrive network.disconnectNetworkDrive | network.settings | nav.showNetwork")
        #expect(text(.navigationLibrariesRoot) == "file.open file.openInNewTab file.openInNewWindow | tools.newLibrary tools.restoreDefaultLibraries | nav.showLibraries")
        #expect(text(.navigationLibrary) == "file.open file.openInNewTab file.openInNewWindow | tools.manageLibrary tools.setSaveLocation tools.optimizeLibraryFor | edit.paste | tools.libraryShowInNavigationPane tools.changeLibraryIcon tools.restoreLibrarySettings | file.rename tools.deleteLibrary | file.properties")
        #expect(text(.library) == text(.navigationLibrary))
        #expect(text(.navigationTagsHeader) == "nav.showTags | nav.settings")
        #expect(text(.navigationWorkspacesHeader) == "workspace.saveTabs | nav.showWorkspaces | nav.settings")
        #expect(text(.navigationWorkspace).hasPrefix("workspace.open workspace.openInNewWindow | workspace.update | workspace.rename workspace.symbol"))
        #expect(text(.navigationWorkspace).hasSuffix("| workspace.moveUp workspace.moveDown | workspace.delete"))
        #expect(text(.serversHeader) == "server.showAll server.checkAgain | server.new server.newGroup server.importSSH | nav.showServers | nav.settings")
        #expect(text(.server) == "server.open server.connect server.openInNewTab | server.checkAgain server.disconnect | server.edit server.rename server.duplicate server.copyAddress | server.moveUp server.moveDown | server.remove")
        #expect(text(.serverGroup) == "server.open server.openInNewTab | server.new server.checkAgain | server.rename server.moveUp server.moveDown | server.remove")
        #expect(text(.serverWay) == "server.open server.openInNewTab | server.makeDefault server.checkAgain server.disconnect | server.edit server.copyAddress")
        #expect(text(.navigationTrash) == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess | trash.empty | trash.settings | nav.showTrash")
        #expect(text(.navigationBackground) == "nav.showLibraries nav.showAllFolders nav.expandToOpenFolder | nav.showHome nav.showGallery nav.showThisMac nav.showNetwork nav.showServers nav.showWorkspaces nav.showTags nav.showTrash | nav.resetSectionOrder | nav.resetDefaultPins nav.importFinderFavorites | nav.settings")
    }

    /// PANE-169: only the heading of a section offers the moves; the other rows and pages with the
    /// same menu don't.
    @Test func sectionHeadingsOfTheNavigationPane() {
        let order = "nav.moveSectionUp nav.moveSectionDown nav.resetSectionOrder"
        #expect(text(.navigationTagsHeader, facts: [.sectionHeading]) == "nav.showTags | \(order) | nav.settings")
        #expect(text(.navigationWorkspacesHeader, facts: [.sectionHeading]) == "workspace.saveTabs | nav.showWorkspaces | \(order) | nav.settings")
        #expect(text(.serversHeader, facts: [.sectionHeading]).hasSuffix("| nav.showServers | \(order) | nav.settings"))
        #expect(text(.navigationBackground, facts: [.sectionHeading]).contains("nav.showTrash | \(order) | nav.resetDefaultPins"))
        #expect(MenuLayout.menuBarContains(.navResetSectionOrder))
        for command: CommandID in [.navMoveSectionUp, .navMoveSectionDown] {
            #expect(MenuLayout.menuBarExclusions.contains(command) && !MenuLayout.menuBarContains(command))
            LocalizationOverride.withLanguage("de") {
                let server: CommandID = command == .navMoveSectionUp ? .serverMoveUp : .serverMoveDown
                #expect(CommandCatalog.descriptor(for: command)?.title == CommandCatalog.descriptor(for: server)?.title, "the wording of the servers")
            }
        }
    }

    /// PANE-029: the folder node.
    @Test func navigationFolder() throws {
        #expect(text(.navigationFolder) == "nav.expand | file.open file.openInNewTab file.openInNewWindow | edit.cut edit.copy edit.paste file.rename | file.pinToQuickAccess share.shareMenu archive.compressToMenu edit.copyAsPath | tools.openInTerminal tools.analyzeDiskSpace | file.newFolder | file.tags file.editTags | file.moreOptionsMenu | file.moveToTrash | file.properties")
        let commands = MenuLayout.commandIDs(in: resolved(.navigationFolder))
        #expect(commands.last == .fileProperties)
        #expect(!commands.contains(.toolsAddToDock))
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.title(of: .editCopyAsPath) == "Als Pfad kopieren")
            #expect(CommandCatalog.title(of: .fileProperties) == "Eigenschaften\u{00A0}…")
        }
    }

    /// PANE-030: pinned folder, and a pin whose target is missing.
    @Test func navigationPins() {
        let pin = text(.navigationPin)
        #expect(pin == "file.open file.openInNewTab file.openInNewWindow | file.pinToQuickAccess nav.movePinUp nav.movePinDown | edit.copy edit.paste file.rename | share.shareMenu archive.compressToMenu edit.copyAsPath tools.openInTerminal tools.analyzeDiskSpace | file.tags file.editTags | file.moreOptionsMenu | file.moveToTrash | file.properties")
        #expect(!pin.contains("edit.cut"))
        LocalizationOverride.withLanguage("de") {
            #expect(CommandCatalog.descriptor(for: .filePinToQuickAccess)?.title(for: MenuText.topLevelItem(.filePinToQuickAccess, in: resolved(.navigationPin))?.title ?? .standard) == "Von Schnellzugriff lösen")
        }
        #expect(text(.navigationMissingPin) == "file.pinToQuickAccess | file.properties")
    }

    /// PANE-031: volume nodes start with Expand/Collapse, Format and Encrypt sit in the bottom groups.
    @Test func navigationVolumes() {
        let removable = text(.navigationRemovableVolume, facts: [.supportsEncryption])
        #expect(removable.hasPrefix("nav.expand | file.open file.openInNewTab file.openInNewWindow drive.eject |"))
        #expect(!text(.navigationInternalVolume, facts: [.bootVolume]).contains("drive.eject"))
        #expect(text(.navigationNetworkVolume).hasPrefix("nav.expand | file.open"))
        #expect(text(.navigationNetworkHost) == text(.networkHost))
    }

    /// Tag menus with the D-56 additions.
    @Test func tagMenus() {
        #expect(text(.navigationTag) == "file.open file.openInNewTab file.openInNewWindow | nav.renameTag nav.tagColor nav.deleteTag | tag.addToFavorites nav.removeFromNavigationPane | search.save search.showAllWithColor")
        #expect(text(.navigationTag, facts: [.favoriteTag]).contains("| tag.removeFromFavorites nav.removeFromNavigationPane |"))
        #expect(text(.tagViewBackground) == "view.layoutMenu sort.menu group.menu view.refresh | nav.renameTag nav.tagColor | search.save search.copyLink search.showAllWithColor")
        #expect(text(.tagToken) == "nav.renameTag nav.tagColor | tag.addToFavorites | go.tags search.showAllWithColor | nav.deleteTag")
    }

    // MARK: Chrome (§5.20–§5.23, §5.28, §5.29)

    @Test func chromeMenus() {
        #expect(text(.breadcrumbSegment) == "file.openInNewTab file.openInNewWindow | address.copyAddress address.copyAddressAsText address.edit | file.openFileLocation tools.openInTerminal file.showInFinder file.pinToQuickAccess | file.properties | address.clearHistory")
        #expect(!text(.breadcrumbSegment, facts: [.currentSegment]).contains("file.openFileLocation"))
        #expect(MenuText.topLevelItem(.fileOpenFileLocation, in: resolved(.breadcrumbSegment))?.title == .variant(.folderLocation))
        #expect(text(.addressField) == "[textEditing] | address.pasteAndGo")
        #expect(text(.tab) == "tab.duplicate | tab.close tab.closeOthers tab.closeToRight | tab.moveToNewWindow tab.moveLeft tab.moveRight | address.copyAddress file.pinToQuickAccess compare.withTab | tab.new tab.reopenClosed")
        #expect(text(.tabStripBackground) == "tab.new tab.reopenClosed | tab.mergeAllWindows | view.alwaysShowTabBar")
        #expect(text(.columnHeader) == "column.sizeToFit column.sizeAllToFit | column.toggle | column.chooseDetails column.resetToDefault | column.moveLeft column.moveRight column.filter")
        #expect(MenuText.topLevelItem(.columnChooseDetails, in: resolved(.columnHeader))?.title == .variant(.headerMenu))
        #expect(text(.groupHeader) == "group.collapse group.collapseAll group.expandAll | group.selectAll | group.menu")
        #expect(text(.groupHeader, facts: [.trashGroupedByVolume]) == "group.collapse group.collapseAll group.expandAll | group.selectAll | trash.emptyVolume | group.menu")
        #expect(text(.statusBar) == "view.layoutDetails view.layoutLargeIcons | view.statusBarFreeSpace view.statusBarZoomSlider | window.fileOperations | view.statusBar")
        #expect(MenuText.topLevelItem(.viewStatusBar, in: resolved(.statusBar))?.title == .variant(.alternate))
        #expect(text(.commandBar) == "view.commandBarLabels view.customizeCommandBar | view.commandBar")
        #expect(text(.searchResultsBackground) == "view.layoutMenu sort.menu group.menu view.refresh | search.optionsMenu search.save search.copyLink search.close")
    }

    /// PANE-065 / §5.27: the Gallery item.
    @Test func galleryItem() {
        #expect(text(.galleryItem) == "file.open file.openWith file.quickLook | image.rotateLeft image.rotateRight image.setDesktopPicture | edit.cut edit.copy file.rename file.duplicate | share.shareMenu edit.copyAsPath file.addToFavorites | file.openFileLocation | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties | app.services")
    }

    // MARK: Construction rules

    @Test func searchResultsGetOpenFileLocationAfterTheOpenGroup() throws {
        #expect(text(.file, facts: [.searchResult]).hasPrefix("file.open file.openWith file.quickLook file.openFileLocation | edit.cut"))
        let folder = resolved(.folder, facts: [.searchResult])
        #expect(MenuText.render(folder).hasPrefix("file.open file.openInNewTab file.openInNewWindow file.openFileLocation |"))
        #expect(MenuText.topLevelItem(.fileOpenFileLocation, in: folder)?.title == .variant(.folderLocation))
        #expect(MenuText.topLevelItem(.fileOpenFileLocation, in: resolved(.file, facts: [.searchResult]))?.title == nil)
        // An alias already offers Show Original.
        #expect(MenuText.commands(resolved(.alias, facts: [.searchResult])).filter { $0 == .fileOpenFileLocation }.count == 1)
    }

    /// CMD-191: the full style inlines More Options framed by separators.
    @Test func fullStyleInlinesMoreOptions() {
        #expect(text(.file, options: .init(style: .full)) == "file.open file.openWith file.quickLook | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | file.tags file.editTags | tools.quickActions | file.print share.sendToMenu file.createAlias edit.copyPathAsMenu | share.giveAccessMenu file.restorePreviousVersions tools.checkSecurity | file.showInFinder | file.moveToTrash | file.properties | app.services")
    }

    /// CMD-205: Manage File grouping.
    @Test func manageFileGrouping() throws {
        let elements = resolved(.image, options: .init(groupManageFile: true))
        #expect(MenuText.render(elements).hasPrefix("file.open file.openWith file.edit file.quickLook | file.manageFileMenu | edit.cut edit.copy file.rename file.duplicate | share.shareMenu file.addToFavorites |"))
        let manage = try #require(MenuText.topLevelItem(.fileManageFileMenu, in: elements))
        #expect(MenuText.render(manage.children) == "archive.compressToMenu edit.copyAsPath image.rotateRight image.rotateLeft image.setDesktopPicture")
        #expect(!MenuText.render(resolved(.image)).contains("file.manageFileMenu"))
        // Cloud items stay in the provider submenu.
        let cloud = resolved(.file, facts: [.cloudItem], options: .init(groupManageFile: true))
        let provider = try #require(MenuText.topLevelItem(.cloudProviderMenu, in: cloud))
        #expect(MenuText.commands(provider.children).contains(.shareShareMenu))
        #expect(!MenuLayout.menuBarContains(.fileManageFileMenu))
    }

    /// CMD-246: the icon row.
    @Test func iconRow() {
        let file = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: .file), options: .init(clipboardCommands: .iconRow))
        #expect(file.iconRow == [.editCut, .editCopy, .fileRename, .shareShare, .fileMoveToTrash])
        #expect(MenuText.render(file.elements) == "file.open file.openWith file.quickLook | file.duplicate | archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | file.tags file.editTags | tools.quickActions | file.moreOptionsMenu | file.properties | app.services")
        let folder = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: .folder, facts: [.pasteboardHasFiles]), options: .init(clipboardCommands: .iconRow))
        #expect(folder.iconRow == [.editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash])
        let background = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: .folderBackground), options: .init(clipboardCommands: .iconRow))
        #expect(background.iconRow == [.editPaste])
        let trash = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: .trashItem), options: .init(clipboardCommands: .iconRow))
        #expect(trash.iconRow == [.editCut, .fileMoveToTrash])
        #expect(!MenuText.commands(trash.elements).contains(.fileDeletePermanently))
    }

    /// CMD-192: Option alternates while the menu is open.
    @Test(arguments: KeyBindingPreset.allCases)
    func optionAlternates(preset: KeyBindingPreset) {
        let options = ContextMenuLayout.Options(preset: preset)
        let file = resolved(.file, facts: [.pasteboardHasFiles], options: options)
        #expect(MenuText.topLevelItem(.fileOpen, in: file)?.alternate?.command == .fileOpenAndCloseWindow)
        #expect(MenuText.topLevelItem(.fileOpenWith, in: file)?.alternate?.command == .fileAlwaysOpenWith)
        #expect(MenuText.topLevelItem(.fileMoveToTrash, in: file)?.alternate?.command == .fileDeletePermanently)
        let copyAsPath = MenuText.topLevelItem(.editCopyAsPath, in: file)?.alternate?.command
        let quickLook = MenuText.topLevelItem(.fileQuickLook, in: file)?.alternate?.command
        switch preset {
        case .windows:
            #expect(copyAsPath == .editCopyAsPathUnquoted)
            #expect(quickLook == nil)
        case .finder:
            #expect(copyAsPath == nil)
            #expect(quickLook == .fileQuickLookFullScreen)
        }
        let folder = resolved(.folder, facts: [.pasteboardHasFiles], options: options)
        #expect(MenuText.topLevelItem(.editPaste, in: folder)?.alternate?.command == .editMoveItemHere)
        #expect(MenuText.topLevelItem(.toolsOpenInTerminal, in: folder)?.alternate?.command == .toolsOpenInTerminalTab)
        let more = MenuText.item(.shareSendToMenu, in: resolved(.file, facts: [.bluetoothFileExchangeInstalled], options: options))
        #expect(MenuText.topLevelItem(.shareAirDrop, in: more?.children ?? [])?.alternate?.command == .shareSendToBluetooth)
        let noBluetooth = MenuText.item(.shareSendToMenu, in: resolved(.file, options: options))
        #expect(MenuText.topLevelItem(.shareAirDrop, in: noBluetooth?.children ?? [])?.alternate == nil)
    }

    /// §1.8: every context-menu `[⌥]` alternate shares its base item's key character (per preset);
    /// Eject for Windows is paired without key equivalents (Appendix A open issue 10).
    @Test(arguments: KeyBindingPreset.allCases)
    func contextAlternatesShareTheKeyCharacter(preset: KeyBindingPreset) {
        let resolver = EffectiveShortcutResolver(preset: preset)
        for (base, alternate) in ContextMenuLayout.optionAlternates where alternate.presets.contains(preset) {
            if alternate.suppressesKeyEquivalents {
                #expect(base == .driveEject && alternate.command == .driveEjectForWindows)
                continue
            }
            let lhs = resolver.displayedShortcut(for: base)
            let rhs = resolver.displayedShortcut(for: alternate.command)
            if let lhs, let rhs {
                #expect(lhs.chord.key == rhs.chord.key, "\(preset) \(base) / \(alternate.command)")
                #expect(rhs.chord.modifiers == lhs.chord.modifiers.union(.option), "\(preset) \(base) / \(alternate.command)")
            } else {
                #expect(lhs == nil && rhs == nil, "\(preset) \(base) / \(alternate.command)")
            }
        }
    }

    @Test func hiddenCommandsAndAlternates() {
        let options = ContextMenuLayout.Options(hiddenCommands: [.fileDeletePermanently, .shareSendToMenu, .filePrint])
        let file = resolved(.file, options: options)
        #expect(MenuText.topLevelItem(.fileMoveToTrash, in: file)?.alternate == nil)
        #expect(MenuText.item(.shareSendToMenu, in: file) == nil)
        #expect(MenuText.item(.filePrint, in: file) == nil)
    }

    /// CMD-257: Mac additions off removes Quick Look, Tags, Show in Finder and Services.
    @Test func macAdditionsOff() {
        let menu = text(.file, options: .init(macAdditions: false))
        #expect(menu == "file.open file.openWith | edit.cut edit.copy file.rename file.duplicate | share.shareMenu archive.compressToMenu edit.copyAsPath file.addToFavorites | compare.withRemembered compare.remember | tools.quickActions | file.moreOptionsMenu | file.moveToTrash | file.properties")
        let more = MenuText.item(.fileMoreOptionsMenu, in: resolved(.file, options: .init(macAdditions: false)))
        let children = MenuText.commands(more?.children ?? [])
        #expect(!children.contains(.fileShowInFinder))
    }

    @Test func quickActionsInTheMainMenu() {
        let elements = resolved(.file, options: .init(quickActions: .mainMenu))
        #expect(MenuText.topLevelItem(.toolsQuickActions, in: elements)?.presentation == .inline)
        #expect(MenuText.topLevelItem(.toolsQuickActions, in: resolved(.file))?.presentation == .submenu)
        #expect(MenuText.render(elements).hasSuffix("| app.services"), "Services stay a submenu at the end (D-68)")
    }

    @Test func propertiesInTheFirstGroup() {
        #expect(text(.file, options: .init(propertiesAtBottom: false)).hasPrefix("file.open file.openWith file.quickLook file.properties | edit.cut"))
        #expect(text(.file, options: .init(propertiesAtBottom: false)).hasSuffix("file.moreOptionsMenu | file.moveToTrash | app.services"))
        #expect(text(.folderBackground, options: .init(propertiesAtBottom: false)).hasPrefix("view.layoutMenu sort.menu group.menu view.refresh file.properties |"))
    }

    @Test func targetKindFlags() {
        #expect(ContextMenuLayout.TargetKind.file.isItemMenu)
        #expect(!ContextMenuLayout.TargetKind.folderBackground.isItemMenu)
        #expect(ContextMenuLayout.TargetKind.folder.isFolderLike)
        #expect(!ContextMenuLayout.TargetKind.file.isFolderLike)
    }

    /// Resolution is cheap enough to run on every secondary click (Debug build, generous budget).
    @Test func resolutionIsFast() {
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for kind in ContextMenuLayout.TargetKind.allCases {
                for _ in 0..<10 {
                    _ = ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: kind, itemCount: 3, facts: [.allFolders, .pasteboardHasFiles]), options: .init(style: .full, groupManageFile: true))
                }
            }
        }
        // 690 resolutions; budget 4 × 1 ms each.
        #expect(elapsed < .milliseconds(690 * 4))
    }
}

/// Hidden commands stored under an alias ID and the Services position (D-56, D-68).
extension ContextMenuLayoutTests {
    @Test func hiddenAliasIDsHideTheCanonicalCommand() {
        let target = ContextMenuLayout.Target(kind: .searchResultsBackground)
        #expect(MenuLayout.commandIDs(in: ContextMenuLayout.resolve(target).elements).contains(.searchCopyLink))
        let hidden = ContextMenuLayout.resolve(target, options: .init(hiddenCommands: [.searchCopySearchLink])).elements
        #expect(!MenuLayout.commandIDs(in: hidden).contains(.searchCopyLink))
    }

    @Test(arguments: ContextMenuLayout.TargetKind.allCases)
    func servicesAlwaysEndTheMenu(kind: ContextMenuLayout.TargetKind) {
        for options in [ContextMenuLayout.Options(), .init(style: .full, clipboardCommands: .iconRow, propertiesAtBottom: false, quickActions: .mainMenu)] {
            let commands = MenuText.commands(ContextMenuLayout.resolve(ContextMenuLayout.Target(kind: kind), options: options).elements)
            if let index = commands.firstIndex(of: .appServices) {
                #expect(index == commands.count - 1, "\(kind): \(commands)")
            }
        }
    }
}
