import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// CMD-273: "Import from iPhone or iPad ▸" (Continuity Camera). AppKit fills the background
/// menu's item with the devices' Take Photo, Scan Documents and Add Sketch only while a responder
/// accepts an image return type; the item views do in folders that take new items and write
/// the received photo, scan or sketch into the folder as a new file.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ContinuityCameraImportTests {
    private static let jpegType = NSPasteboard.PasteboardType(UTType.jpeg.identifier)

    /// Hands `data` as `type` to a view's `readSelection(from:)` on a private pasteboard, in
    /// English; returns whether the view took it.
    private func deliver(_ data: Data, type: NSPasteboard.PasteboardType, to requestor: any NSServicesMenuRequestor) -> Bool {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MacExplorerTests-camera-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: type)
        return LocalizationOverride.$language.withValue("en") { requestor.readSelection?(from: pasteboard) ?? false }
    }

    /// A small bitmap in `type` (TIFF, PNG or JPEG).
    private func image(_ type: NSBitmapImageRep.FileType) throws -> Data {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 3,
                                                   hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(bitmap.representation(using: type, properties: [:]))
    }

    /// The new-document intents submitted after `count` earlier intents.
    private func newDocuments(_ fixture: BrowserFixture, after count: Int) -> [(folder: String, name: String, data: Data)] {
        fixture.fakes.jobs.intents.dropFirst(count).compactMap { intent in
            guard case .newDocument(let folder, let name, let content, let kind) = intent, kind == .pasteAsNewFile,
                  case .data(let data) = content else { return nil }
            return (folder.browserPath, name, data)
        }
    }

    @Test func theItemViewsAcceptImagesAndScansInAFolderThatTakesNewItems() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        let outline = fixture.outline
        for returnType in [NSPasteboard.PasteboardType.tiff, .png, .pdf, Self.jpegType] {
            #expect(outline.validRequestor(forSendType: nil, returnType: returnType) as? NSView === outline, "\(returnType.rawValue)")
        }
        // Services that send files still work, and a service that sends and returns is not
        // offered for files.
        fixture.tab.selection.select(fixture.rowID("notes.txt"))
        #expect(outline.validRequestor(forSendType: .fileURL, returnType: nil) as? NSView === outline)
        #expect(outline.validRequestor(forSendType: .fileURL, returnType: .tiff) as? NSView !== outline)
        #expect(outline.validRequestor(forSendType: nil, returnType: .string) as? NSView !== outline)

        // The icon layouts too.
        try await fixture.switchLayout(.largeIcons)
        await fixture.settleGrid()
        let collection = fixture.collection
        #expect(collection.validRequestor(forSendType: nil, returnType: .tiff) as? NSView === collection)

        // This Mac takes no new items: the item stays empty there, as in Finder's windows
        // without a folder.
        try await fixture.open(location: .thisMac)
        #expect(ContinuityCameraImport.destination(of: fixture.tab) == nil)
        #expect(!ContinuityCameraImport.serves(tab: fixture.tab, sendType: nil, returnType: .tiff))
    }

    @Test func aTakenPhotoBecomesANewFileInTheFolder() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        try await fixture.open("Documents")
        let jpeg = try image(.jpeg)
        let before = fixture.fakes.jobs.intents.count
        #expect(deliver(jpeg, type: Self.jpegType, to: fixture.outline))
        try await eventuallyOnMain("the photo is written") { !newDocuments(fixture, after: before).isEmpty }
        let photo = try #require(newDocuments(fixture, after: before).first)
        #expect(photo.folder == fixture.home + "/Documents")
        #expect(photo.name == "Image.jpeg")
        #expect(photo.data == jpeg, "the device's own JPEG is kept")
        LocalizationOverride.$language.withValue("de") {
            #expect(ContinuityCameraImport.fileName(for: .init(data: jpeg, fileExtension: "jpeg", isScan: false)) == "Bild.jpeg")
        }
    }

    @Test func aScanIsAPDFAndOtherImageTypesBecomePNG() async throws {
        let fixture = try await BrowserFixture.make()
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let collection = fixture.collection

        // Scan Documents hands over a PDF.
        let pdf = Data("%PDF-1.4\n%fixture\n".utf8)
        var before = fixture.fakes.jobs.intents.count
        #expect(deliver(pdf, type: .pdf, to: collection))
        try await eventuallyOnMain("the scan is written") { !newDocuments(fixture, after: before).isEmpty }
        let scan = try #require(newDocuments(fixture, after: before).first)
        #expect(scan.name == "Scan.pdf" && scan.data == pdf)
        LocalizationOverride.$language.withValue("de") {
            #expect(ContinuityCameraImport.fileName(for: .init(data: pdf, fileExtension: "pdf", isScan: true)) == "Scan.pdf")
        }

        // A TIFF (a sketch) is stored as PNG.
        before = fixture.fakes.jobs.intents.count
        let tiff = try image(.tiff)
        #expect(deliver(tiff, type: .tiff, to: collection))
        try await eventuallyOnMain("the sketch is written") { !newDocuments(fixture, after: before).isEmpty }
        let sketch = try #require(newDocuments(fixture, after: before).first)
        #expect(sketch.name == "Image.png")
        #expect(NSBitmapImageRep(data: sketch.data)?.pixelsWide == 8)
        #expect(sketch.data.starts(with: [0x89, 0x50, 0x4E, 0x47]), "PNG signature")

        // Nothing usable on the pasteboard: refused, nothing written.
        before = fixture.fakes.jobs.intents.count
        #expect(!deliver(Data("text".utf8), type: .string, to: collection))
        await fixture.settle()
        #expect(newDocuments(fixture, after: before).isEmpty)
    }
}
