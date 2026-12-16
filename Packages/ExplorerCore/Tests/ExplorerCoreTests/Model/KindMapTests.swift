import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

struct KindMapTests {
    private typealias F = CoreModelFixtures
    typealias Kind = KindMap.Kind

    private func kinds(_ name: String, kind: ItemKind = .file, executable: Bool = false, type: UTType? = nil) -> [Kind] {
        KindMap.kinds(contentType: type ?? UTType(filenameExtension: (name as NSString).pathExtension),
                      fileExtension: (name as NSString).pathExtension, itemKind: kind, isExecutable: executable)
    }

    @Test(arguments: [
        ("meeting.ics", [Kind.calendar, .communication]), ("card.vcf", [.communication, .contact]),
        ("notes.txt", [.document]), ("paper.pdf", [.document]), ("slides.pptx", [.document]), ("sheet.xlsx", [.document]),
        ("letter.docx", [.document]), ("page.html", [.document]), ("readme.md", [.document]), ("book.epub", [.document]),
        ("mail.eml", [.communication, .email]), ("outlook.msg", [.communication, .email]), ("news.rss", [.feed]),
        ("journal.jnt", [.journal]), ("site.webloc", [.link]), ("site.url", [.link]), ("movie.mp4", [.movie, .video]),
        ("clip.mov", [.movie, .video]), ("song.mp3", [.music]), ("photo.jpg", [.picture]), ("list.m3u", [.playlist]),
        ("list.pls", [.playlist]), ("script.sh", [.program]), ("run.scpt", [.program]),
        ("chat.ichat", [.communication, .instantMessage]), ("shortcut.lnk", [.link]), ("mail.emlx", [.communication, .email]), ("show.wtv", [.movie, .recordedTV, .video]),
        ("search.savedSearch", [.savedSearch]), ("blob.xyz123", [.unknown]),
    ])
    func kindTable(name: String, expected: [Kind]) {
        #expect(kinds(name) == expected)
    }

    @Test func itemKindsDecideFoldersProgramsAndLinks() {
        #expect(kinds("Folder", kind: .folder) == [.folder])
        #expect(kinds("Disk", kind: .volume) == [.folder])
        #expect(kinds("Safari.app", kind: .package, type: .applicationBundle) == [.program])
        #expect(kinds("tool", executable: true, type: .unixExecutable) == [.program])
        #expect(kinds("tool", executable: false, type: .unixExecutable) == [.unknown])
        #expect(kinds("Link", kind: .symlink, type: nil) == [.link])
        #expect(kinds("Alias", kind: .alias, type: nil) == [.link])
    }

    @Test func movieAndVideoBothMatchAnMP4() {
        let item = F.file("clip.mp4")
        #expect(KindMap.matches(item, kind: .movie))
        #expect(KindMap.matches(item, kind: .video))
        #expect(!KindMap.matches(item, kind: .music))
    }

    @Test func kindsWithoutAMacEquivalentMatchNothing() {
        for kind in [Kind.game, .note, .task, .webHistory] {
            #expect(kind.hasNoMacEquivalent)
            #expect(!KindMap.matches(F.file("anything.txt"), kind: kind))
            #expect(KindMap.contentTypeIdentifiers(for: kind).isEmpty)
        }
    }

    @Test func primaryKindPriority() {
        #expect(KindMap.primaryKind(of: [.movie, .video]) == .video)
        #expect(KindMap.primaryKind(of: [.communication, .email]) == .email)
        #expect(KindMap.primaryKind(of: [.document, .program]) == .program)
        #expect(KindMap.primaryKind(of: [.feed]) == .feed)
        #expect(KindMap.primaryKind(of: []) == .unknown)
        #expect(KindMap.primaryKind(for: F.folder("F")) == .folder)
        #expect(KindMap.primaryPriority == [.folder, .program, .link, .savedSearch, .picture, .video, .music, .playlist, .email, .contact, .calendar, .document, .unknown])
    }

    @Test(arguments: [
        ("docs", Kind.document), ("text", .document), ("spreadsheets", .document), ("presentations", .document), ("pics", .picture),
        ("im", .instantMessage), ("folders", .folder), ("programs", .program), ("email", .email), ("e-mail", .email),
        ("communications", .communication), ("contacts", .contact), ("meetings", .calendar), ("tasks", .task), ("notes", .note),
        ("videos", .video), ("searchfolder", .savedSearch), ("savedsearch", .savedSearch), ("other", .unknown), ("webhistory", .webHistory),
        ("Recorded TV", .recordedTV), ("PICTURE", .picture), ("instant message", .instantMessage),
    ])
    func aqsValues(value: String, kind: Kind) {
        #expect(KindMap.kind(forAQSValue: value) == .kind(kind))
    }

