import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import VisionKit
@testable import ExplorerPreview

/// DEV-131: Visual Look Up opens the image viewer with the analysis overlay; an image without
/// results says "No results found for this image."; the web-search fallback asks for consent
/// before anything is uploaded. The analysis is a fake (no Apple servers in tests).
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct VisualLookUpWindowControllerTests {
    /// A scripted analysis that records the images it was given.
    final class FakeAnalyzer: ImageLookUpAnalyzing {
        var isSupported = true
        var hasSubjects = false
        var error: ExplorerError?
        private(set) var analyzedSizes: [CGSize] = []

        func analyze(_ image: CGImage) async throws -> ImageLookUpResult {
            analyzedSizes.append(CGSize(width: image.width, height: image.height))
            if let error { throw error }
            return ImageLookUpResult(hasLookUpSubjects: hasSubjects)
        }
    }

    /// Records the consent question and the uploads.
    final class WebSearchRecorder {
        var answer = false
        private(set) var events: [String] = []

        func consent(_ message: String) -> Bool {
            events.append("consent: \(message)")
            return answer
        }

        func search(_ url: URL) { events.append("upload: \(url.lastPathComponent)") }
    }

    static func viewer(_ url: URL, analyzer: FakeAnalyzer, recorder: WebSearchRecorder? = nil) -> VisualLookUpWindowController {
        guard let recorder else { return VisualLookUpWindowController(imageURL: url, analyzer: analyzer) }
        return VisualLookUpWindowController(imageURL: url, analyzer: analyzer, webSearch: { recorder.search($0) },
                                            consent: { message, _ in recorder.consent(message) })
    }

    @Test func subjectsAreShownWithTheLookUpOverlay() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("landmark.jpg"), width: 640, height: 480, type: .jpeg)
        let analyzer = FakeAnalyzer()
        analyzer.hasSubjects = true
        let viewer = Self.viewer(url, analyzer: analyzer, recorder: WebSearchRecorder())
        await viewer.waitForAnalysis()
        #expect(viewer.phase == .results)
        #expect(analyzer.analyzedSizes == [CGSize(width: 640, height: 480)])
        // The overlay sits on the image view, tracks it and offers Look Up.
        #expect(viewer.overlayView.superview === viewer.imageView)
        #expect(viewer.overlayView.trackingImageView === viewer.imageView)
        #expect(viewer.overlayView.preferredInteractionTypes.contains(.visualLookUp))
        #expect(viewer.overlayView.selectableItemsHighlighted)
        #expect(viewer.imageView.image != nil)
        #expect(viewer.statusField.stringValue == loc("preview.lookUp.results"))
        #expect(viewer.searchWebButton?.isHidden == true, "the web fallback is only offered without results")
        #expect(viewer.privacyField.stringValue == loc("preview.lookUp.privacyNote"))
        #expect(viewer.window?.subtitle == loc("preview.lookUp.title"))
        #expect(viewer.window?.title == "landmark.jpg")
    }

    @Test func anImageWithoutResultsSaysSo() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("blank.png"), width: 300, height: 200)
        let viewer = Self.viewer(url, analyzer: FakeAnalyzer(), recorder: WebSearchRecorder())
        await viewer.waitForAnalysis()
        #expect(viewer.phase == .noResults)
        #expect(viewer.statusField.stringValue == loc("preview.lookUp.noResults"))
        #expect(viewer.searchWebButton?.isHidden == false)
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.lookUp.noResults") } == "No results found for this image.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.lookUp.noResults") } == "Für dieses Bild wurden keine Ergebnisse gefunden.")
        // Without a web search the button does not exist.
        let plain = Self.viewer(url, analyzer: FakeAnalyzer())
        await plain.waitForAnalysis()
        #expect(plain.phase == .noResults && plain.searchWebButton == nil)
    }

    @Test func theWebSearchAsksForConsentBeforeAnyUpload() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("blank.png"))
        let recorder = WebSearchRecorder()
        let viewer = Self.viewer(url, analyzer: FakeAnalyzer(), recorder: recorder)
        await viewer.waitForAnalysis()
        let consent = loc("preview.lookUp.webSearchConsent")
        // Declined: nothing is uploaded.
        recorder.answer = false
        #expect(await viewer.searchTheWeb() == false)
        #expect(recorder.events == ["consent: \(consent)"])
        // Accepted: the upload follows the consent.
        recorder.answer = true
        #expect(await viewer.searchTheWeb())
        #expect(recorder.events == ["consent: \(consent)", "consent: \(consent)", "upload: blank.png"])
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.lookUp.webSearchConsent") } == "This uploads the image to the search engine.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.lookUp.webSearchConsent") } == "Dabei wird das Bild zur Suchmaschine hochgeladen.")
    }

    @Test func unsupportedMacsAndUnreadableImagesExplainWhy() async throws {
        let folder = try TemporaryDirectory()
        let image = try Fixtures.writeImage(to: folder.url("photo.png"))
        let unsupported = FakeAnalyzer()
        unsupported.isSupported = false
        let viewer = Self.viewer(image, analyzer: unsupported)
        await viewer.waitForAnalysis()
        #expect(viewer.phase == .unsupported)
        #expect(unsupported.analyzedSizes.isEmpty, "nothing is analysed on an unsupported Mac")
        #expect(viewer.statusField.stringValue == loc("preview.lookUp.unsupported"))

        let broken = try folder.createFile("broken.jpg", contents: "not an image")
        let failing = Self.viewer(broken, analyzer: FakeAnalyzer())
        await failing.waitForAnalysis()
        #expect(failing.phase == .failed)
        #expect(failing.statusField.stringValue == loc("preview.lookUp.failed"))
    }

    @Test func largeImagesAreAnalysedUprightAndDownsampled() async throws {
        let folder = try TemporaryDirectory()
        let url = try Fixtures.writeImage(to: folder.url("tall.jpg"), width: 6000, height: 1000, type: .jpeg, orientation: 6)
        let analyzer = FakeAnalyzer()
        let viewer = Self.viewer(url, analyzer: analyzer)
        await viewer.waitForAnalysis()
        // Orientation 6 rotates by 90°, the long edge is limited to 4096 pixels.
        #expect(analyzer.analyzedSizes.first.map { Int($0.height) } == 4096)
        #expect(analyzer.analyzedSizes.first.map { $0.width < $0.height } == true)
    }

    @Test func escapeClosesTheViewer() async throws {
        let folder = try TemporaryDirectory()
        let viewer = Self.viewer(try Fixtures.writeImage(to: folder.url("a.png")), analyzer: FakeAnalyzer())
        var closed = 0
        viewer.onClose = { closed += 1 }
        viewer.window?.contentView?.cancelOperation(nil)
        #expect(closed == 1)
        #expect(viewer.window?.isVisible == false)
    }

    @Test func theProductionAnalyzerReportsTheSystemSupport() {
        #expect(VisionKitImageLookUp().isSupported == ImageAnalyzer.isSupported)
    }
}
