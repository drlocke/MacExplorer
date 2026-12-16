import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExplorerSearch

/// Extended properties for columns, the details pane and the post-filter (plan §4.2, SRCH-056,
/// SRCH-057, SRCH-058, SRCH-060 … SRCH-062, PANE-134).
@Suite(.timeLimit(.minutes(3)))
struct MetadataProviderTests {
    let directory: TemporaryDirectory
    let provider = MetadataProvider(spotlight: FakeSpotlightAttributeReader([:]))

    init() throws {
        directory = try TemporaryDirectory()
    }

    func item(_ url: URL) -> FileItem {
        FileManagerDirectoryEnumerator.makeItem(url) ?? FileItem(url: url, kind: .file)
    }

    @Test func imagePropertiesFromExif() async throws {
        let url = try Fixtures.writeImage(to: directory.url("photo.jpg"), width: 80, height: 60, type: .jpeg, cameraModel: "EOS R5", dateTaken: "2024:05:17 10:30:00", orientation: 6)
        let values = await provider.values(for: item(url), keys: [.cameraModel, .cameraMaker, .dateTaken, .dimensions, .width, .height, .orientation])
        #expect(values[.cameraModel] == .string("EOS R5"))
        #expect(values[.cameraMaker] == .string("Fixture"))
        // Orientation 6 (rotate 90°) swaps the dimensions.
        #expect(values[.dimensions] == .dimensions(width: 60, height: 80))
        #expect(values[.width] == .integer(60))
        #expect(values[.orientation] == .string("rotate90"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        #expect(values[.dateTaken] == .date(calendar.date(from: DateComponents(year: 2024, month: 5, day: 17, hour: 10, minute: 30))!))
    }

