import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import PDFKit
import Testing
@testable import ExplorerPreview

/// PANE-084: PDF previews.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PDFPreviewTests {
    static func controller(_ url: URL) async throws -> (PDFPreviewViewController, NSWindow) {
        let item = await PreviewItem.file(url)
        let content = try #require(try await PDFPreviewProvider().prepare(item, context: PreviewContext()) as? PDFPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! PDFPreviewViewController
        return (controller, ViewTesting.window(for: controller))
    }

    @Test func twelvePagesShowThePageIndicator() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("twelve.pdf"), pages: 12)
        let (controller, _) = try await LocalizationOverride.$language.withValue("en") { try await Self.controller(url) }
        #expect(controller.document.pageCount == 12)
        #expect(controller.pageText == "Page 1 of 12")
        LocalizationOverride.withLanguage("en") { controller.go(toPage: 12) }
        #expect(controller.currentPageNumber == 12)
        #expect(controller.pageText == "Page 12 of 12")
        #expect(controller.pdfView.displayMode == .singlePageContinuous)
        #expect(controller.pdfView.displaysPageBreaks)
        #expect(controller.pdfView.autoScales)
    }

    @Test func textCanBeSelectedAndFound() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("find.pdf"), pages: 3, word: "Kalimera")
        let (controller, _) = try await Self.controller(url)
        #expect(controller.find("Kalimera") == 1)
        #expect(controller.pdfView.currentSelection?.string?.contains("Kalimera") == true)
        #expect(controller.find("absent-word") == 0)
        controller.showFind()
        #expect(controller.searchField != nil)
        controller.pdfView.selectAll(nil)
        #expect(controller.pdfView.currentSelection?.string?.contains("Page 1") == true)
    }

    @Test func lockedPDFsAskForThePasswordAndNeverChangeTheFile() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("locked.pdf"), pages: 2, userPassword: "secret")
        let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        let item = await PreviewItem.file(url)
        let content = try #require(try await PDFPreviewProvider().prepare(item, context: PreviewContext()) as? PDFPreviewContent)
        #expect(content.isLocked)
        let controller = try #require(content.makeViewController(context: .standalone(item: item)) as? PDFPreviewViewController)
        // The view (and its texts) is built when the window loads it.
        _ = LocalizationOverride.withLanguage("en") { ViewTesting.window(for: controller) }
        #expect(controller.passwordField != nil)
        #expect(ViewTesting.texts(in: controller.view).contains("This PDF is locked."))
        controller.passwordField?.stringValue = "wrong"
        LocalizationOverride.withLanguage("en") { controller.unlock(nil) }
        #expect(controller.passwordMessage?.stringValue == "The password is incorrect.")
        controller.passwordField?.stringValue = "secret"
        controller.unlock(nil)
        #expect(!controller.document.isLocked)
        #expect(controller.pdfView != nil)
        let after = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(after == modified)
    }

    @Test func germanLockedMessage() {
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.pdf.locked") } == "Dieses PDF ist geschützt.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.pdf.page \(1) \(12)") } == "Seite 1 von 12")
    }

    @Test func noDescriptorStaysOpenAfterLoading() async throws {
        let folder = try TemporaryDirectory()
        let url = try PDFFixtures.write(to: folder.url("fd.pdf"), pages: 2)
        let (controller, _) = try await Self.controller(url)
        let lsof = (try? Fixtures.run("/usr/sbin/lsof", ["-p", String(ProcessInfo.processInfo.processIdentifier)])) ?? ""
        #expect(!lsof.contains(url.path))
        try FileManager.default.removeItem(at: url)
        #expect(controller.document.pageCount == 2)
    }

    @Test func corruptPDFsFail() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("bad.pdf", contents: "%PDF-1.4 nothing")
        let item = await PreviewItem.file(url)
        await #expect(throws: PreviewError.self) { _ = try await PDFPreviewProvider().prepare(item, context: PreviewContext()) }
    }
}
