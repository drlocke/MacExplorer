import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// DEV-146: which images a slide show shows and the rules of the model (no timers).
struct SlideShowModelTests {
    static func urls(_ names: [String]) -> [URL] { names.map { URL(fileURLWithPath: "/tmp/slides/\($0)") } }

    @Test func twoOrMoreSelectedImagesAreShownFromTheFirst() throws {
        let folder = Self.urls(["a.jpg", "b.png", "c.heic", "d.gif", "e.tiff", "notes.txt", "f.jpg"])
        let selection = Self.urls(["b.png", "c.heic", "d.gif", "e.tiff", "f.jpg"])
        let result = try #require(SlideShowModel.items(selection: selection, folderItems: folder))
        #expect(result.items == selection)
        #expect(result.start == 0)
    }

    @Test func oneOrNoSelectedImageShowsTheFolderFromTheSelection() throws {
        let folder = Self.urls(["a.jpg", "notes.txt", "b.png", "c.heic"])
        let one = try #require(SlideShowModel.items(selection: Self.urls(["b.png"]), folderItems: folder))
        #expect(one.items == Self.urls(["a.jpg", "b.png", "c.heic"]))
        #expect(one.start == 1)
        let none = try #require(SlideShowModel.items(selection: [], folderItems: folder))
        #expect(none.items == Self.urls(["a.jpg", "b.png", "c.heic"]))
        #expect(none.start == 0)
        // A selected document does not count as a start image.
        let document = try #require(SlideShowModel.items(selection: Self.urls(["notes.txt"]), folderItems: folder))
        #expect(document.start == 0)
    }

    @Test func noImagesMeansNoSlideShow() {
        #expect(SlideShowModel.items(selection: Self.urls(["notes.txt"]), folderItems: Self.urls(["notes.txt", "report.pdf"])) == nil)
        #expect(SlideShowModel.isImage(URL(fileURLWithPath: "/tmp/a.JPG")))
        #expect(!SlideShowModel.isImage(URL(fileURLWithPath: "/tmp/a.pdf")))
        #expect(!SlideShowModel.isImage(URL(fileURLWithPath: "/tmp/noextension")))
    }

    @Test func speedsAreThreeFiveAndTenSecondsWithFiveAsDefault() {
        #expect(SlideShowModel.Speed.allCases.map(\.rawValue) == [10, 5, 3])
        #expect(SlideShowModel(items: Self.urls(["a.jpg"])).speed == .medium)
        #expect(SlideShowModel.Speed.medium.interval == .seconds(5))
        #expect(LocalizationOverride.withLanguage("en") { SlideShowModel.Speed.allCases.map(\.title) } == ["Slow (10 s)", "Medium (5 s)", "Fast (3 s)"])
        #expect(LocalizationOverride.withLanguage("de") { SlideShowModel.Speed.allCases.map(\.title) }
            == ["Langsam (10 s)", "Mittel (5 s)", "Schnell (3 s)"])
    }

    @Test func nextStopsAtTheEndUnlessItLoops() {
        var model = SlideShowModel(items: Self.urls(["a.jpg", "b.jpg", "c.jpg"]), startIndex: 1)
        #expect(model.currentIndex == 1)
        #expect(model.isPlaying)
        var moved = model.next()
        #expect(moved)
        #expect(model.isAtEnd)
        moved = model.next()
        #expect(!moved)
        #expect(!model.isPlaying)
        #expect(model.currentIndex == 2)
        model.loops = true
        model.isPlaying = true
        moved = model.next()
        #expect(moved)
        #expect(model.currentIndex == 0)
        moved = model.previous()
        #expect(moved)
        #expect(model.currentIndex == 2)
        model.loops = false
        model.restart()
        #expect(model.currentIndex == 0)
        moved = model.previous()
        #expect(!moved)
    }

    @Test func shuffleKeepsTheShownImageFirstAndRestoresTheOrder() {
        let items = Self.urls((0..<8).map { "\($0).jpg" })
        var model = SlideShowModel(items: items, startIndex: 3)
        var generator = SeededGenerator(state: 42)
        model.setShuffled(true, using: &generator)
        #expect(model.isShuffled)
        #expect(model.currentIndex == 3)
        #expect(model.order.first == 3)
        #expect(Set(model.order) == Set(0..<8))
        #expect(model.order != Array(0..<8))
        model.next()
        let shown = model.currentIndex
        model.setShuffled(false, using: &generator)
        #expect(model.order == Array(0..<8))
        #expect(model.currentIndex == shown)
    }

    @Test func upcomingImagesAreTheNextTwo() {
        var model = SlideShowModel(items: Self.urls(["a.jpg", "b.jpg", "c.jpg", "d.jpg"]), startIndex: 2)
        #expect(model.upcoming() == Self.urls(["d.jpg"]))
        model.loops = true
        #expect(model.upcoming() == Self.urls(["d.jpg", "a.jpg"]))
        #expect(SlideShowModel(items: []).upcoming().isEmpty)
        #expect(SlideShowModel(items: []).currentURL == nil)
        #expect(!SlideShowModel(items: []).isPlaying)
    }
}