    @Test func imageConversionsArePure() {
        let values = ImageMetadataReader.values(properties: [
            kCGImagePropertyPixelWidth: 4_000, kCGImagePropertyPixelHeight: 3_000, kCGImagePropertyDepth: 8, kCGImagePropertyHasAlpha: false,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifFNumber: 2.8, kCGImagePropertyExifISOSpeedRatings: [1_600], kCGImagePropertyExifFlash: 0x19,
                kCGImagePropertyExifMeteringMode: 5, kCGImagePropertyExifExposureProgram: 3, kCGImagePropertyExifMaxApertureValue: 2.97,
                kCGImagePropertyExifWhiteBalance: 1, kCGImagePropertyExifVersion: [2, 3, 2], kCGImagePropertyExifLightSource: 9,
            ] as [CFString: Any],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 48.85, kCGImagePropertyGPSLatitudeRef: "N", kCGImagePropertyGPSLongitude: 2.29, kCGImagePropertyGPSLongitudeRef: "W"] as [CFString: Any],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCKeywords: ["Workflow", "Travel"], kCGImagePropertyIPTCObjectName: "Tower"] as [CFString: Any],
        ], metadata: nil, typeIdentifier: "public.jpeg")
        #expect(values[.dimensions] == .dimensions(width: 4_000, height: 3_000))
        #expect(values[.bitDepth] == .integer(24))
        #expect(values[.fStop] == .number(2.8))
        #expect(values[.isoSpeed] == .integer(1_600))
        #expect(values[.flashMode] == .string("flashAuto"))
        #expect(values[.meteringMode] == .string("pattern"))
        #expect(values[.exposureProgram] == .string("aperturePriority"))
        #expect(values[.maxAperture] == .number(2.8))
        #expect(values[.whiteBalance] == .string("manual"))
        #expect(values[.exifVersion] == .string("0232"))
        #expect(values[.lightSource] == .string("fineWeather"))
        #expect(values[.latitude] == .number(48.85))
        #expect(values[.longitude] == .number(-2.29))
        #expect(values[.keywords] == .strings(["Workflow", "Travel"]))
        #expect(values[.title] == .string("Tower"))
        #expect(values[.compression] == .string("jpeg"))
    }

    @Test func flashAndRatingMappings() {
        #expect(ImageMetadataReader.flashModeID(0x00) == "noFlash")
        #expect(ImageMetadataReader.flashModeID(0x01) == "flash")
        #expect(ImageMetadataReader.flashModeID(0x09) == "flashCompulsory")
        #expect(ImageMetadataReader.flashModeID(0x10) == "noFlashCompulsory")
        #expect(ImageMetadataReader.flashModeID(0x18) == "noFlashAuto")
        #expect(ImageMetadataReader.flashModeID(0x49) == "flashCompulsoryRedEye")
        #expect(ImageMetadataReader.flashModeID(0x20) == "noFlashFunction")
        #expect(ImageMetadataReader.flashFired("flashAuto") == true && ImageMetadataReader.flashFired("noFlash") == false)
        // Appendix C §C.3.4 read column.
        #expect([1, 12, 13, 37, 38, 62, 63, 75, 87, 88, 99].map(ImageMetadataReader.windowsRatingStars) == [1, 1, 2, 2, 3, 3, 4, 4, 4, 5, 5])
        #expect(MediaMetadataReader.popmStars(1) == 1 && MediaMetadataReader.popmStars(196) == 4 && MediaMetadataReader.popmStars(255) == 5)
        #expect(ImageMetadataReader.exifDate("2024:05:17 10:30:00", offset: "+02:00") == Date(timeIntervalSince1970: 1_715_934_600))
    }

    @Test func pdfProperties() async throws {
        let url = try Fixtures.writePDF(to: directory.url("doc.pdf"), pages: 12, title: "Budget Plan")
        let values = await provider.values(for: item(url), keys: [.pages, .title, .authors])
        #expect(values[.pages] == .integer(12))
        #expect(values[.title] == .string("Budget Plan"))
        #expect(values[.authors] == .strings(["MacExplorer Tests"]))
    }

    @Test func officeOpenXMLProperties() async throws {
        let url = try DocumentFixtures.writeDOCX(to: directory.url("report.docx"), in: directory, text: "x", title: "Annual Report", creator: "Stephen King", words: 1_234)
        let keys: Set<PropertyKey> = [.title, .authors, .keywords, .comments, .lastSavedBy, .revisionNumber, .wordCount, .pages, .company, .manager, .programName, .categories, .totalEditingTime, .contentCreated, .template, .subject]
        let values = await provider.values(for: item(url), keys: keys)
        #expect(values[.title] == .string("Annual Report"))
        #expect(values[.authors] == .strings(["Stephen King"]))
        #expect(values[.keywords] == .strings(["finance", "Workflow"]))
        #expect(values[.comments] == .string("Embedded comment"))
        #expect(values[.lastSavedBy] == .string("Alex"))
        #expect(values[.revisionNumber] == .string("7"))
        #expect(values[.wordCount] == .integer(1_234))
        #expect(values[.pages] == .integer(12))
        #expect(values[.company] == .string("Contoso"))
        #expect(values[.manager] == .string("Jordan"))
        #expect(values[.programName] == .string("Microsoft Office Word"))
        #expect(values[.categories] == .strings(["Reports", "Finance"]))
        #expect(values[.totalEditingTime] == .duration(5_400))
        #expect(values[.template] == .string("Normal.dotm"))
        #expect(values[.subject] == .string("Quarterly"))
        #expect(values[.contentCreated] == .date(Date(timeIntervalSince1970: 1_709_287_200)))
        let custom = await provider.customDocumentProperties(of: url)
        #expect(custom.map(\.name) == ["Project", "Budget"])
        #expect(custom.first { $0.name == "Budget" }?.value == .integer(42))
        #expect(custom.first { $0.name == "Project" }?.value == .string("Apollo"))
    }

    @Test func presentationAndOpenDocumentProperties() async throws {
        let pptx = try DocumentFixtures.writePPTX(to: directory.url("deck.pptx"), in: directory, slideText: "x", slides: 25)
        let deck = await provider.values(for: item(pptx), keys: [.slideCount, .noteCount, .hiddenSlideCount, .presentationFormat])
        #expect(deck[.slideCount] == .integer(25))
        #expect(deck[.noteCount] == .integer(3))
        #expect(deck[.hiddenSlideCount] == .integer(1))
        #expect(deck[.presentationFormat] == .string("Widescreen"))
        let odt = try DocumentFixtures.writeODT(to: directory.url("doc.odt"), in: directory, text: "x")
        let document = await provider.values(for: item(odt), keys: [.title, .authors, .lastSavedBy, .keywords, .pages, .wordCount, .totalEditingTime])
        #expect(document[.title] == .string("ODT Title"))
        #expect(document[.authors] == .strings(["Ada Lovelace"]))
        #expect(document[.lastSavedBy] == .string("Charles"))
        #expect(document[.keywords] == .strings(["alpha", "beta"]))
        #expect(document[.pages] == .integer(3))
        #expect(document[.wordCount] == .integer(321))
        #expect(document[.totalEditingTime] == .duration(3_723))
    }

    @Test func rtfDocumentAttributes() async throws {
        let url = try DocumentFixtures.writeRTF(to: directory.url("letter.rtf"), text: "Hello", author: "Jane Doe")
        let values = await provider.values(for: item(url), keys: [.authors, .title])
        #expect(values[.authors] == .strings(["Jane Doe"]))
        #expect(values[.title] == .string("RTF Title"))
    }

    @Test func mailHeaders() async throws {
        // SRCH-062
        let url = try DocumentFixtures.writeEML(to: directory.url("invoice.eml"), from: "Alice Example <alice@example.com>", to: "Bob <bob@example.com>, dave@example.com", subject: "=?UTF-8?B?SW52b2ljZSBNw6Ryeg==?=", attachment: true)
        let values = await provider.values(for: item(url), keys: [.from, .to, .cc, .subject, .dateSent, .dateReceived, .hasAttachments])
        #expect(values[.from] == .strings(["Alice Example <alice@example.com>"]))
        #expect(values[.to] == .strings(["Bob <bob@example.com>", "dave@example.com"]))
        #expect(values[.cc] == .strings(["Carol <carol@example.com>"]))
        #expect(values[.subject] == .string("Invoice März"))
        #expect(values[.dateSent] == .date(Date(timeIntervalSince1970: 1_715_675_400)))
        #expect(values[.dateReceived] == .date(Date(timeIntervalSince1970: 1_715_675_460)))
        #expect(values[.hasAttachments] == .bool(true))
        let plain = try DocumentFixtures.writeEML(to: directory.url("plain.eml"), from: "a@b.c", to: "d@e.f", subject: "Hi", attachment: false)
        #expect(await provider.values(for: item(plain), keys: [.hasAttachments])[.hasAttachments] == .bool(false))
    }

    @Test func mailHeaderHelpers() {
        #expect(MailHeaderReader.decodeEncodedWords("=?ISO-8859-1?Q?Gr=FC=DFe?= und =?UTF-8?B?w5w=?=") == "Grüße und Ü")
        #expect(MailHeaderReader.splitAddresses("\"Doe, Jane\" <j@x.y>, k@x.y") == ["Doe, Jane <j@x.y>", "k@x.y"])
        #expect(MailHeaderReader.rfc2822Date("14 May 2024 10:30:00 +0000 (UTC)") == Date(timeIntervalSince1970: 1_715_682_600))
        let emlx = Data("12\nSubject: Hi\n\nbody<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>date-received</key><real>1700000000</real></dict></plist>".utf8)
        let values = MailHeaderReader.values(of: emlx, isEMLX: true)
        #expect(values[.subject] == .string("Hi"))
    }

    @Test func bundleProperties() async throws {
        let bundle = directory.url("Tool.app")
        let info: [String: Any] = [
            "CFBundleShortVersionString": "2.1", "CFBundleVersion": "210", "CFBundleName": "Tool", "NSHumanReadableCopyright": "© Example",
            "CFBundleIdentifier": "local.example.tool", "CFBundlePackageType": "APPL",
        ]
        try FileManager.default.createDirectory(at: bundle.appending(path: "Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: bundle.appending(path: "Contents/Info.plist"))
        let item = FileItem(url: bundle, kind: .package, flags: .package)
        let values = await provider.values(for: item, keys: [.version, .fileVersion, .productVersion, .productName, .copyright])
        #expect(values[.version] == .string("2.1"))
        #expect(values[.fileVersion] == .string("210"))
        #expect(values[.productVersion] == .string("2.1"))
        #expect(values[.productName] == .string("Tool"))
        #expect(values[.copyright] == .string("© Example"))
    }

    @Test func extendedAttributeFallbacks() async throws {
        let url = try directory.createFile("rated.txt", contents: "x")
        try TagFixtures.setAttribute("com.apple.metadata:kMDItemFinderComment", try PropertyListSerialization.data(fromPropertyList: "Finder note", format: .binary, options: 0), on: url)
        try TagFixtures.setAttribute("com.apple.metadata:kMDItemStarRating", try PropertyListSerialization.data(fromPropertyList: 4, format: .binary, options: 0), on: url)
        try TagFixtures.setAttribute("com.apple.metadata:kMDItemWhereFroms", try PropertyListSerialization.data(fromPropertyList: ["https://example.com/a"], format: .binary, options: 0), on: url)
        let values = await provider.values(for: item(url), keys: [.comments, .rating, .whereFrom])
        #expect(values[.comments] == .string("Finder note"))
        #expect(values[.rating] == .rating(4))
        #expect(values[.whereFrom] == .strings(["https://example.com/a"]))
    }

    @Test func audioProperties() async throws {
        // SRCH-061
        let url = try DocumentFixtures.writeAudio(to: directory.url("tone.wav"), seconds: 1)
        let values = await provider.values(for: item(url), keys: [.duration, .sampleRate, .channels, .audioFormat, .audioSampleSize])
        guard case .duration(let seconds)? = values[.duration] else {
            Issue.record("no duration: \(values)")
            return
        }
        #expect(abs(seconds - 1) < 0.05)
        #expect(values[.sampleRate] == .integer(44_100))
        #expect(values[.channels] == .integer(2))
        #expect(values[.audioFormat] == .string("PCM"))
        #expect(values[.audioSampleSize] == .integer(16))
    }

    @Test func videoFrameRate() async throws {
        // SRCH-061: framerate:>50 on the 60 fps fixture.
        let url = try await DocumentFixtures.writeMovie(to: directory.url("clip.mov"), fps: 60, frames: 30)
        let values = await provider.values(for: item(url), keys: [.frameRate, .frameWidth, .frameHeight, .videoCompression, .dimensions])
        #expect(values[.frameRate] == .number(60))
        #expect(values[.frameWidth] == .integer(64))
        #expect(values[.frameHeight] == .integer(48))
        #expect(values[.videoCompression] == .string("H.264"))
        let evaluator = AQSEvaluator(query: TestSupport.parse("framerate:>50"))
        var enriched = item(url)
        for (key, value) in values { enriched.extra[key] = value }
        #expect(evaluator.matches(enriched))
    }

    @Test func mediaMetadataEntries() {
        let entries: [MediaMetadataReader.MetadataEntry] = [
            .init(identifier: "id3/TPE1", string: "The Beatles/Paul"), .init(identifier: "id3/TALB", string: "Abbey Road"),
            .init(identifier: "id3/TCON", string: "(17)"), .init(identifier: "id3/TRCK", string: "3/17"), .init(identifier: "id3/TYER", string: "1969"),
            .init(identifier: "itsk/cpil", number: 1), .init(identifier: "itlk/com.apple.iTunes.iTunEXTC", string: "us-tv|TV-14|500|"),
            .init(identifier: "id3/POPM", data: Data("x@y.z".utf8) + Data([0, 196, 0])),
        ]
        let values = MediaMetadataReader.values(of: entries)
        #expect(values[.artist] == .strings(["The Beatles", "Paul"]))
        #expect(values[.album] == .string("Abbey Road"))
        #expect(values[.genre] == .strings(["Rock"]))
        #expect(values[.track] == .integer(3))
        #expect(values[.year] == .integer(1_969))
        #expect(values[.partOfCompilation] == .bool(true))
        #expect(values[.parentalRating] == .string("TV-14"))
        #expect(values[.rating] == .rating(4))
        #expect(MediaMetadataReader.iso6709("+48.8577+002.2950+035.000/")?.latitude == 48.8577)
        #expect(MediaMetadataReader.id3GenreName("Jazz") == "Jazz")
    }

    @Test func valuesAreCachedPerFileVersion() async throws {
        let url = directory.url("x.txt")
        try Data("x".utf8).write(to: url)
        let reader = FakeSpotlightAttributeReader([SearchPaths.path(of: url): ["kMDItemUseCount": .number(7), "kMDItemWhereFroms": .strings(["https://a"])]])
        let provider = MetadataProvider(spotlight: reader)
        let file = item(url)
        #expect(await provider.values(for: file, keys: [.useCount])[.useCount] == .integer(7))
        #expect(await provider.values(for: file, keys: [.useCount])[.useCount] == .integer(7))
        #expect(reader.readCount == 1)
        #expect(provider.cachedFileCount == 1)
        provider.invalidate(url)
        #expect(provider.cachedFileCount == 0)
        #expect(await provider.values(for: file, keys: [.useCount], allowsSpotlight: false)[.useCount] == nil)
        var modified = file
        modified.dateModified = Date(timeIntervalSince1970: 5)
        _ = await provider.values(for: modified, keys: [.useCount])
        #expect(reader.readCount == 2)
    }

    @Test func loadingMergesIntoExtraAndKeepsExistingValues() async throws {
        let url = try Fixtures.writePDF(to: directory.url("doc.pdf"), pages: 4)
        var file = item(url)
        file.extra[.title] = .string("Kept")
        let loaded = await provider.loading([.title, .pages], into: [file])
        #expect(loaded[0].extra[.title] == .string("Kept"))
        #expect(loaded[0].extra[.pages] == .integer(4))
    }

    @Test func unknownAndForeignKeysAreIgnored() async throws {
        let url = try directory.createFile("a.txt", contents: "x")
        #expect(await provider.values(for: item(url), keys: [.name, .size, .gitStatus]).isEmpty)
        let entry = FileItem(url: url, kind: .archiveEntry, archivePath: "a/b")
        #expect(await provider.values(for: entry, keys: [.title]).isEmpty)
    }
}

/// The property → source mapping (SRCH-041, SRCH-049 … SRCH-063, Appendix C §C.5).
struct PropertyRegistryTests {
    @Test func spotlightAttributesPerProperty() {
        #expect(PropertyRegistry.spotlightAttributes(for: .name) == ["kMDItemDisplayName"])
        #expect(PropertyRegistry.spotlightAttributes(for: .fileName) == ["kMDItemFSName"])
        #expect(PropertyRegistry.spotlightAttributes(for: .dateModified) == ["kMDItemFSContentChangeDate"])
        #expect(PropertyRegistry.spotlightAttributes(for: .dateAccessed) == ["kMDItemLastUsedDate"])
        #expect(PropertyRegistry.spotlightAttributes(for: .authors) == ["kMDItemAuthors"])
        #expect(PropertyRegistry.spotlightAttributes(for: .tags) == ["kMDItemUserTags"])
        #expect(PropertyRegistry.spotlightAttributes(for: .categories) == ["kMDItemKeywords"])
        #expect(PropertyRegistry.spotlightAttributes(for: .rating) == ["kMDItemStarRating"])
        #expect(PropertyRegistry.spotlightAttributes(for: .wordCount).isEmpty)
        #expect(!PropertyRegistry.isSpotlightSearchable(.wordCount))
        #expect(PropertyRegistry.propertyKey(forSpotlightAttribute: "kMDItemFSSize") == .size)
    }

    @Test func readerFamiliesInPrecedenceOrder() {
        #expect(PropertyRegistry.families(for: .title) == [.spotlight, .pdf, .document, .media, .image])
        #expect(PropertyRegistry.families(for: .dateTaken) == [.image])
        #expect(PropertyRegistry.families(for: .rating) == [.spotlight, .image, .extendedAttributes, .media])
        #expect(PropertyRegistry.families(for: .wordCount) == [.document])
        #expect(PropertyRegistry.families(for: .from).contains(.mail))
        #expect(PropertyRegistry.families(for: .size).isEmpty)
        #expect(PropertyRegistry.families(for: .tags).isEmpty)
        #expect(PropertyRegistry.isProvided(.pages) && !PropertyRegistry.isProvided(.name))
    }

    @Test func spotlightValuesConvertToCatalogTypes() {
        #expect(PropertyRegistry.value(fromSpotlight: [.number(3)], for: .pages) == .integer(3))
        #expect(PropertyRegistry.value(fromSpotlight: [.strings(["a", "b"])], for: .authors) == .strings(["a", "b"]))
        #expect(PropertyRegistry.value(fromSpotlight: [.number(12.5)], for: .duration) == .duration(12.5))
        #expect(PropertyRegistry.value(fromSpotlight: [.number(9)], for: .rating) == .rating(5))
        #expect(PropertyRegistry.value(fromSpotlight: [.number(1)], for: .flashMode) == .string("flash"))
        #expect(PropertyRegistry.value(fromSpotlight: [.number(3)], for: .meteringMode) == .string("spot"))
        #expect(PropertyRegistry.value(fromSpotlight: [.number(1_920), .number(1_080)], for: .dimensions) == .dimensions(width: 1_920, height: 1_080))
        #expect(PropertyRegistry.value(fromSpotlight: [], for: .title) == .none)
    }
}

/// Spotlight results as items (NAV-G006, SRCH-012, D-23).
struct SpotlightItemFactoryTests {
    @Test func namesComeFromTheURLThroughTheDisplayCodec() {
        let result = SpotlightResult(url: URL(fileURLWithPath: "/System/Volumes/Data/Users/alex/AC:DC.txt"), attributes: [
            "kMDItemDisplayName": .string("wrong"), "kMDItemContentType": .string("public.plain-text"), "kMDItemFSSize": .number(12),
            "kMDItemLastUsedDate": .date(Date(timeIntervalSince1970: 100)), "kMDItemUserTags": .strings(["Red"]), "kMDItemFSInvisible": .number(0),
            "kMDItemContentTypeTree": .strings(["public.plain-text", "public.text", "public.data", "public.item"]),
        ])
        let item = SpotlightItemFactory.item(from: result)
        #expect(item.url.path == "/Users/alex/AC:DC.txt")
        #expect(item.name == "AC:DC.txt")
        #expect(item.displayName == "AC/DC.txt")
        #expect(item.kind == .file)
        #expect(item.size == 12)
        #expect(item.dateAccessed == Date(timeIntervalSince1970: 100))
        #expect(item.tags.map(\.name) == ["Red"])
        #expect(!item.isHidden)
    }

    @Test func kindsFlagsAndMediaValues() {
        let folder = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/a/b"), attributes: ["kMDItemContentTypeTree": .strings(["public.folder", "public.directory"]), "kMDItemFSSize": .number(5)]))
        #expect(folder.kind == .folder && folder.size == nil)
        let app = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/Applications/X.app"), attributes: ["kMDItemContentType": .string("com.apple.application-bundle"), "kMDItemContentTypeTree": .strings(["com.apple.application-bundle", "com.apple.package", "public.directory"])]))
        #expect(app.kind == .package && app.flags.contains(.package))
        let hidden = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/a/x"), attributes: ["kMDItemFSInvisible": .number(1)]))
        #expect(hidden.isHidden)
        let photo = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/a/p.jpg"), attributes: [
            "kMDItemContentType": .string("public.jpeg"), "kMDItemPixelWidth": .number(800), "kMDItemPixelHeight": .number(600),
            "kMDItemContentCreationDate": .date(Date(timeIntervalSince1970: 50)),
        ]))
        #expect(photo.extra[.dimensions] == .dimensions(width: 800, height: 600))
        #expect(photo.extra[.dateTaken] == .date(Date(timeIntervalSince1970: 50)))
        let referenced = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/a/d.pdf"), attributes: ["kMDItemNumberOfPages": .number(9)]), referencedKeys: [.pages])
        #expect(referenced.extra[.pages] == .integer(9))
        let raw = SpotlightItemFactory.item(from: SpotlightResult(url: URL(fileURLWithPath: "/a/r"), attributes: ["kMDItemCustomThing": .number(3)]))
        #expect(raw.extra[PropertyKey("kMDItemCustomThing")] == .number(3))
        #expect(SpotlightItemFactory.legacyLabel(of: SpotlightResult(url: URL(fileURLWithPath: "/a"), attributes: ["_kMDItemFinderLabel": .number(6)])) == .red)
    }

    @Test func attributesIncludeReferencedProperties() {
        let attributes = SpotlightItemFactory.attributes(for: TestSupport.parse("pages:>3 kMDItemPixelWidth:>10"))
        #expect(attributes.contains("kMDItemNumberOfPages"))
        #expect(attributes.contains("kMDItemPixelWidth"))
        #expect(attributes.contains(NSMetadataItemPathKey))
    }

    @Test func spotlightValueConversion() {
        #expect(SpotlightValue("a" as NSString) == .string("a"))
        #expect(SpotlightValue(["a", "b"] as [String]) == .strings(["a", "b"]))
        #expect(SpotlightValue(NSNumber(value: 3)) == .number(3))
        #expect(SpotlightValue([NSNumber(value: 4)]) == .number(4))
        #expect(SpotlightValue(Date(timeIntervalSince1970: 1)) == .date(Date(timeIntervalSince1970: 1)))
        #expect(SpotlightValue(NSNull()) == nil)
    }
}
