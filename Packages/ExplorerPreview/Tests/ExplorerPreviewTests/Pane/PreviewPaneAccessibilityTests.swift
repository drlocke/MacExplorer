import AppKit
import AVKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import PDFKit
import Testing
@testable import ExplorerPreview

/// A11Y-G016: the preview pane with the standard renderers, as VoiceOver sees it.
@MainActor
@Suite(.timeLimit(.minutes(3)), .serialized)
struct PreviewPaneAccessibilityTests {
    /// A pane in a window that rendered `url` in `language`.
    static func render(_ url: URL, language: String = "en", settings: PreviewSettings = PreviewSettings(),
                       volume: VolumeClass = .localFast) async -> (PreviewPaneViewController, NSWindow) {
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, settings: settings, conditions: .testing())
        let window = ViewTesting.window(for: pane)
        let item = await PreviewItem.file(url, volumeClass: volume)
        await LocalizationOverride.$language.withValue(language) {
            pane.show(.single(item))
            await pane.waitForRender()
        }
        return (pane, window)
    }

    @Test func thePaneIsALabelledGroupThatNeverTakesFocus() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("notes.txt", contents: "hello")
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let window = ViewTesting.window(for: pane)
        let list = FocusableView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        window.contentView?.addSubview(list)
        window.makeFirstResponder(list)
        let item = await PreviewItem.file(url)
        await LocalizationOverride.$language.withValue("en") {
            pane.show(.single(item))
            await pane.waitForRender()
        }
        #expect(pane.view.accessibilityRole() == .group)
        #expect(pane.view.isAccessibilityElement())
        #expect(pane.view.accessibilityLabel() == "Preview: notes.txt")
        #expect(window.firstResponder === list)
        await LocalizationOverride.$language.withValue("de") {
            pane.show(.single(item))
            await pane.waitForRender()
        }
        #expect(pane.view.accessibilityLabel() == "Vorschau: notes.txt")
        #expect(window.firstResponder === list)
        LocalizationOverride.withLanguage("en") { pane.show(.none) }
        #expect(pane.view.accessibilityLabel() == "Preview")
    }

    @Test func textPreviewsAreReadableText() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("notes.txt", contents: "first line\nsecond line\n")
        let (pane, _) = await Self.render(url)
        let controller = try #require(pane.contentController as? TextPreviewViewController)
        #expect(controller.textView.accessibilityRole() == .textArea)
        #expect(controller.textView.accessibilityLabel() == "Text of notes.txt")
        #expect(controller.textView.accessibilityValue()?.contains("second line") == true)
        let (german, _) = await Self.render(url, language: "de")
        let germanText = try #require(german.contentController as? TextPreviewViewController)
        #expect(germanText.textView.accessibilityLabel() == "Text von „notes.txt“")
    }

    @Test func imagesAreImageElementsWithNameAndPixelSize() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("chart.png"), width: 64, height: 48)
        let (pane, _) = await Self.render(url)
        let controller = try #require(pane.contentController as? ImagePreviewViewController)
        #expect(controller.imageView.accessibilityRole() == .image)
        #expect(controller.imageView.isAccessibilityElement())
        let label = try #require(controller.imageView.accessibilityLabel())
        #expect(label.contains("chart.png"))
        #expect(label.contains("64 × 48 pixels"))
        let (german, _) = await Self.render(url, language: "de")
        let germanImage = try #require(german.contentController as? ImagePreviewViewController)
        #expect(germanImage.imageView.accessibilityLabel()?.contains("64 × 48 Pixel") == true)
    }

    @Test func pdfTextIsReadable() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("report.pdf"), pages: 2, word: "Quarterly")
        let (pane, _) = await Self.render(url)
        let controller = try #require(pane.contentController as? PDFPreviewViewController)
        #expect(controller.pdfView.accessibilityLabel() == "PDF document report.pdf")
        #expect(controller.pdfView.document?.string?.contains("Quarterly") == true)
        #expect(controller.pageLabel.accessibilityLabel() == "Page 1 of 2")
    }

    @Test func mediaControlsAreLabelled() async throws {
        let folder = try TemporaryDirectory()
        let url = try await MediaFixtures.writeMovie(to: folder.url("clip.mov"), seconds: 1)
        let (pane, _) = await Self.render(url)
        let controller = try #require(pane.contentController as? MediaPreviewViewController)
        #expect(controller.playerView.accessibilityLabel() == "Media player for clip.mov")
        #expect(controller.routePicker.accessibilityLabel()?.isEmpty == false)
        #expect(controller.playerView.controlsStyle == .inline)
        controller.tearDown()
    }

    @Test func noPreviewAndTooLargeMessagesAreStaticTexts() async throws {
        let folder = try TemporaryDirectory()
        let binary = try folder.createFile("blob.bin", data: Data([0, 1, 2, 3, 0xFF]))
        let (pane, _) = await Self.render(binary)
        #expect(pane.state.name == "unsupported")
        let field = pane.stateViewForTesting.messageField
        #expect(field.cell?.accessibilityRole() == .staticText) // controls expose their role through the cell
        #expect(field.stringValue == "No preview available.")
        #expect(pane.stateViewForTesting.accessibilityLabel() == "No preview available.")
        let mkv = try folder.createFile("movie.mkv", data: Data([0x1A, 0x45, 0xDF, 0xA3] + [UInt8](repeating: 0, count: 32)))
        let (unsupported, _) = await Self.render(mkv)
        #expect(unsupported.stateViewForTesting.messageField.stringValue == "No preview available.")
        #expect(unsupported.stateViewForTesting.messageField.cell?.accessibilityRole() == .staticText)

        let large = try folder.createFile("big.txt", size: 2_100_000)
        let (network, _) = await Self.render(large, settings: PreviewSettings(networkAutoLoadLimitMB: 1), volume: .network)
        #expect(network.state.name == "tooLarge")
        let message = network.stateViewForTesting.messageField
        #expect(message.cell?.accessibilityRole() == .staticText)
        #expect(message.stringValue.hasPrefix("This file on a network volume is"))
        let button = try #require(network.stateViewForTesting.buttons.first)
        #expect(button.cell?.accessibilityRole() == .button)
        #expect(button.title == "Load Preview")
    }
}
