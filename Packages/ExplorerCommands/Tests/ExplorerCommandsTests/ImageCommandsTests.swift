import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// The image commands (DEV-131 … DEV-146, MAC-G009, CMD-257) against the recording image
/// services; the jobs are run outside the engine.
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ImageCommandsTests {
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make(settings: settings)
        fixture.files(["a.jpg", "b.png", "c.heic", "scan.pdf", "notes.txt", "clip.gif"], in: "Pictures")
        let window = try await fixture.openWindow(at: "Pictures")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: MAC-G009, DEV-145

    @Test func rotateIsOfferedForImagesAndRotatesInOneJob() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        #expect(fixture.state(.imageRotateLeft).isEnabled)
        #expect(fixture.state(.imageRotateRight).isEnabled)
        #expect(await fixture.perform(.imageRotateRight) == .performed)
        let context = RecordingOperationContext()
        let outcome = try await fixture.runLastJob(context: context)
        #expect(fixture.images.calls == ["rotate:right:a.jpg,b.png"])
        #expect(outcome.affectedItems.map(\.lastPathComponent) == ["a.jpg", "b.png"])
        #expect(context.progress.last?.completedItems == 2)
        try await fixture.select(["Pictures/notes.txt"], in: tab)
        #expect(!fixture.state(.imageRotateLeft).isEnabled, "not an image")
    }

    /// DEV-145: a completed rotation registers one undo step that turns the images back; Redo
    /// turns them again.
    @Test func rotationIsUndoneByTurningTheImagesBack() async throws {
        let (fixture, _, tab) = try await setup()
        let images = [fixture.url("Pictures/a.jpg"), fixture.url("Pictures/b.png")]
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome(affectedItems: images) }
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        #expect(await fixture.perform(.imageRotateRight) == .performed)
        try await eventuallyOnMain("the rotation registers its undo step") { fixture.app.undo.canUndo }
        #expect(fixture.app.undo.undoActionName == CommandCatalog.title(of: .imageRotateRight))
        _ = try await fixture.runLastJob()
        #expect(await fixture.perform(.editUndo) == .performed)
        try await eventuallyOnMain("the undo submits the inverse rotation") { fixture.submittedJobs.count == 2 }
        _ = try await fixture.runLastJob()
        #expect(fixture.images.calls == ["rotate:right:a.jpg,b.png", "rotate:left:a.jpg,b.png"])
        try await eventuallyOnMain("redo becomes available") { fixture.app.undo.canRedo }
        #expect(await fixture.perform(.editRedo) == .performed)
        try await eventuallyOnMain("the redo rotates again") { fixture.submittedJobs.count == 3 }
        _ = try await fixture.runLastJob()
        #expect(fixture.images.calls.last == "rotate:right:a.jpg,b.png")
    }

    @Test func aCancelledRotationRegistersNoUndo() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome(wasCancelled: true) }
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        await fixture.perform(.imageRotateLeft)
        await fixture.settle()
        #expect(!fixture.app.undo.canUndo)
    }

    @Test func failedRotationsAreListedAsFailures() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.images.state.update { $0.failing = [fixture.url("Pictures/a.jpg")] }
        try await fixture.select(["Pictures/a.jpg", "Pictures/c.heic"], in: tab)
        await fixture.perform(.imageRotateLeft)
        let outcome = try await fixture.runLastJob()
        #expect(outcome.affectedItems.map(\.lastPathComponent) == ["c.heic"])
        #expect(outcome.failures.map(\.item?.lastPathComponent) == ["a.jpg"])
    }

    @Test func imageCommandsAreDisabledInTheTrash() async throws {
        let (fixture, _, _) = try await setup()
        let trash = try await fixture.openWindow(at: .trash)
        #expect(!fixture.app.dispatcher.state(of: .imageRotateLeft, in: fixture.context(trash)).isEnabled)
    }

    // MARK: DEV-144

    /// One display (injected, so a Mac with several displays does not add the display question
    /// of `severalImagesOfferTheDisplayChoice`).
    @Test func setDesktopPictureUsesOneImageOrAsksForSeveral() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.environment.displayCount = { 1 }
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        await fixture.perform(.imageSetDesktopPicture)
        #expect(fixture.dialogs.calls.isEmpty)
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "rotate") }
        await fixture.perform(.imageSetDesktopPicture)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the question")
            return
        }
        #expect(request.message == CommandTexts.desktopPictureQuestion(2))
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.imageSetDesktopPicture) == .cancelled)
        #expect(fixture.images.calls == ["desktop:1:first", "desktop:2:rotate"])
    }

    /// DEV-144: with several images on a Mac with more than one display, the second question
    /// sets the pictures on all displays or this display only.
    @Test func severalImagesOfferTheDisplayChoice() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.environment.displayCount = { 2 }
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png", "Pictures/c.heic"], in: tab)
        var answers = ["rotate", "this"]
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: answers.isEmpty ? "cancel" : answers.removeFirst()) }
        #expect(await fixture.perform(.imageSetDesktopPicture) == .performed)
        let questions = fixture.dialogs.calls.compactMap { call -> AlertRequest? in
            if case .showAlert(let request) = call { return request }
            return nil
        }
        #expect(questions.map(\.message) == [CommandTexts.desktopPictureQuestion(3), CommandTexts.desktopPictureDisplaysQuestion])
        #expect(questions.last?.buttons.map(\.id) == ["all", "this", "cancel"])
        answers = ["first", "all"]
        await fixture.perform(.imageSetDesktopPicture)
        #expect(fixture.images.calls == ["desktop:3:rotate:thisDisplay", "desktop:3:first"])
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTexts.desktopPictureAllDisplaysButton == "All Displays")
            #expect(CommandTexts.desktopPictureThisDisplayButton == "This Display")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CommandTexts.desktopPictureAllDisplaysButton == "Alle Displays")
            #expect(CommandTexts.desktopPictureThisDisplayButton == "Dieses Display")
        }
    }

    @Test func oneDisplayAsksNoDisplayQuestion() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.environment.displayCount = { 1 }
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "rotate") }
        await fixture.perform(.imageSetDesktopPicture)
        #expect(fixture.dialogs.calls.count == 1)
        #expect(fixture.images.calls == ["desktop:2:rotate"])
    }

    // MARK: CMD-257

    @Test func convertImageAsksForTheFormatAndSelectsTheCopies() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/c.heic"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: ImageConversionFormat.jpeg.rawValue) }
        #expect(await fixture.perform(.imageConvert) == .performed)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the format choice")
            return
        }
        #expect(request.buttons.map(\.id) == ImageConversionFormat.allCases.map(\.rawValue) + ["cancel"])
        let outcome = try await fixture.runLastJob()
        #expect(fixture.images.calls == ["convert:jpeg:1"])
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["c.jpg"])
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.imageConvert) == .cancelled)
    }

    @Test func createPDFMakesOneDocumentOfTheImages() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        await fixture.perform(.imageCreatePDF)
        let outcome = try await fixture.runLastJob()
        #expect(fixture.images.calls == ["pdf:2"])
        #expect(outcome.createdItems.map(\.lastPathComponent) == ["a.pdf"])
    }

    // MARK: DEV-130, DEV-132, DEV-134

    /// DEV-134: the job's undo record moves the new images to the Trash.
    @Test func removeBackgroundIsUndoneByTrashingTheNewImages() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        await fixture.perform(.imageRemoveBackground)
        let outcome = try await fixture.runLastJob()
        let record = try #require(outcome.undo)
        #expect(record.kind == .newDocument)
        #expect(record.items.map(\.before) == [.absent])
        #expect(record.inverseSteps.count == 1)
        guard case .moveToTrash(let state, _)? = record.inverseSteps.first else {
            Issue.record("expected the new image to go to the Trash")
            return
        }
        #expect(state.path == fixture.url("Pictures/a.png").path)
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true, "a single result is renamed")
    }

    @Test func removeBackgroundCreatesCopiesAndFollowsTheAISettings() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        #expect(fixture.state(.imageRemoveBackground).isEnabled)
        await fixture.perform(.imageRemoveBackground)
        let outcome = try await fixture.runLastJob()
        #expect(outcome.createdItems.count == 2)
        try await fixture.select(["Pictures/clip.gif"], in: tab)
        #expect(!fixture.state(.imageRemoveBackground).isEnabled, "GIF is not supported")
        try await fixture.set([.removeBackground], for: AppSettings.Keys.integrationsAiDisabledActions)
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        #expect(fixture.state(.imageRemoveBackground).isHidden, "a disabled action is removed")
        #expect(!fixture.state(.imageBlurBackground).isHidden, "only that one")
        try await fixture.set(false, for: AppSettings.Keys.integrationsAiEnabled)
        #expect(fixture.state(.imageBlurBackground).isHidden)
        #expect(fixture.state(.imageVisualLookUp).isHidden)
    }

    @Test func blurBackgroundSavesACopyOrReplacesTheOriginalAfterAConfirmation() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "copy") }
        await fixture.perform(.imageBlurBackground)
        _ = try await fixture.runLastJob()
        var answers = ["replace", "replace"]
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: answers.removeFirst()) }
        await fixture.perform(.imageBlurBackground)
        guard case .showAlert(let confirmation)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        #expect(confirmation.message == CommandTexts.replaceOriginalQuestion("a.jpg"))
        _ = try await fixture.runLastJob()
        #expect(fixture.images.calls == ["blurCopy:a.jpg", "blurReplace:a.jpg"])
        try await fixture.select(["Pictures/a.jpg", "Pictures/b.png"], in: tab)
        #expect(fixture.state(.imageBlurBackground).isHidden, "one image only")
    }

    /// DEV-132: Blur Background opens the app's sheet (preview and intensity; Replace Original
    /// asks there and registers Edit ▸ Undo); neither the fixed-intensity alerts nor a job run.
    @Test func blurBackgroundOpensTheAppsSheet() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        fixture.panels.sheets.blurBackground = .completed
        #expect(await fixture.perform(.imageBlurBackground) == .performed)
        #expect(fixture.panels.sheets.blurredImages.map(\.lastPathComponent) == ["a.jpg"])
        #expect(!fixture.dialogs.callNames.contains("showAlert"))
        #expect(fixture.submittedJobs.isEmpty && fixture.images.calls.isEmpty, "the sheet does the work")
        fixture.panels.sheets.blurBackground = .cancelled
        #expect(await fixture.perform(.imageBlurBackground) == .cancelled)
        #expect(fixture.submittedJobs.isEmpty)
    }

    /// Without the sheet, Replace Original is undoable too: when the job finished, Edit ▸ Undo
    /// offers "Undo Blur Background".
    @Test func replaceOriginalWithoutTheSheetIsUndoable() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.fakes.runner.setAutoOutcome(nil)
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        var answers = ["replace", "replace"]
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: answers.isEmpty ? "cancel" : answers.removeFirst()) }
        #expect(await fixture.perform(.imageBlurBackground) == .performed)
        #expect(!fixture.app.undo.canUndo, "nothing to undo before the job ran")
        _ = try await fixture.runLastJob()
        let id = try #require(fixture.fakes.runner.submittedJobs.last?.id)
        fixture.fakes.runner.finish(id, outcome: OperationOutcome())
        try await eventuallyOnMain("Undo is offered") { fixture.app.undo.canUndo }
        #expect(fixture.app.undo.undoMenuTitle.contains(CommandCatalog.title(of: .imageBlurBackground)))
    }

    /// The undo behind it swaps the picture with the original in the Trash; its inverse swaps
    /// back (Redo).
    @Test func undoingAReplacementSwapsThePicturesBack() async throws {
        let temp = try TemporaryDirectory(prefix: "ImageCommandsTests")
        let picture = try temp.createFile("Pictures/a.jpg", contents: "blurred")
        let original = try temp.createFile("Trash/a.jpg", contents: "original")
        let swapped = try #require(await ImageReplacementBox.swap(ImageReplacement(url: picture, originalInTrash: original)))
        #expect(try String(contentsOf: picture, encoding: .utf8) == "original")
        #expect(try String(contentsOf: swapped.originalInTrash, encoding: .utf8) == "blurred")
        #expect(swapped.originalInTrash.deletingLastPathComponent().commandPath == temp.url("Trash").commandPath, "the blurred picture went to the Trash")
        let again = try #require(await ImageReplacementBox.swap(swapped))
        #expect(try String(contentsOf: picture, encoding: .utf8) == "blurred")
        #expect(try String(contentsOf: again.originalInTrash, encoding: .utf8) == "original")
        #expect(await ImageReplacementBox.swap(ImageReplacement(url: picture, originalInTrash: temp.url("Trash/missing.jpg"))) == nil,
                "a failed move is reported, not thrown")
    }

    @Test func visualLookUpAndAddPhonePhotosUseThePanels() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/b.png"], in: tab)
        await fixture.perform(.imageVisualLookUp)
        #expect(fixture.panels.calls == ["lookUp:b.png"])
        #expect(!fixture.state(.imageAddPhonePhotos).isEnabled, "only in Gallery")
        var gallery = fixture.context()
        gallery.clickedLocation = .gallery
        #expect(fixture.app.dispatcher.state(of: .imageAddPhonePhotos, in: gallery).isEnabled)
        await fixture.app.dispatcher.perform(.imageAddPhonePhotos, in: gallery)
        #expect(fixture.panels.calls.last == "addPhonePhotos")
    }

    @Test func importFromDeviceNeedsContinuityCamera() async throws {
        let (fixture, _, _) = try await setup()
        fixture.app.dispatcher.environmentFacts = { [] }
        #expect(!fixture.state(.imageImportFromDevice).isEnabled)
        fixture.app.dispatcher.environmentFacts = { [.continuityCameraAvailable] }
        #expect(fixture.state(.imageImportFromDevice).isEnabled)
    }

    // MARK: DEV-133

    @Test func eraseObjectsIsNotProvided() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Pictures/a.jpg"], in: tab)
        #expect(fixture.state(.imageEraseObjects).isHidden)
    }
}

