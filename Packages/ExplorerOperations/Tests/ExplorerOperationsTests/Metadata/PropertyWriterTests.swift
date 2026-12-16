import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import ExplorerOperations

/// The `PropertyWriter` (D-26, PANE-075, PANE-129, DEV-163, DEV-164, DEV-169, DEV-064, DEV-156,
/// PANE-113, PANE-119): round trips on real files, undo, read-only rules and messages.
@Suite(.timeLimit(.minutes(3)))
struct PropertyWriterTests {
    func write(_ targets: [URL], _ changes: [PropertyChange], context: WriterTestContext = WriterTestContext()) async throws -> OperationOutcome {
        try await PropertyWriteJob(targets: targets, changes: changes).run(in: context)
    }

    func current(_ fields: Set<PropertyField>, _ url: URL) async throws -> [PropertyChange] {
        try await PropertyWriter.current(fields, of: url, io: WriterIOQueue(label: "test"))
    }

    /// Runs the undo of an outcome (what the engine's UndoExecutor does for restoreMetadata).
    func undo(_ outcome: OperationOutcome) async throws {
        let record = try #require(outcome.undo)
        for step in record.inverseSteps {
            guard case .restoreMetadata(let state, let values) = step else { continue }
            let job = try #require(WriterUndo.restorationJob(values: values, at: URL(fileURLWithPath: state.path),
                                                             dependencies: .init(passwords: ArchivePasswordStore())))
            _ = try await job.run(in: WriterTestContext())
        }
    }

    // MARK: Finder metadata

    @Test func tagsAreSetAddedRemovedAndUndone() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "a")
        try FinderMetadataWriter.setTags([FinderTag(name: "Old")], on: file)
        let outcome = try await write([file], [.tags([FinderTag(name: "Red", color: .red), FinderTag(name: "Work")])])
        #expect(try FinderMetadataWriter.tags(of: file) == [FinderTag(name: "Red", color: .red), FinderTag(name: "Work")])
        #expect(outcome.undo?.kind == .setTags)
        #expect(outcome.undo?.action == .changeTags)
        _ = try await write([file], [.addTags([FinderTag(name: "Blue", color: .blue), FinderTag(name: "red")])])
        #expect(try FinderMetadataWriter.tags(of: file).map(\.name) == ["Red", "Work", "Blue"])
        _ = try await write([file], [.removeTags(["work"])])
        #expect(try FinderMetadataWriter.tags(of: file).map(\.name) == ["Red", "Blue"])
        try await undo(outcome)
        #expect(try FinderMetadataWriter.tags(of: file) == [FinderTag(name: "Old")])
    }

    @Test func finderCommentsAreBinaryPropertyListsAndEmptyRemoves() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("c.txt", contents: "c")
        _ = try await write([file], [.finderComment("Größer als 5 €")])
        let raw = try #require(try WriterXattr.get(FinderMetadataWriter.commentAttribute, of: file))
        #expect(raw.prefix(6) == Data("bplist".utf8))
        #expect(try await current([.finderComment], file) == [.finderComment("Größer als 5 €")])
        _ = try await write([file], [.finderComment("")])
        #expect(try WriterXattr.get(FinderMetadataWriter.commentAttribute, of: file) == nil)
    }

    @Test func ratingsOfOtherFilesUseTheSpotlightAttribute() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("r.txt", contents: "r")
        _ = try await write([file], [.rating(4)])
        #expect(try await current([.rating], file) == [.rating(4)])
        #expect(try WriterXattr.get(FinderMetadataWriter.ratingAttribute, of: file) != nil)
        _ = try await write([file], [.rating(0)])
        #expect(try WriterXattr.get(FinderMetadataWriter.ratingAttribute, of: file) == nil)
    }

    @Test func lockedAndHiddenFlagsAreSetAndUndone() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("flags.txt", contents: "f")
        let outcome = try await write([file], [.locked(true), .hidden(true)])
        let flags = try WriterPOSIX.flags(file)
        #expect(flags & UInt32(UF_IMMUTABLE) != 0)
        #expect(flags & UInt32(UF_HIDDEN) != 0)
        #expect(outcome.undo?.kind == .setAttributes)
        #expect(PropertyWriter.writableFields(for: file) == [.locked])
        try await undo(outcome)
        let restored = try WriterPOSIX.flags(file)
        #expect(restored & UInt32(UF_IMMUTABLE | UF_HIDDEN) == 0)
    }

    @Test func otherChangesOfALockedFileFailAndNameTheFile() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("locked.txt", contents: "l")
        try directory.setLocked("locked.txt")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await write([file], [.finderComment("x")], context: context)
        #expect(outcome.skippedItems == [file])
        let failure = try #require(outcome.failures.first)
        #expect(LocalizationOverride.withLanguage("en") { PropertyWriter.failureMessage(for: failure) }
            == "The property couldn’t be saved because the file “locked.txt” is read-only.")
        #expect(LocalizationOverride.withLanguage("de") { PropertyWriter.failureMessage(for: failure) }
            == "Die Eigenschaft konnte nicht gesichert werden, da die Datei „locked.txt“ schreibgeschützt ist.")
        // Unlocking and commenting in one step works: unlocking goes first.
        _ = try await write([file], [.locked(false), .finderComment("x")])
        #expect(try await current([.finderComment], file) == [.finderComment("x")])
    }

    @Test func extensionStationeryBackupPinnedAndDates() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("doc.txt", contents: "d")
        let created = Date(timeIntervalSince1970: 1_400_000_000)
        let modified = Date(timeIntervalSince1970: 1_500_000_000)
        _ = try await write([file], [.extensionHidden(true), .stationery(true), .excludedFromBackup(true), .pinned(true),
                                     .dateCreated(created), .dateModified(modified)])
        let values = try file.resourceValues(forKeys: [.hasHiddenExtensionKey, .isExcludedFromBackupKey, .creationDateKey, .contentModificationDateKey])
        #expect(values.hasHiddenExtension == true)
        #expect(values.isExcludedFromBackup == true)
        #expect(values.creationDate == created)
        #expect(values.contentModificationDate == modified)
        #expect(try WriterXattr.get(FinderMetadataWriter.pinnedAttribute, of: file) == Data("1".utf8))
        let info = try #require(try WriterXattr.get(FinderMetadataWriter.finderInfoAttribute, of: file))
        #expect(FinderMetadataWriter.finderFlags(of: info) & FinderMetadataWriter.stationeryFlag != 0)
        _ = try await write([file], [.stationery(false), .pinned(false), .excludedFromBackup(false)])
        #expect(try WriterXattr.get(FinderMetadataWriter.pinnedAttribute, of: file) == nil)
        #expect(try await current([.stationery, .excludedFromBackup], file).contains(.stationery(false)))
    }

    @Test func unblockRemovesTheQuarantineAndUndoRestoresIt() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("download.zip", contents: "z")
        let quarantine = Data("0083;66f1f2a0;Safari;5E1F2A3B-0000-0000-0000-000000000000".utf8)
        try WriterXattr.set(FinderMetadataWriter.quarantineAttribute, quarantine, on: file)
        #expect(PropertyWriter.writableFields(for: file).contains(.quarantine))
        let outcome = try await write([file], [.quarantine(nil)])
        #expect(try WriterXattr.get(FinderMetadataWriter.quarantineAttribute, of: file) == nil)
        try await undo(outcome)
        #expect(try WriterXattr.get(FinderMetadataWriter.quarantineAttribute, of: file) != nil)
    }

    @Test func dotNamesHaveNoHiddenBox() throws {
        let directory = try TemporaryDirectory()
        let profile = try directory.createFile(".profile", contents: "p")
        let plain = try directory.createFile("plain.txt", contents: "p")
        #expect(!PropertyWriter.writableFields(for: profile).contains(.hidden))
        #expect(PropertyWriter.writableFields(for: plain).contains(.hidden))
        #expect(LocalizationOverride.withLanguage("en") { AttributeJob.dotNameHiddenToolTip } == "Names that begin with a period are always hidden.")
        #expect(LocalizationOverride.withLanguage("de") { AttributeJob.dotNameHiddenToolTip } == "Namen, die mit einem Punkt beginnen, sind immer ausgeblendet.")
    }

    @Test func readOnlyVolumesHaveNoEditableFields() {
        #expect(PropertyWriter.writableFields(for: URL(fileURLWithPath: "/System/Library/CoreServices/SystemVersion.plist")).isEmpty)
        #expect(PropertyWriter.writableFields(for: URL(fileURLWithPath: "/nonexistent/file")).isEmpty)
    }

    @Test func placeholdersFollowTheLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { [PropertyField.tags, .authors, .finderComment, .title].compactMap(PropertyWriter.placeholder(for:)) }
            == ["Add a tag", "Add an author", "Add comments", "Add a title"])
        #expect(LocalizationOverride.withLanguage("de") { [PropertyField.tags, .authors, .finderComment, .title].compactMap(PropertyWriter.placeholder(for:)) }
            == ["Tag hinzufügen", "Autor hinzufügen", "Kommentare hinzufügen", "Titel hinzufügen"])
        #expect(PropertyWriter.placeholder(for: .year) == nil)
    }

    @Test func invalidValuesAreRejected() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("v.txt", contents: "v")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await write([file], [.rating(7)], context: context)
        #expect(outcome.failures.first?.error.kind == .unsupported)
        #expect(PropertyValueValidation.year("2024") == 2024)
        #expect(PropertyValueValidation.year("20245") == nil)
        #expect(PropertyValueValidation.year("abc") == nil)
        #expect(PropertyValueValidation.track("3/12") == TrackNumber(number: 3, total: 12))
        #expect(PropertyValueValidation.track("3") == TrackNumber(number: 3))
        #expect(PropertyValueValidation.track("12/3") == nil)
        #expect(PropertyValueValidation.track("x") == nil)
        #expect(PropertyValueValidation.rating(5) == 5)
        #expect(PropertyValueValidation.rating(6) == nil)
    }

    @Test func batchesAreOneUndoStepAndFailuresAreSkipped() async throws {
        let directory = try TemporaryDirectory()
        let files = try (0..<5).map { try directory.createFile("f\($0).txt", contents: "\($0)") }
        try directory.setLocked("f2.txt")
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await write(files, [.finderComment("batch")], context: context)
        #expect(outcome.affectedItems.count == 4)
        #expect(outcome.skippedItems == [files[2]])
        #expect(outcome.undo?.items.count == 4)
        #expect(context.reports.last?.completedItems == 5)
    }

    // MARK: Images

    @Test func jpegTitleAndRatingRoundTripLosslessly() async throws {
        let directory = try TemporaryDirectory()
        let photo = try MetadataFixtures.jpeg(at: directory.url("photo.jpg"))
        try WriterXattr.set("com.example.keep", Data("x".utf8), on: photo)
        let created = Date(timeIntervalSince1970: 1_300_000_000)
        var values = URLResourceValues()
        values.creationDate = created
        var url = photo
        try url.setResourceValues(values)
        let scan = try MetadataFixtures.jpegScanData(photo)
        let outcome = try await write([photo], [.title("Beach"), .rating(4), .authors(["Alex", "Sam"]), .keywords(["summer", "sea"])])
        #expect(outcome.failures.isEmpty)
        #expect(try MetadataFixtures.jpegScanData(photo) == scan)
        let read = try await current([.title, .rating, .authors, .keywords], photo)
        #expect(read.contains(.title("Beach")))
        #expect(read.contains(.rating(4)))
        #expect(read.contains(.authors(["Alex", "Sam"])))
        #expect(read.contains(.keywords(["summer", "sea"])))
        #expect(try WriterXattr.get("com.example.keep", of: photo) == Data("x".utf8))
        #expect(try photo.resourceValues(forKeys: [.creationDateKey]).creationDate == created)
        // Existing EXIF survives the rewrite.
        let exif = MetadataFixtures.properties(photo)[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:05:17 10:30:00")
        try await undo(outcome)
        let undone = try await current([.title, .rating], photo)
        #expect(undone.contains(.title(nil)))
        #expect(undone.contains(.rating(nil)))
    }

    @Test func jpegDateTakenAndLocationAreEditable() async throws {
        let directory = try TemporaryDirectory()
        let photo = try MetadataFixtures.jpeg(at: directory.url("photo.jpg"))
        let taken = Date(timeIntervalSince1970: 1_600_000_000)
        _ = try await write([photo], [.dateTaken(taken), .location(GPSLocation(latitude: -33.8568, longitude: 151.2153, altitude: 12))])
        let read = try await current([.dateTaken, .location], photo)
        guard case .dateTaken(let date?) = read.first(where: { $0.field == .dateTaken }) else { Issue.record("no date"); return }
        #expect(abs(date.timeIntervalSince(taken)) < 1)
        guard case .location(let location?) = read.first(where: { $0.field == .location }) else { Issue.record("no location"); return }
        #expect(abs(location.latitude + 33.8568) < 0.0001)
        #expect(abs(location.longitude - 151.2153) < 0.0001)
        #expect(location.altitude.map { abs($0 - 12) < 0.01 } == true)
        _ = try await write([photo], [.location(nil)])
        #expect(MetadataFixtures.properties(photo)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func orientationChangesLosslessly() async throws {
        let directory = try TemporaryDirectory()
        let photo = try MetadataFixtures.jpeg(at: directory.url("rotate.jpg"))
        let scan = try MetadataFixtures.jpegScanData(photo)
        let outcome = try await write([photo], [.orientation(6)])
        #expect((MetadataFixtures.properties(photo)[kCGImagePropertyOrientation] as? NSNumber)?.intValue == 6)
        #expect(try MetadataFixtures.jpegScanData(photo) == scan)
        try await undo(outcome)
        #expect((MetadataFixtures.properties(photo)[kCGImagePropertyOrientation] as? NSNumber)?.intValue == 1)
    }

    @Test func pngTitlesAreWritten() async throws {
        let directory = try TemporaryDirectory()
        let image = try Fixtures.writeImage(to: directory.url("image.png"), type: .png)
        let pixels = try MetadataFixtures.pixels(image)
        let outcome = try await write([image], [.title("PNG title"), .rating(2)])
        #expect(outcome.failures.isEmpty)
        let read = try await current([.title, .rating], image)
        #expect(read.contains(.title("PNG title")))
        #expect(read.contains(.rating(2)))
        // PNG is lossless: every pixel value is unchanged after the rewrite.
        #expect(try MetadataFixtures.pixels(image) == pixels)
        // A second edit of a PNG that already has XMP keeps the first value.
        _ = try await write([image], [.rating(4)])
        #expect(try await current([.title, .rating], image).contains(.title("PNG title")))
        #expect(try await current([.rating], image) == [.rating(4)])
        #expect(ImageMetadataWriter.microsoftRating(2) == 25)
        #expect(ImageMetadataWriter.microsoftRating(5) == 99)
    }

    // MARK: PDF

    @Test func pdfDocumentInformationRoundTrips() async throws {
        let directory = try TemporaryDirectory()
        let pdf = try Fixtures.writePDF(to: directory.url("doc.pdf"))
        let outcome = try await write([pdf], [.title("Report"), .subject("Quarterly"), .authors(["Alex", "Sam"]), .keywords(["q1", "sales"])])
        #expect(outcome.failures.isEmpty)
        let attributes = try #require(PDFDocument(url: pdf)?.documentAttributes)
        #expect(attributes[PDFDocumentAttribute.titleAttribute] as? String == "Report")
        #expect(attributes[PDFDocumentAttribute.authorAttribute] as? String == "Alex; Sam")
        #expect(PDFDocument(url: pdf)?.pageCount == 2)
        let read = try await current([.title, .subject, .authors, .keywords], pdf)
        #expect(read.contains(.authors(["Alex", "Sam"])))
        #expect(read.contains(.keywords(["q1", "sales"])))
        try await undo(outcome)
        #expect(try await current([.title], pdf) == [.title("Fixture")])
    }

    // MARK: Audio

    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/afconvert")))
    func m4aAlbumAndYearRoundTrip() async throws {
        let directory = try TemporaryDirectory()
        guard let song = MetadataFixtures.m4a(at: directory.url("song.m4a")) else { return }
        let before = try Data(contentsOf: song).count
        let outcome = try await write([song], [.album("My Album"), .year(2021), .title("Song"), .artist(["A", "B"]), .track(TrackNumber(number: 3, total: 9)),
                                               .genre("Jazz"), .composer(["C"]), .albumArtist("Band")])
        #expect(outcome.failures.isEmpty, "\(outcome.failures)")
        let read = try await current([.album, .year, .title, .artist, .track, .genre, .composer, .albumArtist], song)
        #expect(read.contains(.album("My Album")))
        #expect(read.contains(.year(2021)))
        #expect(read.contains(.title("Song")))
        #expect(read.contains(.artist(["A", "B"])))
        #expect(read.contains(.track(TrackNumber(number: 3, total: 9))))
        #expect(read.contains(.genre("Jazz")))
        #expect(read.contains(.albumArtist("Band")))
        #expect(abs(try Data(contentsOf: song).count - before) < 4_096)
        try await undo(outcome)
        #expect(try await current([.album], song) == [.album(nil)])
    }

    @Test func id3TagsAreWrittenAsVersion24AndKeepOtherFrames() async throws {
        let directory = try TemporaryDirectory()
        let mp3 = try MetadataFixtures.mp3WithVersion23Tag(at: directory.url("track.mp3"))
        #expect(try await current([.title, .artist], mp3) == [.artist(["Old Artist"]), .title("Old Title")])
        let outcome = try await write([mp3], [.title("Neuer Titel"), .year(1999), .track(TrackNumber(number: 2, total: 10)), .genre("Rock"),
                                              .album("Älbum")])
        #expect(outcome.failures.isEmpty)
        let data = try Data(contentsOf: mp3)
        #expect(data.prefix(4) == Data([0x49, 0x44, 0x33, 4]))
        let tag = try ID3TagWriter.parse(data)
        #expect(tag.frames.contains { $0.id == "PRIV" })
        #expect(data.suffix(MetadataFixtures.audioPayload.count) == MetadataFixtures.audioPayload)
        let read = try await current([.title, .artist, .year, .track, .genre, .album], mp3)
        #expect(read.contains(.title("Neuer Titel")))
        #expect(read.contains(.artist(["Old Artist"])))
        #expect(read.contains(.year(1999)))
        #expect(read.contains(.track(TrackNumber(number: 2, total: 10))))
        #expect(read.contains(.album("Älbum")))
        try await undo(outcome)
        #expect(try await current([.title], mp3) == [.title("Old Title")])
    }

    @Test func mp3FilesWithoutTagGetOne() async throws {
        let directory = try TemporaryDirectory()
        let mp3 = try directory.createFile("plain.mp3", data: MetadataFixtures.audioPayload)
        _ = try await write([mp3], [.artist(["X", "Y"])])
        #expect(try await current([.artist], mp3) == [.artist(["X", "Y"])])
        #expect(try Data(contentsOf: mp3).suffix(MetadataFixtures.audioPayload.count) == MetadataFixtures.audioPayload)
        #expect(ID3TagWriter.genreName("(17)") == "Rock")
        #expect(ID3TagWriter.genreName("8") == "Jazz")
        #expect(ID3TagWriter.genreName("Chanson") == "Chanson")
        #expect(ID3TagWriter.removeUnsynchronisation([0xFF, 0x00, 0xE0, 0x01]) == [0xFF, 0xE0, 0x01])
    }

    // MARK: Office Open XML

    @Test func officeCorePropertiesAreRewrittenAndOtherPartsKept() async throws {
        let directory = try TemporaryDirectory()
        let docx = try MetadataFixtures.docx(at: directory.url("Letter.docx"), withCoreProperties: true)
        let before = try ZipArchiveFile(url: docx)
        let documentEntry = try #require(before.entries.first { $0.name() == "word/document.xml" })
        let (_, offset) = try before.localHeader(of: documentEntry)
        let storedBefore = try before.read(at: offset, count: Int(documentEntry.compressedSize))
        let outcome = try await write([docx], [.title("New Title"), .subject("Subject"), .authors(["Alex", "Sam"]), .keywords(["a", "b"]),
                                               .categories(["Letters"])])
        #expect(outcome.failures.isEmpty)
        let read = try await current([.title, .subject, .authors, .keywords, .categories], docx)
        #expect(read.contains(.title("New Title")))
        #expect(read.contains(.authors(["Alex", "Sam"])))
        #expect(read.contains(.keywords(["a", "b"])))
        #expect(read.contains(.categories(["Letters"])))
        let after = try ZipArchiveFile(url: docx)
        let documentAfter = try #require(after.entries.first { $0.name() == "word/document.xml" })
        let (_, offsetAfter) = try after.localHeader(of: documentAfter)
        #expect(try after.read(at: offsetAfter, count: Int(documentAfter.compressedSize)) == storedBefore)
        #expect(try runTool("/usr/bin/unzip", ["-t", docx.path]).status == 0)
        try await undo(outcome)
        #expect(try await current([.title], docx) == [.title("Original Title")])
    }

    @Test func officePackagesWithoutCorePropertiesGetThem() async throws {
        let directory = try TemporaryDirectory()
        let docx = try MetadataFixtures.docx(at: directory.url("Bare.docx"), withCoreProperties: false)
        _ = try await write([docx], [.title("Created")])
        #expect(try await current([.title], docx) == [.title("Created")])
        let file = try ZipArchiveFile(url: docx)
        let rels = String(decoding: try #require(try OOXMLCorePropertiesWriter.part("_rels/.rels", in: file)), as: UTF8.self)
        #expect(rels.contains("metadata/core-properties"))
        let types = String(decoding: try #require(try OOXMLCorePropertiesWriter.part("[Content_Types].xml", in: file)), as: UTF8.self)
        #expect(types.contains("/docProps/core.xml"))
    }

    // MARK: Remove Properties (PANE-129)

    @Test func aCleanCopyHasNoMetadataAndTheOriginalIsUnchanged() async throws {
        let directory = try TemporaryDirectory()
        let photo = try MetadataFixtures.jpeg(at: directory.url("photo.jpg"))
        try WriterXattr.set(FinderMetadataWriter.whereFromAttribute, try WriterXattr.propertyListData(["https://example.com/p.jpg"]), on: photo)
        let original = try Data(contentsOf: photo)
        let outcome = try await LocalizationOverride.withLanguage("de") {
            try await RemovePropertiesJob(targets: [photo], mode: .copyWithAllRemoved).run(in: WriterTestContext())
        }
        let copy = try #require(outcome.createdItems.first)
        #expect(copy.lastPathComponent == "photo - Kopie.jpg")
        #expect(try Data(contentsOf: photo) == original)
        let properties = MetadataFixtures.properties(copy)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect((properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] == nil)
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        #expect(try WriterXattr.get(FinderMetadataWriter.whereFromAttribute, of: copy) == nil)
        #expect(try MetadataFixtures.jpegScanData(copy) == MetadataFixtures.jpegScanData(photo))
        #expect(outcome.undo?.inverseSteps.count == 1)
        let english = try await LocalizationOverride.withLanguage("en") {
            try await RemovePropertiesJob(targets: [photo], mode: .copyWithAllRemoved).run(in: WriterTestContext())
        }
        #expect(english.createdItems.first?.lastPathComponent == "photo - Copy.jpg")
    }

    @Test func removingGPSAndWhereFromKeepsOtherEXIFAndIsOneUndoStep() async throws {
        let directory = try TemporaryDirectory()
        let photos = try (0..<2).map { try MetadataFixtures.jpeg(at: directory.url("p\($0).jpg")) }
        for photo in photos {
            try WriterXattr.set(FinderMetadataWriter.whereFromAttribute, try WriterXattr.propertyListData(["https://example.com"]), on: photo)
        }
        #expect(RemovePropertiesJob.removableFields(for: photos[0]).isSuperset(of: [.location, .whereFrom, .cameraSerialNumber, .title]))
        let outcome = try await RemovePropertiesJob(targets: photos, mode: .remove([.location, .whereFrom])).run(in: WriterTestContext())
        #expect(outcome.undo?.items.count == 2)
        for photo in photos {
            let properties = MetadataFixtures.properties(photo)
            #expect(properties[kCGImagePropertyGPSDictionary] == nil)
            #expect((properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:05:17 10:30:00")
            #expect(try WriterXattr.get(FinderMetadataWriter.whereFromAttribute, of: photo) == nil)
        }
        try await undo(outcome)
        #expect(MetadataFixtures.properties(photos[0])[kCGImagePropertyGPSDictionary] != nil)
        #expect(try WriterXattr.get(FinderMetadataWriter.whereFromAttribute, of: photos[1]) != nil)
    }

    // MARK: Undo coding and administrator commands

    @Test func everyChangeSurvivesItsUndoCoding() {
        let changes: [PropertyChange] = [
            .tags([FinderTag(name: "A", color: .green), FinderTag(name: "B")]), .finderComment(nil), .finderComment("c"), .rating(3), .rating(nil), .hidden(true), .locked(false), .extensionHidden(true),
            .stationery(false), .excludedFromBackup(true), .quarantine(Data([1, 2])), .quarantine(nil), .pinned(true),
            .dateCreated(Date(timeIntervalSince1970: 5)), .dateModified(Date(timeIntervalSince1970: 6)), .whereFrom(Data([3])), .dateDownloaded(nil),
            .title("t"), .subject(nil), .authors(["x", "y"]), .keywords([]), .categories(["c"]), .dateTaken(nil),
            .dateTaken(Date(timeIntervalSince1970: 7)), .location(GPSLocation(latitude: 1, longitude: 2, altitude: 3)), .location(nil),
            .orientation(6), .cameraMaker("m"), .cameraModel(nil), .cameraSerialNumber("s"), .artist(["a"]), .album(nil), .albumArtist("b"),
            .year(2000), .year(nil), .track(TrackNumber(number: 1, total: 2)), .track(nil), .genre("g"), .composer([]),
        ]
        for change in changes {
            #expect(PropertyChange(field: change.field, settingValue: change.settingValue) == change, "\(change)")
        }
        #expect(PropertyChange.changes(fromUndoValues: ["unknown": .int(1), "rating": .int(2)]) == [.rating(2)])
    }

    @Test func flagChangesOfForeignItemsMapToVettedCommands() throws {
        let url = URL(fileURLWithPath: "/tmp/foreign.txt")
        let builder = PropertyWriteJob.privilegedCommands(for: [.hidden(true), .locked(false), .quarantine(nil)])
        let commands = builder.map { $0(url) } ?? []
        #expect(commands.map(\.description) == [
            "/usr/bin/chflags -h nouchg /tmp/foreign.txt", "/usr/bin/xattr -d com.apple.quarantine /tmp/foreign.txt",
            "/usr/bin/chflags -h hidden /tmp/foreign.txt",
        ])
        // Locking comes last, after the other changes.
        let locking = PropertyWriteJob.privilegedCommands(for: [.locked(true), .hidden(false)]).map { $0(url) } ?? []
        #expect(locking.map(\.description) == ["/usr/bin/chflags -h nohidden /tmp/foreign.txt", "/usr/bin/chflags -h uchg /tmp/foreign.txt"])
        #expect(PropertyWriteJob.privilegedCommands(for: [.title("x")]) == nil)
    }

    @Test func restorationJobsMatchTheirKeys() {
        let item = URL(fileURLWithPath: "/tmp/item")
        let dependencies = WriterUndo.Dependencies(passwords: ArchivePasswordStore())
        #expect(WriterUndo.restorationJob(values: ["tags": .array([])], at: item, dependencies: dependencies) is PropertyWriteJob)
        #expect(WriterUndo.restorationJob(values: [ZipUpdateJob.removeEntriesUndoKey: .array([.string("a")])], at: item, dependencies: dependencies) is ZipUpdateJob)
        #expect(WriterUndo.restorationJob(values: [PermissionsJob.modeUndoKey: .int(0o644)], at: item, dependencies: dependencies) is PermissionsJob)
        #expect(WriterUndo.restorationJob(values: [FileCompressionJob.undoKey: .bool(false)], at: item, dependencies: dependencies) is FileCompressionJob)
        #expect(WriterUndo.restorationJob(values: [CustomIconJob.undoKey: .null], at: item, dependencies: dependencies) is CustomIconJob)
        #expect(WriterUndo.restorationJob(values: ["other": .int(1)], at: item, dependencies: dependencies) == nil)
        #expect(WriterUndo.handles("attributes.hidden"))
        #expect(!WriterUndo.handles("somethingElse"))
    }
}
