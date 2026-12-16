import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Records the Apple Events MacExplorer would send; nothing reaches another app.
nonisolated final class RecordingAppleEventTransport: AppleEventTransport, @unchecked Sendable {
    let sent = Guarded<[AppleEventRequest]>([])

    func permission(forBundleIdentifier bundleIdentifier: String, askUserIfNeeded: Bool) -> AutomationPermission { .granted }

    func send(_ request: AppleEventRequest) throws {
        sent.update { $0.append(request) }
    }
}

/// Print… (DEV-147): the in-process routes, the picture layouts and the print event for the
/// other documents.
@MainActor
@Suite(.timeLimit(.minutes(2))) struct PrintingTests {
    /// The printable area of a US Letter page with ¼-inch margins.
    static let letter = CGSize(width: 576, height: 756)

    /// Print settings that do not depend on the Mac's printers.
    private func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 612, height: 792)
        for side in [\NSPrintInfo.topMargin, \.bottomMargin, \.leftMargin, \.rightMargin] { info[keyPath: side] = 18 }
        return info
    }

    /// A PDF with `pages` pages.
    private func makePDF(_ url: URL, pages: Int) throws {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<pages {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 72, y: 72, width: 100, height: 100))
            context.endPDFPage()
        }
        context.closePDF()
    }

    /// A small PNG.
    private func makePNG(_ url: URL) throws {
        let representation = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
                                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(representation.representation(using: .png, properties: [:])).write(to: url)
    }

    @Test func documentsAreRoutedByType() {
        #expect(PrintRoute.route(for: URL(filePath: "/a/Report.pdf")) == .pdf)
        #expect(PrintRoute.route(for: URL(filePath: "/a/Photo.JPG")) == .image)
        #expect(PrintRoute.route(for: URL(filePath: "/a/Photo.heic")) == .image)
        #expect(PrintRoute.route(for: URL(filePath: "/a/notes.txt")) == .text)
        #expect(PrintRoute.route(for: URL(filePath: "/a/Letter.docx")) == .application)
        #expect(PrintRoute.route(for: URL(filePath: "/a/Styled.rtf")) == .application, "rich text keeps its app's formatting")
    }

    @Test func theLayoutsPlaceTheirPrintsOnALetterPage() {
        let counts = ImagePrintLayout.allCases.map { $0.frames(in: Self.letter).count }
        #expect(counts == [1, 2, 2, 9, 35], "two 4 × 6, two 5 × 7, nine wallet prints (2.5 × 3.25 in), 35 thumbnails")
        for layout in ImagePrintLayout.allCases {
            for frame in layout.frames(in: Self.letter) {
                #expect(CGRect(origin: .zero, size: Self.letter).insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(layout) stays on the page")
            }
        }
        LocalizationOverride.withLanguage("en") {
            #expect(ImagePrintLayout.allCases.map(\.title) == ["Full page photo", "4 × 6 in.", "5 × 7 in.", "Wallet", "Contact sheet"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ImagePrintLayout.allCases.map(\.title) == ["Ganzseitiges Foto", "10 × 15 cm", "13 × 18 cm", "Brieftaschenformat", "Kontaktabzug"])
        }
    }

    @Test func copiesOfEachPictureFollowEachOther() {
        let plan = ImagePrintPlan(layout: .fullPage, copies: 2)
        let pages = plan.pages(imageCount: 3, pageSize: Self.letter)
        #expect(pages.map { $0.map(\.imageIndex) } == [[0], [0], [1], [1], [2], [2]])
        let sheet = ImagePrintPlan(layout: .contactSheet).pages(imageCount: 40, pageSize: Self.letter)
        #expect(sheet.map(\.count) == [35, 5])
        #expect(ImagePrintPlan(copies: 500).copies == ImagePrintPlan.maximumCopies)
    }

    /// ⌘P on a PDF prints its pages with the print panel; on pictures the panel gets the
    /// accessory with the five layouts, the copies and Fit picture to frame.
    @Test func pdfAndPicturesBecomePrintOperations() async throws {
        let temp = try TemporaryDirectory(prefix: "PrintingTests")
        let pdf = temp.url("Report.pdf")
        try makePDF(pdf, pages: 3)
        let png = temp.url("Photo.png")
        try makePNG(png)
        let text = try temp.createFile("notes.txt", contents: "Hello\nWorld")
        let urls = [pdf, png, text]
        let contents = await InProcessPrinting.read(urls)
        #expect(contents.count == 3)
        let operations = InProcessPrinting.operations(for: urls, contents: contents, printInfo: printInfo())
        #expect(operations.map(\.route) == [.pdf, .text, .image])
        var range = NSRange()
        let pdfView = try #require(operations[0].operation.view)
        #expect(pdfView.knowsPageRange(&range))
        #expect(range.length == 3, "the PDF's pages")
        let image = operations[2].operation
        let accessory = try #require(image.printPanel.accessoryControllers.compactMap { $0 as? ImagePrintAccessoryController }.first)
        #expect(accessory.layoutTitles == ImagePrintLayout.allCases.map(\.title))
        let view = try #require(image.view as? ImagePrintView)
        #expect(view.pages.count == 1)
        accessory.copies = 4
        #expect(view.pages.count == 4, "the preview follows the accessory")
        accessory.layoutIndex = try #require(ImagePrintLayout.allCases.firstIndex(of: .contactSheet))
        #expect(view.pages.count == 1)
        #expect(accessory.localizedSummaryItems().count == 3)
        #expect(accessory.keyPathsForValuesAffectingPreview() == ["layoutIndex", "copies", "fitsToFrame"])
    }

    /// A `.docx` goes to its default app as the print Apple Event; the PDF prints in MacExplorer.
    @Test func otherDocumentsGetThePrintEventOfTheirApp() async throws {
        let temp = try TemporaryDirectory(prefix: "PrintingTests")
        let docx = try temp.createFile("Letter.docx", contents: "PK")
        let pdf = temp.url("Report.pdf")
        try makePDF(pdf, pages: 1)
        let transport = RecordingAppleEventTransport()
        let applications = FakeApplications()
        let printer = LiveDocumentPrinter(appleEvents: AppleEventsClient(transport: transport), applications: applications)
        var ran: [NSPrintOperation] = []
        printer.runOperation = { ran.append($0) }
        try await printer.printDocuments([docx, pdf])
        let event = try #require(transport.sent.current.first)
        #expect(transport.sent.current.count == 1)
        #expect(event.eventClass == "aevt" && event.eventID == "pdoc")
        #expect(event.targetBundleIdentifier == "com.apple.TextEdit")
        #expect(event.directObject == .files([docx]))
        #expect(ran.count == 1, "the PDF prints with MacExplorer's print panel")
    }
}