    @Test func everythingAndLocalizedValues() {
        #expect(KindMap.kind(forAQSValue: "everything") == .everything)
        #expect(KindMap.kind(forAQSValue: "item") == .everything)
        #expect(KindMap.kind(forAQSValue: "nonsense") == nil)
        LocalizationOverride.withLanguage("de") {
            #expect(KindMap.kind(forAQSValue: "Bild") == .kind(.picture))
            #expect(KindMap.kind(forAQSValue: "musik") == .kind(.music))
            #expect(KindMap.kind(forAQSValue: "picture") == .kind(.picture))
            #expect(Kind.picture.label == "Bild")
        }
        #expect(Kind.allCases.count == 23)
    }

    @Test func spotlightTypesAndExtensions() {
        #expect(KindMap.contentTypeIdentifiers(for: .picture) == ["public.image"])
        #expect(KindMap.contentTypeIdentifiers(for: .communication).contains("com.apple.mail.emlx"))
        #expect(KindMap.fileExtensions(for: .recordedTV) == ["wtv", "dvr-ms"])
        #expect(KindMap.fileExtensions(for: .instantMessage) == ["ichat"])
        #expect(Set(KindMap.fileExtensions(for: .communication)).isSuperset(of: ["ichat", "msg", "vcf", "ics"]))
        #expect(KindMap.contentTypeIdentifiers(for: .savedSearch) == ["com.apple.finder.smart-folder"])
    }

    /// Every extension the classifier maps is also in the Spotlight extension list of that kind,
    /// so crawled and indexed searches agree.
    @Test func extensionTableFeedsClassificationAndSpotlight() {
        for (kind, extensions) in KindMap.extensionTable {
            #expect(KindMap.fileExtensions(for: kind) == extensions)
            for ext in extensions {
                let found = KindMap.kinds(contentType: nil, fileExtension: ext, itemKind: .file, isExecutable: false)
                #expect(found.contains(kind), "\(ext) → \(kind)")
            }
        }
    }

    /// Scripts are programs only; the generic Document kind yields to every more specific kind.
    @Test func moreSpecificKindsSuppressDocument() {
        for name in ["script.sh", "run.command", "news.rss", "list.m3u", "card.vcf", "event.ics", "mail.eml", "site.webloc"] {
            #expect(!kinds(name).contains(.document), "\(name)")
        }
        #expect(kinds("script.sh").contains(.program))
        #expect(kinds("paper.pdf", kind: .alias, type: .pdf) == [.link], "an alias of a document is a link")
        #expect(kinds("folder.rss", kind: .folder) == [.folder], "folders are only folders")
    }
}

/// `AQSKeywordTable.Kind` and `KindMap.Kind` are one kind classification (SRCH-051).
struct KindUnificationTests {
    private typealias F = CoreModelFixtures

    @Test func bothNamesAreTheSameType() {
        #expect(AQSKeywordTable.Kind.self == KindMap.Kind.self)
        let kind: AQSKeywordTable.Kind = KindMap.Kind.picture
        #expect(kind.label == kind.localizedTitle)
        #expect(kind.hasMacEquivalent == !kind.hasNoMacEquivalent)
    }

    @Test func oneSetOfLabels() {
        let enumeration = PropertyEnumeration.enumeration(.kind)
        #expect(enumeration.values.map(\.id) == KindMap.Kind.allCases.map(\.rawValue))
        #expect(enumeration.values.map(\.labelKey) == KindMap.Kind.allCases.map(\.labelKey))
        for kind in KindMap.Kind.allCases { #expect(kind.labelKey == "kind.\(kind.rawValue)") }
        LocalizationOverride.withLanguage("de") {
            #expect(KindMap.Kind.instantMessage.label == "Sofortnachricht")
            #expect(enumeration.label(for: "instantMessage") == "Sofortnachricht")
        }
    }

    @Test(arguments: ["a.sh", "b.scpt", "c.ichat", "d.pdf", "e.mp4", "f.m3u", "g.webloc", "h.lnk", "i.eml", "j.vcf", "k.txt", "l.savedSearch", "m.xyz"])
    func aqsAndGroupingClassifyAlike(name: String) {
        let item = F.file(name)
        #expect(AQSKeywordTable.Kind.kinds(of: item) == Set(KindMap.kinds(for: item)))
        #expect(item.propertyValue(for: .kind) == .strings(KindMap.kinds(for: item).map(\.rawValue)))
    }

    @Test func aqsValueResolutionUsesTheKeywordTable() {
        for kind in KindMap.Kind.allCases {
            #expect(KindMap.kind(forAQSValue: kind.keywordValue(language: .english), language: .english) == .kind(kind))
            #expect(KindMap.kind(forAQSValue: kind.keywordValue(language: .german), language: .german) == .kind(kind))
        }
        #expect(KindMap.kind(forAQSValue: "alles", language: .german) == .everything)
        #expect(KindMap.kind(forAQSValue: "alles", language: .english) == nil)
        #expect(KindMap.kind(forAQSValue: "  ", language: .english) == nil)
    }
}
