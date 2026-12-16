import Accessibility
import AppKit
import AVFoundation
import AVKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-087, A11Y-G120, A11Y-G101, DEV-148: audio and video.
@Suite(.timeLimit(.minutes(3)))
struct MediaPreviewTests {
    static func prepare(_ url: URL) async throws -> MediaPreviewContent {
        let item = await PreviewItem.file(url)
        return try #require(try await MediaPreviewProvider().prepare(item, context: PreviewContext()) as? MediaPreviewContent)
    }

    @Test func movieIsPlayable() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"), seconds: 2)
        let content = try await Self.prepare(url)
        #expect(!content.isAudio)
        #expect(abs((content.duration ?? 0) - 2) < 0.2)
    }

    @Test func mp4IsPlayable() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mp4"), seconds: 1, fileType: .mp4)
        let content = try await Self.prepare(url)
        #expect(!content.isAudio)
    }

    @Test(arguments: [("tone.wav", kAudioFormatLinearPCM, "wav"), ("tone.aiff", kAudioFormatLinearPCM, "aiff"), ("tone.m4a", kAudioFormatMPEG4AAC, "m4a"),
                      ("tone.caf", kAudioFormatAppleLossless, "caf"), ("tone.flac", kAudioFormatFLAC, "flac")])
    func audioFormatsArePlayable(name: String, format: AudioFormatID, fileType: String) async throws {
        let folder = try TemporaryDirectory()
        // Formats the machine cannot encode (FLAC on some systems) are skipped.
        guard let url = try? MediaFixtures.writeAudio(to: folder.url(name), format: format, fileType: fileType) else { return }
        let content = try await Self.prepare(url)
        #expect(content.isAudio)
        #expect((content.duration ?? 0) > 0.5)
    }

    @Test func mp3WithArtworkShowsTheArtworkTitleAndArtist() async throws {
        // PANE-087: "An MP3 with artwork shows the artwork and title/artist."
        let folder = try TemporaryDirectory()
        let url = try MediaFixtures.writeMP3(to: folder.url("song.mp3"))
        let content = try await Self.prepare(url)
        #expect(content.isAudio)
        #expect(content.title == "Fixture Song")
        #expect(content.artist == "Fixture Band")
        #expect(content.album == "Fixture Album")
        #expect(content.artwork?.width == 48)
        #expect((content.duration ?? 0) > 0.9)
        #expect(content.summary.hasPrefix("Fixture Band · Fixture Album · 0:01"))
        let bare = try MediaFixtures.writeMP3(to: folder.url("bare.mp3"), artwork: false)
        #expect(try await Self.prepare(bare).artwork == nil)
    }

    @Test func unsupportedContainersShowTheHint() async throws {
        let folder = try TemporaryDirectory()
        let mkv = try folder.createFile("movie.mkv", data: Data([0x1A, 0x45, 0xDF, 0xA3] + [UInt8](repeating: 0, count: 32)))
        let item = await PreviewItem.file(mkv)
        await #expect(throws: PreviewError.unsupported(.unsupportedMediaFormat)) {
            _ = try await MediaPreviewProvider().prepare(item, context: PreviewContext())
        }
        let (registry, _, _) = Registries.standard()
        let state = await registry.render(item, context: PreviewContext())
        let presentation = try #require(LocalizationOverride.withLanguage("en") { state.presentation() })
        #expect(presentation.message == "No preview available.")
        #expect(presentation.detail == "Open the file with an app that supports this format.")
        let german = try #require(LocalizationOverride.withLanguage("de") { state.presentation() })
        #expect(german.detail == "Öffne die Datei mit einer App, die dieses Format unterstützt.")
    }

    @Test func garbageWebMIsUnsupported() async throws {
        let folder = try TemporaryDirectory()
        let webm = try folder.createFile("clip.webm", data: Data(repeating: 7, count: 100))
        let item = await PreviewItem.file(webm)
        #expect(MediaPreviewProvider().canPreview(item))
        await #expect(throws: PreviewError.self) { _ = try await MediaPreviewProvider().prepare(item, context: PreviewContext()) }
    }

    @Test func audioSummaryText() {
        let content = MediaPreviewContent(item: PreviewItem(url: URL(fileURLWithPath: "/tmp/a.mp3")), isAudio: true, duration: 192, title: "Song",
                                          artist: "Band", album: "Album", artwork: nil, hasLegibleOptions: false, hasAudibleOptions: false)
        #expect(content.summary == "Band · Album · 3:12")
    }
}

