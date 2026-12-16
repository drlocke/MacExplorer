import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDialogsUI
import ExplorerFileSystem
import ExplorerModel
import ExplorerPreview
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The sheets and windows the app's `CommandPanelPresenting` opens through ExplorerDialogsUI
    /// and ExplorerPreview, built for real over a recording dialog host (nothing appears on
    /// screen): Import Pictures and Videos (DEV-031), New Disk Image with AES-256 (DEV-039), the
    /// playlist choice of Add to Music Playlist… (DEV-149), Visual Look Up (DEV-131), Ask About
    /// This File… (DEV-136), Default Apps… (DEV-188), and the sheets that do their own work: Format…
    /// (DEV-017), Clean Up… (DEV-021), the disk image password (DEV-035), Burn Disc Image…
    /// (DEV-037), Resolve Conflicts… (DEV-068), Blur Background (DEV-132) and Summarize (DEV-135).
    /// Nothing is formatted, burnt or mounted: the tools run against recording fakes.
    @Suite(.timeLimit(.minutes(2))) struct PanelSheetsE2ETests {
        /// DEV-031: the Import sheet answers the import with the chosen options; [Open Photos]
        /// hands the import to Photos and ends the command.
        @Test func theImportSheetChoosesTheOptionsOrHandsOverToPhotos() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            var opened: [String] = []
            panels.openSystemApplication = { opened.append($0) }
            let destination = try fixture.folder("Pictures")
            let window = try await fixture.openWindow(at: fixture.home)
            let anchor = DialogAnchor(windowID: window.id)
            let request = ImportPicturesRequest(sourceName: "Camera", options: ImportPicturesOptions(destination: destination))

            let before = harness.host.presentations.count
            let answer = Task { await panels.chooseImportOptions(request, anchor: anchor) }
            let presented = try await harness.waitForPresentation(after: before, "the Import sheet")
            let sheet = try #require(try harness.coordinator.devices.currentImportSheet)
            #expect(sheet.window === presented)
            #expect(sheet.options.destination.standardizedFileURL == destination.standardizedFileURL, "the request presets the destination")
            #expect(!sheet.options.deletesAfterImport)
            sheet.deleteBox.performClick(nil)
            sheet.importButton.performClick(nil)
            guard case .importItems(let chosen) = await answer.value else {
                Issue.record("[Import] answers the import")
                return
            }
            #expect(chosen.destination.standardizedFileURL == destination.standardizedFileURL)
            #expect(chosen.deletesAfterImport, "the check box reaches the import")
            #expect(opened.isEmpty)

            let second = harness.host.presentations.count
            let handOver = Task { await panels.chooseImportOptions(request, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: second, "the second Import sheet")
            try #require(try harness.coordinator.devices.currentImportSheet).openPhotosButton.performClick(nil)
            guard case .cancelled = await handOver.value else {
                Issue.record("[Open Photos] ends the command")
                return
            }
            #expect(opened == [AppCommandPanels.photosBundleIdentifier], "Photos takes over the import")
        }

        /// DEV-039: the New Disk Image sheet offers AES-256; with matching passwords [Create]
        /// answers an encrypted image, [Cancel] nothing.
        @Test func theNewDiskImageSheetCreatesAnAES256Image() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let folder = try fixture.folder("Documents/Projects")
            let window = try await fixture.openWindow(at: folder)
            let anchor = DialogAnchor(windowID: window.id)
            let request = NewDiskImageRequest(folder: folder, options: DiskImageCreationOptions(name: "Projects"))

            let before = harness.host.presentations.count
            let answer = Task { await panels.chooseDiskImageOptions(request, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: before, "the New Disk Image sheet")
            let sheet = try #require(try harness.coordinator.devices.currentNewDiskImageSheet)
            #expect(sheet.nameField.stringValue == "Projects")
            #expect(sheet.encryptionPopUp.itemTitles.contains(DiskImageEncryption.aes256.localizedTitle), "AES-256 can be chosen")
            sheet.encryptionPopUp.selectItem(withTitle: DiskImageEncryption.aes256.localizedTitle)
            let popUpAction = try #require(sheet.encryptionPopUp.action)
            NSApp.sendAction(popUpAction, to: sheet.encryptionPopUp.target, from: sheet.encryptionPopUp)
            #expect(sheet.model.encryption == .aes256)
            for field in [sheet.passwordField, sheet.verifyField] {
                field.stringValue = "correct horse"
                NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            }
            #expect(sheet.createButton.isEnabled, "matching passwords allow [Create]")
            sheet.createButton.performClick(nil)
            guard case .create(let options) = await answer.value else {
                Issue.record("[Create] answers the options")
                return
            }
            #expect(options.name == "Projects")
            #expect(options.encryption == DiskImageEncryption.aes256)
            #expect(options.password != nil, "the image gets the typed password")

            let second = harness.host.presentations.count
            let cancelled = Task { await panels.chooseDiskImageOptions(request, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: second, "the second New Disk Image sheet")
            try #require(try harness.coordinator.devices.currentNewDiskImageSheet).cancelButton.performClick(nil)
            guard case .cancelled = await cancelled.value else {
                Issue.record("[Cancel] creates nothing")
                return
            }
        }

        /// DEV-149: Add to Music Playlist… asks for the playlist in a choice sheet; the chosen
        /// radio button is the answer.
        @Test func thePlaylistIsChosenInAChoiceSheet() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            let request = OptionChoiceRequest(title: "Add to Playlist", label: "Playlist:",
                                              options: [OptionChoiceRequest.Option(id: "road", title: "Road Trip"),
                                                        OptionChoiceRequest.Option(id: "focus", title: "Focus")],
                                              selectedID: "road", confirmTitle: "Add")
            let before = harness.host.presentations.count
            let answer = Task { await panels.chooseOption(request, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the playlist sheet")
            let sheet = try #require(try harness.coordinator.currentChoiceSheet)
            #expect(sheet.radioButtons.map(\.title) == ["Road Trip", "Focus"])
            #expect(sheet.selectedID == "road", "the request's choice is preselected")
            #expect(sheet.confirmButton.title == "Add")
            sheet.radioButtons[1].performClick(nil)
            sheet.confirmButton.performClick(nil)
            guard case .chosen(let id) = await answer.value else {
                Issue.record("[Add] answers the chosen playlist")
                return
            }
            #expect(id == "focus")
        }

        /// DEV-131: with AI actions on, Visual Look Up is offered for one selected image and opens
        /// ExplorerPreview's image viewer with the Look Up analysis; a second request brings the
        /// same viewer back, and closing it forgets it.
        @Test func visualLookUpOpensTheImageViewer() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let analyzer = FakeImageLookUp()
            fixture.environment.panels.makeImageLookUpAnalyzer = { analyzer }
            try fixture.prepareKeyboard()
            try await fixture.set(AppSettings.Keys.integrationsAiEnabled, true)
            let image = try fixture.picture("Pictures/Landmark.png")
            let (_, tab) = try await fixture.openKeyWindow(at: image.deletingLastPathComponent())
            try await fixture.select([image], in: tab)
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .imageVisualLookUp, in: context).isEnabled, "Visual Look Up is offered for one image")
            _ = await fixture.environment.menuTarget.perform(.imageVisualLookUp)?.value
            let viewer = try #require(fixture.environment.panels.visualLookUpWindows[image] ?? fixture.environment.panels.visualLookUpWindows.values.first)
            #expect(viewer.imageURL.standardizedFileURL == image.standardizedFileURL)
            await viewer.waitForAnalysis()
            #expect(analyzer.analyzed == 1, "the viewer analyses the image")
            _ = await fixture.environment.menuTarget.perform(.imageVisualLookUp)?.value
            #expect(fixture.environment.panels.visualLookUpWindows.count == 1, "one viewer per image")
            viewer.close()
            try await eventuallyOnMain(timeout: .seconds(5), "the closed viewer is released") { fixture.environment.panels.visualLookUpWindows.isEmpty }
        }

        /// DEV-136: Ask About This File… opens the Ask panel for the selected document.
        @Test func askAboutThisFileOpensTheAskPanel() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            fixture.environment.commandEnvironment.ai = AvailableAI()
            try fixture.prepareKeyboard()
            try await fixture.set(AppSettings.Keys.integrationsAiEnabled, true)
            let document = try fixture.file("Documents/Notes.txt", contents: "The meeting moved to Friday.")
            let (_, tab) = try await fixture.openKeyWindow(at: document.deletingLastPathComponent())
            try await fixture.select([document], in: tab)
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .toolsAskAboutFile, in: context).isEnabled, "Ask About This File… is available for a document")
            _ = await fixture.environment.menuTarget.perform(.toolsAskAboutFile)?.value
            let panel = try #require(try harness.coordinator.askPanel, "the Ask panel is open")
            #expect(panel.document?.standardizedFileURL == document.standardizedFileURL)
            #expect(harness.presenter.calls.contains { $0 == .orderFront(makeKey: true) || $0 == .orderFront(makeKey: false) })
            panel.window.close()
        }

        /// DEV-188: Default Apps… is enabled, opens its window with the common types, and the
        /// Settings ▸ Integrations button that performs `tools.defaultApps` is enabled too.
        @Test func defaultAppsOpensItsWindowAndTheSettingsButtonIsEnabled() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let textEdit = ApplicationInfo(url: URL(fileURLWithPath: "/System/Applications/TextEdit.app", isDirectory: true),
                                           bundleIdentifier: "com.apple.TextEdit", name: "TextEdit")
            let provider = FixedDefaultApps(application: textEdit)
            fixture.environment.panels.defaultAppsProvider = { provider }
            try fixture.prepareKeyboard()
            _ = try await fixture.openKeyWindow(at: fixture.home)
            let context = try #require(fixture.environment.menuTarget.context())
            #expect(fixture.app.dispatcher.state(of: .toolsDefaultApps, in: context).isEnabled)
            _ = await fixture.environment.menuTarget.perform(.toolsDefaultApps)?.value
            try await eventuallyOnMain(timeout: .seconds(10), "the Default Apps window opens") { (try? harness.coordinator.currentDefaultAppsSheet) != nil }
            let sheet = try #require(try harness.coordinator.currentDefaultAppsSheet)
            #expect(!sheet.model.typeRows.isEmpty, "the common types are listed")
            #expect(provider.requestedChanges.isEmpty, "opening the window changes no default")
            let settings = try harness.coordinator.makeSettingsWindow()
            #expect(settings.model.canPerform(.toolsDefaultApps), "Settings ▸ Integrations [Default Apps…] is enabled")
            settings.window.close()
            sheet.window.close()
        }

        /// DEV-017: Format… shows the Format sheet with the removable defaults (FAT32 up to
        /// 32 GB); [Start] asks the destructive confirmation with [Cancel] as the default, and
        /// Erase formats through `diskutil` (recorded). The startup disk gets no sheet.
        @Test func theFormatSheetAsksFirstAndFormatsThroughDiskutil() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let runner = RecordingProcessRunner()
            panels.makeVolumeFormatter = { VolumeFormatter(runner: runner, administrator: nil) }
            let window = try await fixture.openWindow(at: fixture.home)
            let anchor = DialogAnchor(windowID: window.id)
            let target = FormatTarget(bsdName: "disk97s1", displayName: "STICK", isWholeDisk: false, capacity: 16_000_000_000, isRemovable: true)

            let before = harness.host.presentations.count
            let answer = Task { await panels.formatDrive(target, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: before, "the Format sheet")
            let sheet = try #require(try harness.coordinator.devices.currentFormatSheet)
            #expect(sheet.model.fileSystem == .fat32, "a 16 GB stick defaults to FAT32")
            let confirmed = harness.host.presentations.count
            let start = Task { await sheet.start() }
            _ = try await harness.waitForPresentation(after: confirmed, "the erase confirmation")
            let alert = try #require(try harness.coordinator.devices.currentFormatAlert)
            #expect(alert.content.buttons.first { $0.role == .default }?.id == "cancel", "[Cancel] is the default button")
            #expect(runner.requests.isEmpty, "nothing is erased before the confirmation")
            alert.choose("erase")
            await start.value
            #expect(sheet.formatted != nil, "the drive was formatted")
            #expect(runner.requests.contains { $0.executable.path == "/usr/sbin/diskutil" && $0.arguments.contains("disk97s1") },
                    "diskutil erases the target (\(runner.requests.map(\.arguments)))")
            sheet.cancelButton.performClick(nil)
            guard case .formatted(let request) = await answer.value else {
                Issue.record("the command learns that the drive was formatted")
                return
            }
            #expect(request.target.bsdName == "disk97s1")

            let protected = FormatTarget(bsdName: "disk3s1", displayName: "Macintosh HD", isWholeDisk: false, capacity: 500_000_000_000,
                                         isRemovable: false, isInternal: true, isProtected: true)
            let shown = harness.host.presentations.count
            #expect(await panels.formatDrive(protected, anchor: anchor) == .cancelled, "the startup disk is refused")
            #expect(harness.host.presentations.count == shown, "without a sheet")
        }

        /// DEV-021: Clean Up… of a local volume shows the checklist sheet for that volume; its
        /// MacExplorer caches are the environment's own archive folder, never the test runner's
        /// temporary files. [Cancel] ends the command without cleaning.
        @Test func cleanUpShowsTheChecklistOfTheVolume() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let root = try fixture.folder("Volumes/Data")
            try fixture.file("Volumes/Data/old.txt")
            let volume = VolumeRecord(id: VolumeID(rawValue: "TEST-CLEANUP"), mountPoint: root, name: "Data", fileSystemType: "apfs", kind: .externalDisk,
                                      isRemovable: true, isEjectable: true)
            let window = try await fixture.openWindow(at: fixture.home)
            let coordinator = try harness.coordinator
            #expect(coordinator.cleanUpDialogs.archiveTemporaryRoot.standardizedFileURL
                        == fixture.environment.configuration.resolvedArchiveTemporaryRoot.standardizedFileURL,
                    "the archive copies counted are the environment's")
            #expect(coordinator.cleanUpDialogs.archiveTemporaryRoot.standardizedFileURL != ArchiveTemporaryStore.defaultRoot.standardizedFileURL,
                    "not the test runner's TMPDIR/MacExplorer/archives")
            let before = harness.host.presentations.count
            let answer = Task { await panels.cleanUp(volume: volume, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the Clean Up sheet")
            let sheet = try #require(coordinator.cleanUpDialogs.currentSheet)
            #expect(sheet.model.scope.volumeRoot.standardizedFileURL == root.standardizedFileURL, "the sheet cleans the chosen volume")
            sheet.cancelButton.performClick(nil)
            #expect(await answer.value == .cancelled)
            #expect(fixture.namesOnDisk(in: root) == ["old.txt"], "nothing was cleaned")
        }

        /// DEV-035: the password sheet of an encrypted image answers the typed password and the
        /// keychain choice; after a wrong password it says so; [Cancel] mounts nothing.
        @Test func theDiskImagePasswordSheetAnswersThePassword() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            let anchor = DialogAnchor(windowID: window.id)
            let before = harness.host.presentations.count
            let answer = Task { await panels.askDiskImagePassword(imageName: "Secret.dmg", isRetry: true, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: before, "the password sheet")
            let sheet = try #require(try harness.coordinator.devices.currentPasswordSheet)
            #expect(sheet.messageLabel.stringValue.contains("Secret.dmg"))
            #expect(!sheet.problemLabel.isHidden, "a retry says that the last password was wrong")
            sheet.passwordField.stringValue = "correct horse"
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: sheet.passwordField)
            sheet.rememberBox.state = .on
            sheet.okButton.performClick(nil)
            guard case .entered(let password, let remembers) = await answer.value else {
                Issue.record("[OK] answers the password")
                return
            }
            #expect(password == DiskPassword("correct horse"))
            #expect(remembers, "Remember password in my keychain reaches the mount")

            let second = harness.host.presentations.count
            let cancelled = Task { await panels.askDiskImagePassword(imageName: "Secret.dmg", isRetry: false, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: second, "the second password sheet")
            try #require(try harness.coordinator.devices.currentPasswordSheet).cancelButton.performClick(nil)
            #expect(await cancelled.value == .cancelled)
        }

        /// DEV-037: Burn Disc Image… chooses the burner and the options (both checked by
        /// default) in its sheet.
        @Test func theBurnSheetChoosesTheBurnerAndTheOptions() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            let burners = [OpticalDrive(id: "IODVDServices/1", name: "Internal DVD", canWriteCD: true, canWriteDVD: true),
                           OpticalDrive(id: "IODVDServices/2", name: "External BD", canWriteCD: true, canWriteDVD: true, canWriteBD: true)]
            let before = harness.host.presentations.count
            let answer = Task { await panels.chooseBurnOptions(imageName: "Backup.iso", burners: burners, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the Burn Disc Image sheet")
            let sheet = try #require(try harness.coordinator.devices.currentBurnSheet)
            #expect(sheet.burnerPopUp.numberOfItems == 2)
            #expect(sheet.verifyBox.state == .on && sheet.ejectBox.state == .on, "both options start checked")
            sheet.burnerPopUp.selectItem(at: 1)
            if let action = sheet.burnerPopUp.action { NSApp.sendAction(action, to: sheet.burnerPopUp.target, from: sheet.burnerPopUp) }
            sheet.verifyBox.performClick(nil)
            sheet.burnButton.performClick(nil)
            guard case .burn(let burner, let options) = await answer.value else {
                Issue.record("[Burn] answers the burner")
                return
            }
            #expect(burner.id == "IODVDServices/2")
            #expect(!options.verifies && options.ejects)
        }

        /// DEV-068: Resolve Conflicts… lists the current and the conflicting version; Keep Both
        /// saves the other version as a copy and resolves the conflict.
        @Test func resolveConflictsKeepsBothVersions() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let item = try fixture.file("Documents/Plan.txt", contents: "mine")
            let store = ScriptedVersionStore(versions: [
                CloudFileVersion(id: "current", isCurrent: true, modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_000), savingComputer: "This Mac", contentsURL: item),
                CloudFileVersion(id: "v2", isCurrent: false, modificationDate: Date(timeIntervalSinceReferenceDate: 800_000_100), savingComputer: "Alex’s iMac", contentsURL: item),
            ])
            panels.makeConflictResolver = { CloudConflictResolver(store: store) }
            let window = try await fixture.openWindow(at: item.deletingLastPathComponent())
            let before = harness.host.presentations.count
            let answer = Task { await panels.resolveCloudConflicts(of: item, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the Resolve Conflicts sheet")
            let sheet = try #require(try harness.coordinator.cloud.currentConflictsSheet)
            #expect(sheet.versions.map(\.id) == ["current", "v2"], "the current version first, then the conflict")
            sheet.tableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            sheet.keepBothButton.performClick(nil)
            #expect(await answer.value == .completed)
            #expect(store.actions.contains("copy v2"), "the other version is saved as a copy (\(store.actions))")
            #expect(store.actions.contains { $0.hasPrefix("resolve") }, "the conflict is resolved")
        }

        /// DEV-132: Blur Background shows its editor sheet for the image; [Cancel] changes
        /// nothing. Its Trash is the environment's stand-in Trash, never the user's.
        @Test func blurBackgroundShowsItsEditor() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let image = try fixture.picture("Pictures/Portrait.png")
            let window = try await fixture.openWindow(at: image.deletingLastPathComponent())
            let before = harness.host.presentations.count
            let answer = Task { await panels.blurBackground(image, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the Blur Background sheet")
            let sheet = try #require(try harness.coordinator.currentBlurSheet)
            #expect(sheet.imageURL.standardizedFileURL == image.standardizedFileURL)
            sheet.cancelButton.performClick(nil)
            #expect(await answer.value == .cancelled)
            #expect(fixture.namesOnDisk(in: image.deletingLastPathComponent()) == ["Portrait.png"], "nothing was saved or replaced")
            let trash = try #require(fixture.environment.configuration.trashFolder)
            let moved = try FolderItemTrash(folder: trash).trashItem(at: try fixture.file("Pictures/Spare.png"))
            #expect(moved.deletingLastPathComponent().standardizedFileURL == trash.standardizedFileURL, "the stand-in Trash receives replaced originals")
        }

        /// DEV-135: Summarize opens the panel and streams the summary of a local document.
        @Test func summarizeStreamsIntoItsPanel() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            panels.aiActions = AIActions(model: ScriptedLanguageModel(answer: "The meeting moved to Friday."))
            let document = try fixture.file("Documents/Minutes.txt", contents: "The weekly meeting moves from Thursday to Friday at ten.")
            let window = try await fixture.openWindow(at: document.deletingLastPathComponent())
            #expect(await panels.summarize(document, anchor: DialogAnchor(windowID: window.id)) == .completed)
            let panel = try #require(try harness.coordinator.summaryPanels.last, "the Summarize panel is open")
            #expect(panel.document.standardizedFileURL == document.standardizedFileURL)
            try await eventuallyOnMain(timeout: .seconds(10), "the summary streams in (\(panel.summary))") { panel.isFinished }
            #expect(panel.summary.contains("Friday"))
            panel.window.close()
        }

        /// MAC-G030, MAC-G031: the checklist sheet shows the request's groups with their initial
        /// states and answers the checked rows; its cancel button answers cancelled.
        @Test func theChecklistSheetAnswersTheCheckedRows() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            let request = ChecklistRequest(title: "Bring your Finder favorites?", message: "Pick the folders to pin.", groups: [
                ChecklistRequest.Group(id: "favorites", title: "Favorites", rows: [
                    ChecklistRequest.Row(id: "apps", title: "Applications", detail: "/Applications", symbolName: "app"),
                    ChecklistRequest.Row(id: "projects", title: "Projects", isChecked: false),
                ]),
                ChecklistRequest.Group(id: "servers", title: "Server favorites (1)", rows: [ChecklistRequest.Row(id: "nas", title: "smb://nas.local")]),
            ], confirmTitle: "Import", cancelTitle: "Skip")
            let before = harness.host.presentations.count
            let answer = Task { await panels.chooseChecklist(request, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: before, "the checklist")
            let sheet = try #require(try harness.coordinator.currentChecklistSheet)
            #expect(sheet.groupHeadings.map(\.stringValue) == ["Favorites", "Server favorites (1)"])
            #expect(sheet.checkboxes.map { $0.state == .on } == [true, false, true], "the rows start as the request says")
            #expect(sheet.cancelButton.title == "Skip")
            sheet.checkboxes[0].performClick(nil)
            sheet.checkboxes[1].performClick(nil)
            sheet.confirmButton.performClick(nil)
            #expect(await answer.value == .chosen(["projects", "nas"]))

            let second = harness.host.presentations.count
            let skipped = Task { await panels.chooseChecklist(request, anchor: DialogAnchor(windowID: window.id)) }
            _ = try await harness.waitForPresentation(after: second, "the second checklist")
            try #require(try harness.coordinator.currentChecklistSheet).cancelButton.performClick(nil)
            #expect(await skipped.value == .cancelled)
        }

        /// DEV-024: Unlock asks for the current password with "Remember this password in my
        /// keychain"; Encrypt asks for a new password with verification and refuses a mismatch.
        @Test func theVolumePasswordSheetFollowsItsPurpose() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            let anchor = DialogAnchor(windowID: window.id)
            let unlock = VolumePasswordRequest(purpose: .unlock, volumeName: "KINGSTON", title: "Unlock “KINGSTON”",
                                               message: "Enter the password to unlock “KINGSTON”.", confirmTitle: "Unlock")
            let before = harness.host.presentations.count
            let unlocked = Task { await panels.askVolumePassword(unlock, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: before, "the Unlock sheet")
            let sheet = try #require(try harness.coordinator.devices.currentVolumePasswordSheet)
            #expect(sheet.newField == nil && sheet.verifyField == nil, "Unlock asks for the current password only")
            let current = try #require(sheet.currentField)
            current.stringValue = "s3cret"
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: current)
            try #require(sheet.keychainBox).state = .on
            sheet.confirmButton.performClick(nil)
            guard case .entered(let answer) = await unlocked.value else {
                Issue.record("[Unlock] answers the password")
                return
            }
            #expect(answer.currentPassword == DiskPassword("s3cret"))
            #expect(answer.remembersInKeychain)

            let encrypt = VolumePasswordRequest(purpose: .encrypt, volumeName: "KINGSTON", title: "Encrypt “KINGSTON”",
                                                message: "Choose a password for “KINGSTON”.", confirmTitle: "Encrypt")
            let second = harness.host.presentations.count
            let encrypted = Task { await panels.askVolumePassword(encrypt, anchor: anchor) }
            _ = try await harness.waitForPresentation(after: second, "the Encrypt sheet")
            let encryptSheet = try #require(try harness.coordinator.devices.currentVolumePasswordSheet)
            let new = try #require(encryptSheet.newField)
            let verify = try #require(encryptSheet.verifyField)
            #expect(encryptSheet.currentField == nil && encryptSheet.keychainBox == nil)
            for (field, text) in [(new, "first"), (verify, "second")] {
                field.stringValue = text
                NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            }
            encryptSheet.confirmButton.performClick(nil)
            await settle(200)
            #expect(harness.host.visible.contains { $0.window === encryptSheet.window }, "a verification that does not match keeps the sheet open")
            verify.stringValue = "first"
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: verify)
            encryptSheet.confirmButton.performClick(nil)
            guard case .entered(let chosen) = await encrypted.value else {
                Issue.record("[Encrypt] answers the new password")
                return
            }
            #expect(chosen.newPassword == DiskPassword("first"))
        }

        /// NAV-049, DEV-044: the progress sheet shows the message; Cancel calls back once, and the
        /// command closes the sheet when its work ends.
        @Test func theProgressSheetCancelsOnceAndCloses() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let panels: AppCommandPanels = fixture.environment.panels
            let window = try await fixture.openWindow(at: fixture.home)
            var cancels = 0
            let before = harness.host.presentations.count
            let sheet = try #require(panels.showProgress(ProgressSheetRequest(message: "Connecting to “nas”…"), anchor: DialogAnchor(windowID: window.id)) {
                cancels += 1
            })
            _ = try await harness.waitForPresentation(after: before, "the progress sheet")
            let shown = try #require(try harness.coordinator.currentProgressSheet)
            #expect(shown.messageLabel.stringValue == "Connecting to “nas”…")
            shown.cancelButton.performClick(nil)
            shown.cancelButton.performClick(nil)
            #expect(cancels == 1, "Cancel calls back once")
            sheet.close()
            sheet.close()
            #expect(shown.isClosed)
        }

        /// OPS-102: File ▸ New ▸ Alias… runs the New Alias wizard of the app's dialog coordinator,
        /// never the folder picker. A location that does not exist stays on step 1 with "MacExplorer
        /// can’t find “…”."; step 2 starts with the target's name; Finish creates an alias with the
        /// typed name, an address becomes an internet shortcut, and Cancel creates nothing.
        @Test func newAliasRunsTheWizardAndCreatesWhatItAnswers() async throws {
            let harness = try await DialogHarness.make()
            defer { harness.tearDown() }
            let fixture = harness.fixture
            let report = try fixture.file("Documents/Report.pdf", contents: "report")
            let folder = try fixture.folder("Documents/Links")
            try fixture.prepareKeyboard()
            let (_, tab) = try await fixture.openKeyWindow(at: folder)

            func runWizard(_ answer: (NewAliasWizardSheet) async throws -> Void) async throws {
                let before = harness.host.presentations.count
                let command = Task { _ = await fixture.environment.menuTarget.perform(.fileNewAlias)?.value }
                let presented = try await harness.waitForPresentation(after: before, "the New Alias wizard")
                let wizard = try #require(try harness.coordinator.items.currentAliasWizard)
                #expect(wizard.window === presented, "the wizard is the sheet File ▸ New ▸ Alias… shows")
                #expect(wizard.model.request.folder.standardizedFileURL == folder.standardizedFileURL, "aliases are created in the tab's folder")
                try await answer(wizard)
                await command.value
                try await fixture.waitForOperations()
                #expect(harness.host.presentations.count == before + 1, "only the wizard is shown, no folder picker")
            }
            func type(_ text: String, into field: NSTextField) {
                field.stringValue = text
                NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            }

            // An alias with the typed name.
            try await runWizard { wizard in
                #expect(wizard.model.step == .location)
                type("Missing/Nowhere.pdf", into: wizard.locationField)
                await wizard.next()
                #expect(wizard.model.step == .location, "an unknown location stays on step 1")
                #expect(wizard.model.locationProblem?.contains("Missing/Nowhere.pdf") == true, "and says what cannot be found: \(wizard.model.locationProblem ?? "")")
                type(report.path(percentEncoded: false), into: wizard.locationField)
                await wizard.next()
                #expect(wizard.model.step == .name)
                #expect(wizard.nameField.stringValue == "Report.pdf", "step 2 starts with the target's name")
                type("Quarterly Report", into: wizard.nameField)
                await wizard.next()
            }
            let alias = folder.appending(component: "Quarterly Report")
            try await eventuallyOnMain(timeout: .seconds(10), "the alias is created with the typed name") {
                FileManager.default.fileExists(atPath: alias.path(percentEncoded: false))
            }
            #expect(try alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true, "Finish creates an alias, not a copy")
            let resolved = try URL(resolvingAliasFileAt: alias)
            #expect(resolved.resolvingSymlinksInPath().path == report.resolvingSymlinksInPath().path, "the alias leads to the original")

            // An address becomes an internet shortcut.
            try await runWizard { wizard in
                type("https://example.com", into: wizard.locationField)
                await wizard.next()
                #expect(wizard.model.step == .name)
                #expect(wizard.nameField.stringValue == "example.com", "the host is the suggested name")
                await wizard.next()
            }
            try await eventuallyOnMain(timeout: .seconds(10), "the internet shortcut is created") {
                fixture.namesOnDisk(in: folder).contains { $0.hasPrefix("example.com.") }
            }

            // Cancel creates nothing.
            let names = fixture.namesOnDisk(in: folder)
            try await runWizard { wizard in
                type(report.path(percentEncoded: false), into: wizard.locationField)
                await wizard.next()
                wizard.cancelButton.performClick(nil)
            }
            #expect(fixture.namesOnDisk(in: folder) == names, "Cancel creates nothing")
            _ = tab
        }
    }
}