/// DEV-146: the full-screen window, keys, HUD controls, preloading and display sleep.
@MainActor
@Suite(.timeLimit(.minutes(3)), .serialized)
struct SlideShowWindowControllerTests {
    static func images(_ count: Int, in folder: TemporaryDirectory) throws -> [URL] {
        try (0..<count).map { try Fixtures.writeImage(to: folder.url("image-\($0).png"), width: 40 + $0, height: 30) }
    }

    static func controller(_ urls: [URL], start: Int = 0, reduceMotion: Bool = false,
                           sleep: FakeSleepPreventer = FakeSleepPreventer()) -> SlideShowWindowController {
        SlideShowWindowController(model: SlideShowModel(items: urls, startIndex: start), screen: nil,
                                  conditions: .testing(reduceMotion: reduceMotion), sleepPreventer: sleep)
    }

    @Test func startsAtTheFirstSelectedImageAndPreloadsTheNextTwo() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(5, in: folder)
        let controller = Self.controller(urls, start: 1)
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[1])
        #expect(controller.shownImage != nil)
        #expect(controller.preloadedURLs == Set(urls[1...3]))
        #expect(controller.window?.styleMask.contains(.borderless) == true)
        #expect(controller.window?.backgroundColor == .black)
    }

    @Test func arrowKeysNavigateSpacePausesAndEscapeExits() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(5, in: folder)
        let sleep = FakeSleepPreventer()
        let controller = Self.controller(urls, sleep: sleep)
        await controller.waitForCurrentImage()
        #expect(controller.handleKey(ViewTesting.key(124)))
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[1])
        #expect(controller.handleKey(ViewTesting.key(123)))
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[0])
        // The model starts playing; Space pauses and plays again.
        #expect(controller.handleKey(ViewTesting.key(49, characters: " ")))
        #expect(!controller.model.isPlaying)
        #expect(controller.timerInterval == nil)
        #expect(!sleep.isActive)
        #expect(controller.handleKey(ViewTesting.key(49, characters: " ")))
        #expect(controller.model.isPlaying)
        #expect(controller.timerInterval == 5)
        #expect(sleep.isActive)
        #expect(controller.preventsDisplaySleep)
        // Other keys are not handled.
        #expect(!controller.handleKey(ViewTesting.key(0, characters: "a")))
        var closed = false
        controller.onClose = { closed = true }
        #expect(controller.handleKey(ViewTesting.key(53)))
        #expect(closed)
        #expect(controller.window?.isVisible == false)
        #expect(controller.timerInterval == nil)
        #expect(!sleep.isActive)
    }

    @Test func speedMenuOffersThreeSpeedsWithMediumSelected() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(2, in: folder)
        let controller = LocalizationOverride.withLanguage("en") { Self.controller(urls) }
        #expect(controller.speedPopUp.itemTitles == ["Slow (10 s)", "Medium (5 s)", "Fast (3 s)"])
        #expect(controller.speedPopUp.titleOfSelectedItem == "Medium (5 s)")
        controller.togglePlaying()
        controller.togglePlaying()
        controller.setSpeed(.fast)
        #expect(controller.speedPopUp.titleOfSelectedItem == "Fast (3 s)")
        #expect(controller.timerInterval == 3)
        controller.setSpeed(.slow)
        #expect(controller.timerInterval == 10)
        controller.exit()
    }

    @Test func theLastImageStopsPlaybackUnlessLoopIsOn() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(2, in: folder)
        let sleep = FakeSleepPreventer()
        let controller = Self.controller(urls, sleep: sleep)
        controller.togglePlaying()
        controller.togglePlaying()
        #expect(sleep.isActive)
        controller.timerFired()
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[1])
        controller.timerFired()
        #expect(!controller.model.isPlaying)
        #expect(!sleep.isActive)
        #expect(controller.timerInterval == nil)
        // Play at the end starts again at the first image; with Loop it wraps.
        controller.togglePlaying()
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[0])
        controller.setLoops(true)
        #expect(controller.loopButton.state == .on)
        controller.timerFired()
        controller.timerFired()
        await controller.waitForCurrentImage()
        #expect(controller.displayedImageURL == urls[0])
        #expect(controller.model.isPlaying)
        controller.exit()
    }

    @Test func nextAtTheEndReleasesTheDisplaySleepAssertion() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(2, in: folder)
        let sleep = FakeSleepPreventer()
        let controller = Self.controller(urls, sleep: sleep)
        controller.togglePlaying()
        controller.togglePlaying()
        #expect(sleep.isActive)
        controller.next()
        #expect(controller.model.isPlaying)
        #expect(sleep.isActive)
        // Next on the last image without Loop ends playback and the assertion.
        controller.next()
        #expect(!controller.model.isPlaying)
        #expect(!sleep.isActive)
        #expect(controller.timerInterval == nil)
        controller.exit()
    }

    @Test func shuffleButtonFollowsTheModel() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(5, in: folder)
        let controller = Self.controller(urls, start: 2)
        var generator = SeededGenerator(state: 7)
        controller.setShuffled(true, using: &generator)
        #expect(controller.shuffleButton.state == .on)
        #expect(controller.model.currentIndex == 2)
        #expect(controller.model.isShuffled)
        controller.setShuffled(false, using: &generator)
        #expect(controller.shuffleButton.state == .off)
        #expect(controller.model.order == Array(0..<5))
        controller.exit()
    }

    @Test func crossfadeUnlessReduceMotion() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(3, in: folder)
        let fading = Self.controller(urls)
        await fading.waitForCurrentImage()
        #expect(!fading.lastChangeFaded) // the first image appears without a transition
        fading.next()
        await fading.waitForCurrentImage()
        #expect(fading.lastChangeFaded)
        fading.exit()

        let reduced = Self.controller(urls, reduceMotion: true)
        await reduced.waitForCurrentImage()
        reduced.next()
        await reduced.waitForCurrentImage()
        #expect(reduced.displayedImageURL == urls[1])
        #expect(!reduced.lastChangeFaded)
        reduced.exit()
    }

    @Test func controlsAreLabelledInBothLanguages() async throws {
        let folder = try TemporaryDirectory()
        let urls = try Self.images(2, in: folder)
        let english = LocalizationOverride.withLanguage("en") { Self.controller(urls) }
        #expect(english.window?.accessibilityLabel() == "Slide Show")
        #expect(english.shuffleButton.accessibilityLabel() == "Shuffle")
        #expect(english.loopButton.accessibilityLabel() == "Loop")
        #expect(english.speedPopUp.accessibilityLabel() == "Speed")
        #expect(english.playButton.accessibilityLabel() == "Pause")
        LocalizationOverride.withLanguage("en") { english.togglePlaying() }
        #expect(english.playButton.accessibilityLabel() == "Play")
        english.exit()
        let german = LocalizationOverride.withLanguage("de") { Self.controller(urls) }
        #expect(german.window?.accessibilityLabel() == "Diashow")
        #expect(german.shuffleButton.accessibilityLabel() == "Zufällige Reihenfolge")
        #expect(german.loopButton.accessibilityLabel() == "Endlos wiederholen")
        #expect(german.playButton.accessibilityLabel() == "Pause")
        german.exit()
    }

    @Test func powerAssertionPreventerIsIdempotent() {
        let preventer = PowerAssertionDisplaySleepPreventer()
        #expect(!preventer.isActive)
        preventer.end()
        preventer.begin()
        preventer.begin()
        #expect(preventer.isActive)
        preventer.end()
        preventer.end()
        #expect(!preventer.isActive)
    }
}