@Suite(.timeLimit(.minutes(3)))
@MainActor
struct MediaPreviewProviderTests {
    static func controller(_ url: URL) async throws -> MediaPreviewViewController {
        let item = await PreviewItem.file(url)
        let content = try #require(try await MediaPreviewProvider().prepare(item, context: PreviewContext()) as? MediaPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! MediaPreviewViewController
        _ = ViewTesting.window(for: controller)
        return controller
    }

    @Test func noAutoplayAndSpaceTogglesPlayback() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"), seconds: 3)
        let controller = try await Self.controller(url)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!controller.isPlaying)
        #expect(controller.playerView.controlsStyle == .inline)
        #expect(controller.playerView.showsFullScreenToggleButton)
        #expect(controller.playerView.allowsPictureInPicturePlayback)
        #expect(controller.togglePlayback())
        #expect(controller.isPlaying)
        #expect(controller.togglePlayback())
        #expect(!controller.isPlaying)
        #expect(controller.mediaURL == url)
    }

    @Test func tearDownStopsAndReleasesThePlayer() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"))
        let controller = try await Self.controller(url)
        let player = try #require(controller.player)
        player.play()
        controller.tearDown()
        #expect(player.rate == 0)
        #expect(player.currentItem == nil)
        #expect(controller.player == nil)
        #expect(controller.playerView.player == nil)
    }

    @Test func captionsFollowTheSystemPreferences() async throws {
        // A11Y-G120: appliesMediaSelectionCriteriaAutomatically stays true.
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"))
        let controller = try await Self.controller(url)
        #expect(controller.player?.appliesMediaSelectionCriteriaAutomatically == true)
        if #available(macOS 26.4, *) {
            #expect((controller.captionSettingsItem != nil) == AccessibilitySettings.canOpenSettings(for: .captionStyles))
        } else {
            #expect(controller.captionSettingsItem == nil)
        }
    }

    @Test func airPlayButtonHasALabel() async throws {
        // DEV-148: the media preview shows an AirPlay route button with an accessibility label.
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"))
        let controller = try await LocalizationOverride.$language.withValue("en") { try await Self.controller(url) }
        // AVRoutePickerView reports its own localized label ("Show external playback menu");
        // the tooltip names AirPlay.
        #expect(controller.routePicker.accessibilityLabel()?.isEmpty == false)
        #expect(controller.routePicker.toolTip == "AirPlay")
        #expect(controller.routePicker.player === controller.player)
    }

    @Test func mp3ArtworkAndTitleAppearInThePlayer() async throws {
        let folder = try TemporaryDirectory()
        let url = try MediaFixtures.writeMP3(to: folder.url("song.mp3"))
        let controller = try await Self.controller(url)
        let artwork = try #require(controller.artworkView)
        #expect(artwork.image?.size == NSSize(width: 48, height: 48))
        #expect(ViewTesting.texts(in: controller.view).contains("Fixture Song"))
        #expect(!controller.isPlaying)
        controller.tearDown()
    }

    @Test func audioShowsArtworkPlaceholderAndOpensOnDoubleClick() async throws {
        let folder = try TemporaryDirectory()
        guard let url = try? MediaFixtures.writeAudio(to: folder.url("tone.m4a"), format: kAudioFormatMPEG4AAC, fileType: "m4a") else { return }
        let controller = try await Self.controller(url)
        #expect(controller.artworkView != nil)
        #expect(controller.artworkView?.accessibilityLabel()?.isEmpty == false)
    }
}