/// The media commands (DEV-146 … DEV-149, MAC-G005).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct MediaCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["b song.mp3", "a clip.mov", "c.m4a", "photo1.jpg", "photo2.png", "notes.txt"], in: "Music")
        let window = try await fixture.openWindow(at: "Music")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: DEV-149 (AirPlay)

    @Test func playOnAirPlayOpensOneFileInQuickTime() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Music/a clip.mov", "Music/b song.mp3"], in: tab)
        #expect(!fixture.state(.mediaPlayOnAirPlay).isEnabled, "one file at a time")
        try await fixture.select(["Music/a clip.mov"], in: tab)
        #expect(fixture.state(.mediaPlayOnAirPlay).isEnabled)
        #expect(await fixture.perform(.mediaPlayOnAirPlay) == .performed)
        try await eventuallyOnMain("the clip opens") {
            !fixture.fakes.applications.openedWithApplication.isEmpty || !fixture.fakes.applications.opened.isEmpty
        }
        let openedWith = fixture.fakes.applications.openedWithApplication.last
        let opened = openedWith?.urls ?? fixture.fakes.applications.opened
        #expect(opened.map(\.lastPathComponent) == ["a clip.mov"])
        if let openedWith { #expect(openedWith.application.lastPathComponent.hasPrefix("QuickTime Player")) }
        try await fixture.select(["Music/notes.txt"], in: tab)
        #expect(!fixture.state(.mediaPlayOnAirPlay).isEnabled)
    }

    // MARK: DEV-149

    @Test func playOpensTheBuiltInPlayer() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Music/b song.mp3"], in: tab)
        #expect(fixture.state(.mediaPlay).isEnabled)
        #expect(await fixture.perform(.mediaPlay) == .performed)
        #expect(fixture.preview(window).calls == ["open"])
        try await fixture.select(["Music/notes.txt"], in: tab)
        #expect(!fixture.state(.mediaPlay).isEnabled)
    }

    @Test func playAllPlaysTheFolderInNameOrder() async throws {
        let (fixture, window, _) = try await setup()
        #expect(fixture.state(.mediaPlayAll).isEnabled)
        await fixture.perform(.mediaPlayAll)
        let snapshot = try #require(fixture.preview(window).snapshots.last)
        #expect(snapshot.items.map { $0.url?.lastPathComponent } == ["a clip.mov", "b song.mp3", "c.m4a"])
    }

    @Test func addToMusicAddsAudioFiles() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Music/b song.mp3", "Music/c.m4a"], in: tab)
        #expect(fixture.state(.mediaAddToMusicPlaylist).isEnabled)
        await fixture.perform(.mediaAddToMusicPlaylist)
        #expect(fixture.music.added.current.map { $0.map(\.lastPathComponent) } == [["b song.mp3", "c.m4a"]])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.addedToMusic(2))
        try await fixture.select(["Music/a clip.mov"], in: tab)
        #expect(!fixture.state(.mediaAddToMusicPlaylist).isEnabled, "video")
    }

    /// DEV-149: with playlists in Music the user chooses one (or the library only) in a sheet;
    /// the files are added to the chosen playlist through Music's script.
    @Test func addToMusicPlaylistAsksForThePlaylist() async throws {
        let (fixture, window, tab) = try await setup()
        fixture.music.playlistNames.update { $0 = ["Road Trip", "Focus"] }
        try await fixture.select(["Music/b song.mp3"], in: tab)
        fixture.panels.optionAnswer = .chosen("playlist.1")
        #expect(await fixture.perform(.mediaAddToMusicPlaylist) == .performed)
        let request = try #require(fixture.panels.optionRequests.first)
        #expect(request.options.map(\.title) == [CommandTexts.musicLibraryOnly, "Road Trip", "Focus"])
        #expect(request.selectedID == "playlist.0", "the first playlist is preselected")
        #expect(fixture.music.addedToPlaylists.current.map(\.playlist) == ["Focus"])
        #expect(fixture.music.addedToPlaylists.current.first?.urls.map(\.lastPathComponent) == ["b song.mp3"])
        #expect(fixture.music.added.current.isEmpty)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.addedToPlaylist("Focus"))
        LocalizationOverride.withLanguage("en") {
            #expect(MediaCommands.playlistRequest(["A"]).title == "Add to Music Playlist")
            #expect(CommandTexts.musicLibraryOnly == "Library only (no playlist)")
        }
        LocalizationOverride.withLanguage("de") { #expect(CommandTexts.addedToPlaylist("Focus") == "Zu „Focus“ hinzugefügt.") }

        fixture.panels.optionAnswer = .chosen(MediaCommands.libraryOnlyOption)
        #expect(await fixture.perform(.mediaAddToMusicPlaylist) == .performed)
        #expect(fixture.music.added.current.count == 1, "the library only")
        fixture.panels.optionAnswer = .cancelled
        #expect(await fixture.perform(.mediaAddToMusicPlaylist) == .cancelled)
        #expect(fixture.music.added.current.count == 1)
        #expect(fixture.music.addedToPlaylists.current.count == 1)
    }

    /// The scripts quote names, so a playlist or file name cannot change the script.
    @Test func musicScriptsQuoteNames() {
        let script = LiveMusicLibrary.addScript(for: [URL(filePath: "/Music/a \"b\".mp3")], playlist: "Mix \\ \"Best\"")
        #expect(script == #"tell application id "com.apple.Music" to add {POSIX file "/Music/a \"b\".mp3"} to user playlist "Mix \\ \"Best\"""#)
        #expect(LiveMusicLibrary.playlistsScript.contains("whose smart is false and special kind is none"))
    }

    @Test func aDeniedAutomationPermissionShowsTheGuidance() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.music.failure.update { $0 = ExplorerError(.privacyDenied) }
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "settings") }
        try await fixture.select(["Music/c.m4a"], in: tab)
        await fixture.perform(.mediaAddToMusicPlaylist)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the guidance")
            return
        }
        #expect(request.informativeText == CommandTexts.automationGuidance("Music"))
        #expect(fixture.systemLinks.opened.current == ["pane:" + SystemSettingsPane.automation.rawValue])
        LocalizationOverride.withLanguage("de") {
            #expect(!CommandTexts.automationGuidance("Music").isEmpty)
            #expect(CommandTexts.automationGuidance("Music") != LocalizationOverride.withLanguage("en") { CommandTexts.automationGuidance("Music") })
        }
    }

    // MARK: DEV-146, MAC-G005

    @Test func slideShowShowsTheSelectedImagesOrTheFolderFromTheSelection() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Music/photo1.jpg", "Music/photo2.png"], in: tab)
        #expect(await fixture.perform(.mediaSlideShow) == .performed)
        try await fixture.select(["Music/photo2.png"], in: tab)
        await fixture.perform(.mediaSlideShow)
        let shows = fixture.slideShow.shows
        #expect(shows.count == 2)
        #expect(shows[0].items.map(\.lastPathComponent) == ["photo1.jpg", "photo2.png"] && shows[0].start == 0)
        #expect(Set(shows[1].items.map(\.lastPathComponent)) == ["photo1.jpg", "photo2.png"])
        #expect(shows[1].items[shows[1].start].lastPathComponent == "photo2.png", "starts at the selected image")
    }

    @Test func slideShowWithoutImagesOpensQuickLookInFullScreen() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        try await fixture.select(["Documents/notes.txt"], in: window.activeTab)
        await fixture.perform(.mediaSlideShow)
        #expect(fixture.slideShow.shows.isEmpty)
        #expect(!fixture.preview(window).calls.isEmpty)
    }
}
