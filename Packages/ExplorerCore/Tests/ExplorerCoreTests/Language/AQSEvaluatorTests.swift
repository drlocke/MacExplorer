import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

/// Evaluator semantics on fixture items (SRCH-034 … SRCH-063, NAV-G006).
@Suite("AQS evaluator")
struct AQSEvaluatorTests {
    typealias F = LanguageFixtures

    static let english = F.parser()
    static let german = F.parser(language: .german, locale: "de_DE")

    func matches(_ query: String, in items: [FileItem], options: AQSEvaluator.Options = .init(), parser: AQSParser = english,
                 contentMatcher: AQSEvaluator.ContentMatcher? = nil) -> [String] {
        let evaluator = AQSEvaluator(query: parser.parse(query), options: options, contentMatcher: contentMatcher)
        return items.filter { evaluator.matches($0) }.map(\.name).sorted()
    }

    static func named(_ names: [String]) -> [FileItem] {
        names.map { F.item("/Fixture/" + $0) }
    }

    // MARK: Plain terms (SRCH-034, SRCH-035)

    static let reportNames = named(["report.docx", "Monthly report.docx", "myreport.docx", "MeetingNotesApril.txt", "notes.txt"])

    @Test func anywhereMatching() {
        #expect(matches("rep", in: Self.reportNames) == ["Monthly report.docx", "myreport.docx", "report.docx"])
        #expect(matches("april", in: Self.reportNames) == ["MeetingNotesApril.txt"])
    }

    @Test func wordStartMatching() {
        let options = AQSEvaluator.Options(nameMatching: .wordStart)
        #expect(matches("rep", in: Self.reportNames, options: options) == ["Monthly report.docx", "report.docx"])
        #expect(matches("april", in: Self.reportNames, options: options) == ["MeetingNotesApril.txt"])
        #expect(matches("notes", in: Self.reportNames, options: options) == ["MeetingNotesApril.txt", "notes.txt"])
        #expect(matches("docx", in: Self.reportNames, options: options) == ["Monthly report.docx", "myreport.docx", "report.docx"])
    }

    @Test func wordBoundaries() {
        let items = Self.named(["img_2024.jpg", "IMG2024.jpg", "photo-2024.png", "x2024y.txt", "MyVacationPhotos.zip"])
        let options = AQSEvaluator.Options(nameMatching: .wordStart)
        #expect(matches("2024", in: items, options: options) == ["IMG2024.jpg", "img_2024.jpg", "photo-2024.png", "x2024y.txt"])
        #expect(matches("photos", in: items, options: options) == ["MyVacationPhotos.zip"])
        #expect(matches("vacation", in: items, options: options) == ["MyVacationPhotos.zip"])
        #expect(matches("acation", in: items, options: options) == [])
    }

    @Test func diacriticsAndNormalization() {
        let items = [F.item("/Fixture/Re\u{0301}sume\u{0301}.pdf"), F.item("/Fixture/resume.txt"), F.item("/Fixture/Straße.txt")]
        #expect(matches("resume", in: items) == ["Re\u{0301}sume\u{0301}.pdf", "resume.txt"])
        #expect(matches("résumé", in: items) == ["Re\u{0301}sume\u{0301}.pdf", "resume.txt"])
        let distinguishing = AQSEvaluator.Options(distinguishesDiacritics: true)
        #expect(matches("resume", in: items, options: distinguishing) == ["resume.txt"])
        #expect(matches("résumé", in: items, options: distinguishing) == ["Re\u{0301}sume\u{0301}.pdf"])
        #expect(matches("RESUME", in: items) == ["Re\u{0301}sume\u{0301}.pdf", "resume.txt"])
        #expect(matches("ｒｅｓｕｍｅ", in: items) == ["Re\u{0301}sume\u{0301}.pdf", "resume.txt"])
    }

    @Test func termsMatchTextPropertiesButContentsOnlyWhenSearched() {
        let tagged = F.item("/Fixture/a.txt", tags: ["Budget"])
        let titled = F.item("/Fixture/b.pdf", extra: [.title: .string("Budget review")])
        let authored = F.item("/Fixture/c.pdf", extra: [.authors: .strings(["Budget Office"])])
        let typed = F.item("/Fixture/d.bin", typeDescription: "Budget sheet")
        let contents = F.item("/Fixture/e.txt")
        let plain = F.item("/Fixture/f.txt")
        let items = [tagged, titled, authored, typed, contents, plain]
        let matcher: AQSEvaluator.ContentMatcher = { item, query in item.name == "e.txt" && query.text == "budget" }
        #expect(matches("budget", in: items, contentMatcher: matcher) == ["a.txt", "b.pdf", "c.pdf", "d.bin"])
        let indexed = AQSEvaluator.Options(matchesContentsForTerms: true)
        #expect(matches("budget", in: items, options: indexed, contentMatcher: matcher) == ["a.txt", "b.pdf", "c.pdf", "d.bin", "e.txt"])
        let evaluation = AQSEvaluator(query: Self.english.parse("budget"), options: indexed, contentMatcher: matcher)
        #expect(evaluation.evaluate(tagged).matchedIn == [.tags])
        #expect(evaluation.evaluate(titled).matchedIn == [.property])
        #expect(evaluation.evaluate(contents).matchedIn == [.contents])
        #expect(evaluation.evaluate(F.item("/Fixture/budget.txt")).matchedIn == [.name])
    }

    @Test func multipleTermsAreConjunctive() {
        let budget = F.item("/Fixture/Budget.xlsx", extra: [.title: .string("2024 plan")])
        let onlyBudget = F.item("/Fixture/Budget old.xlsx", extra: [.title: .string("2019 plan")])
        let only2024 = F.item("/Fixture/2024 notes.txt")
        let items = [budget, onlyBudget, only2024]
        #expect(matches("budget 2024", in: items) == ["Budget.xlsx"])
        #expect(matches("2024 budget", in: items) == ["Budget.xlsx"])
        #expect(matches("budget OR 2024", in: items) == ["2024 notes.txt", "Budget old.xlsx", "Budget.xlsx"])
    }

    // MARK: Wildcards (SRCH-036)

    static let wildcardNames = named(["a.pdf", "b.PDF", "c.pdf.txt", "report01.docx", "report1.docx", "myreport01.docx", "apple.txt", "Avocado.txt", "banana.txt", "IMG_2024_01.jpg", "IMG_2023.jpg"])

    @Test func wildcards() {
        #expect(matches("*.pdf", in: Self.wildcardNames) == ["a.pdf", "b.PDF"])
        #expect(matches("report??.docx", in: Self.wildcardNames) == ["report01.docx"])
        #expect(matches("a*", in: Self.wildcardNames) == ["a.pdf", "apple.txt", "Avocado.txt"].sorted())
        #expect(matches("IMG_*2024*", in: Self.wildcardNames) == ["IMG_2024_01.jpg"])
        #expect(matches("*", in: Self.wildcardNames).count == Self.wildcardNames.count)
        #expect(matches("?.pdf", in: Self.wildcardNames) == ["a.pdf", "b.PDF"])
        #expect(matches("\"*.pdf\"", in: Self.wildcardNames) == [])
    }

    @Test func globLongestLiteral() {
        #expect(AQSEvaluator.Text.Glob(pattern: "report??.docx").longestLiteral == "report")
        #expect(AQSEvaluator.Text.Glob(pattern: "img_*2024*").longestLiteral == "img_")
        #expect(AQSEvaluator.Text.Glob(pattern: "**a").elements.count == 2)
    }

    // MARK: Phrases (SRCH-037)

    @Test func phrases() {
        let items = Self.named(["2024 annual report.pdf", "report annual.pdf", "annual-report.txt", "kind:document.txt", "document kind.txt"])
        #expect(matches("\"annual report\"", in: items) == ["2024 annual report.pdf"])
        #expect(matches("annual report", in: items) == ["2024 annual report.pdf", "annual-report.txt", "report annual.pdf"])
        #expect(matches("name:\"annual report\"", in: items) == ["2024 annual report.pdf"])
        #expect(matches("\"kind:document\"", in: items) == ["kind:document.txt"])
    }

    // MARK: Fuzzy names (SRCH-038)

    @Test func fuzzyNames() {
        let items = Self.named(["report.docx", "notes.txt", "rpeort2.txt"])
        let fuzzy = AQSEvaluator.Options(fuzzyNames: true)
        #expect(matches("reprot", in: items, options: fuzzy) == ["report.docx"])
        #expect(matches("reprot", in: items) == [])
        #expect(matches("rpeo", in: Self.named(["repo.txt"]), options: fuzzy) == [])
        let evaluator = AQSEvaluator(query: Self.english.parse("reprot"), options: fuzzy)
        #expect(evaluator.evaluate(items[0]).isFuzzy)
        let exact = AQSEvaluator(query: Self.english.parse("report"), options: fuzzy)
        #expect(!exact.evaluate(items[0]).isFuzzy)
        #expect(AQSEvaluator.Text.isWithinOneEdit("report", "reprot"))
        #expect(AQSEvaluator.Text.isWithinOneEdit("report", "reportt"))
        #expect(AQSEvaluator.Text.isWithinOneEdit("report", "repor"))
        #expect(AQSEvaluator.Text.isWithinOneEdit("report", "repxrt"))
        #expect(!AQSEvaluator.Text.isWithinOneEdit("report", "rpoert"))
        #expect(!AQSEvaluator.Text.isWithinOneEdit("report", "rep"))
    }

    // MARK: Property restrictions (SRCH-041)

    static let authorItems: [FileItem] = [
        F.item("/Fixture/A.pages", extra: [.authors: .strings(["John Smith"])]),
        F.item("/Fixture/B.pages", extra: [.authors: .strings(["Joanne Miller"])]),
        F.item("/Fixture/C.pages", extra: [.authors: .strings(["Mary Smith"])]),
        F.item("/Fixture/D.pages", extra: [.authors: .strings(["Mary Smith", "Joanne Lee"])]),
        F.item("/Fixture/E.pages"),
    ]

    @Test func authorRestrictions() {
        #expect(matches("author:jo", in: Self.authorItems) == ["A.pages", "B.pages", "D.pages"])
        #expect(matches("author:(john OR joanne)", in: Self.authorItems) == ["A.pages", "B.pages", "D.pages"])
        #expect(matches("author:smith", in: Self.authorItems) == ["A.pages", "C.pages", "D.pages"])
        #expect(matches("author:mith", in: Self.authorItems) == [])
        #expect(matches("author:=\"Mary Smith\"", in: Self.authorItems) == ["C.pages", "D.pages"])
        #expect(matches("author:<>\"Mary Smith\"", in: Self.authorItems) == ["A.pages", "B.pages"])
        #expect(matches("-author:mary", in: Self.authorItems) == ["A.pages", "B.pages", "E.pages"])
        #expect(matches("author:[]", in: Self.authorItems) == ["E.pages"])
        #expect(matches("author:-[]", in: Self.authorItems) == ["A.pages", "B.pages", "C.pages", "D.pages"])
    }

    static let tagItems: [FileItem] = [
        F.item("/Fixture/E.txt", tags: ["Red", "Blue"]),
        F.item("/Fixture/F.txt", tags: ["Red"]),
        F.item("/Fixture/G.txt", tags: ["Blue"]),
        F.item("/Fixture/H.txt", tags: ["Green"]),
        F.item("/Fixture/work.txt", tags: ["Work"]),
        F.item("/Fixture/workshop.txt", tags: ["Workshop"]),
        F.item("/Fixture/flow.jpg", extra: [.keywords: .strings(["Workflow"])]),
        F.item("/Fixture/untagged.txt"),
    ]

    @Test func tagRestrictions() {
        #expect(matches("tags:(red blue)", in: Self.tagItems) == ["E.txt"])
        #expect(matches("tags:red", in: Self.tagItems) == ["E.txt", "F.txt"])
        #expect(matches("tags:(red OR green)", in: Self.tagItems) == ["E.txt", "F.txt", "H.txt"])
        #expect(matches("tags:work", in: Self.tagItems) == ["flow.jpg", "work.txt", "workshop.txt"])
        #expect(matches("tag:work", in: Self.tagItems) == ["flow.jpg", "work.txt", "workshop.txt"])
        #expect(matches("keywords:work", in: Self.tagItems) == ["flow.jpg", "work.txt", "workshop.txt"])
        #expect(matches("tags:=Work", in: Self.tagItems) == ["work.txt"])
        #expect(matches("tags:[]", in: Self.tagItems) == ["untagged.txt"])
        #expect(matches("System.Keywords:=[]", in: Self.tagItems) == ["untagged.txt"])
        #expect(matches("tags:<>red", in: Self.tagItems) == ["G.txt", "H.txt", "flow.jpg", "work.txt", "workshop.txt"])
    }

    @Test func unknownPropertiesAreText() {
        let items = Self.named(["foo:bar.txt", "foo.txt", "bar.txt"])
        #expect(matches("foo:bar", in: items) == ["foo:bar.txt"])
    }

    // MARK: Comparisons and ranges (SRCH-042)

    static let sizeItems: [FileItem] = [0, 1, 500, 501, 5_119, 5_120, 7_000, 10_240, 10_241].map { size in
        F.item("/Fixture/size-\(size).bin", size: Int64(size))
    } + [F.item("/Fixture/Folder", kind: .folder)]

    @Test func sizeComparisons() {
        #expect(matches("size:>500", in: Self.sizeItems) == ["size-10240.bin", "size-10241.bin", "size-501.bin", "size-5119.bin", "size-5120.bin", "size-7000.bin"])
        #expect(matches("size:5kb..10kb", in: Self.sizeItems) == ["size-10240.bin", "size-5120.bin", "size-7000.bin"])
        #expect(matches("size:0", in: Self.sizeItems) == ["size-0.bin"])
        #expect(matches("size:<=1", in: Self.sizeItems) == ["size-0.bin", "size-1.bin"])
        #expect(matches("size:<1", in: Self.sizeItems) == ["size-0.bin"])
        #expect(matches("size:>=10240", in: Self.sizeItems) == ["size-10240.bin", "size-10241.bin"])
        #expect(matches("size:<>0", in: Self.sizeItems).count == 8)
        #expect(!matches("size:>=0", in: Self.sizeItems).contains("Folder"))
        #expect(!matches("size:[]", in: Self.sizeItems).isEmpty)
    }

    @Test func yearRange() {
        let items = [1979, 1980, 1981, 1989, 1990, 1995].map { F.item("/Fixture/\($0).mp3", extra: [.year: .integer(Int64($0))]) }
        #expect(matches("year:>1980 <1990", in: items) == ["1981.mp3", "1989.mp3"])
        #expect(matches("year:1980..1990", in: items) == ["1980.mp3", "1981.mp3", "1989.mp3", "1990.mp3"])
        #expect(matches("year:>2000", in: items) == [])
    }

    @Test func dateRangeIncludesTheWholeLastDay() {
        let calendar = F.germanCalendar
        let items = [
            F.item("/Fixture/before.txt", modified: F.date(2023, 12, 31, 23, 59, calendar: calendar)),
            F.item("/Fixture/first.txt", modified: F.date(2024, 1, 1, 0, 0, calendar: calendar)),
            F.item("/Fixture/last.txt", modified: F.date(2024, 1, 31, 23, 59, calendar: calendar)),
            F.item("/Fixture/after.txt", modified: F.date(2024, 2, 1, 0, 0, calendar: calendar)),
            F.item("/Fixture/undated.txt"),
        ]
        #expect(matches("datemodified:1/1/2024..1/31/2024", in: items) == ["first.txt", "last.txt"])
        #expect(matches("datemodified:>1/31/2024", in: items) == ["after.txt"])
        #expect(matches("datemodified:>=1/31/2024", in: items) == ["after.txt", "last.txt"])
        #expect(matches("datemodified:<1/1/2024", in: items) == ["before.txt"])
        #expect(matches("datemodified:<=1/1/2024", in: items) == ["before.txt", "first.txt"])
        #expect(matches("datemodified:<>1/1/2024", in: items) == ["after.txt", "before.txt", "last.txt"])
        #expect(matches("datemodified:[]", in: items) == ["undated.txt"])
    }

    static let kindItems: [FileItem] = [
        F.item("/Fixture/photo.jpg"), F.item("/Fixture/clip.mp4"), F.item("/Fixture/song.mp3"),
        F.item("/Fixture/list.m3u"), F.item("/Fixture/doc.pdf"), F.item("/Fixture/notes.txt"),
        F.item("/Fixture/Folder", kind: .folder), F.item("/Fixture/App.app", kind: .package, type: .applicationBundle),
        F.item("/Fixture/mail.emlx"), F.item("/Fixture/card.vcf"), F.item("/Fixture/event.ics"),
        F.item("/Fixture/link.webloc"), F.item("/Fixture/feed.rss"), F.item("/Fixture/blob.bin"),
        F.item("/Fixture/script.sh"), F.item("/Fixture/Smart.savedSearch"),
    ]

    @Test func kindRestrictions() {
        #expect(matches("kind:picture", in: Self.kindItems) == ["photo.jpg"])
        #expect(matches("kind:video", in: Self.kindItems) == ["clip.mp4"])
        #expect(matches("kind:movie", in: Self.kindItems) == ["clip.mp4"])
        #expect(matches("kind:music", in: Self.kindItems) == ["song.mp3"])
        #expect(matches("kind:playlist", in: Self.kindItems) == ["list.m3u"])
        #expect(matches("kind:folder", in: Self.kindItems) == ["Folder"])
        #expect(matches("kind:program", in: Self.kindItems) == ["App.app", "script.sh"])
        #expect(matches("kind:email", in: Self.kindItems) == ["mail.emlx"])
        #expect(matches("kind:contact", in: Self.kindItems) == ["card.vcf"])
        #expect(matches("kind:calendar", in: Self.kindItems) == ["event.ics"])
        #expect(matches("kind:communication", in: Self.kindItems) == ["card.vcf", "event.ics", "mail.emlx"])
        #expect(matches("kind:link", in: Self.kindItems) == ["link.webloc"])
        #expect(matches("kind:feed", in: Self.kindItems) == ["feed.rss"])
        #expect(matches("kind:savedsearch", in: Self.kindItems) == ["Smart.savedSearch"])
        #expect(matches("kind:unknown", in: Self.kindItems) == ["blob.bin"])
        #expect(matches("kind:document", in: Self.kindItems).contains("doc.pdf"))
        #expect(matches("kind:document", in: Self.kindItems).contains("notes.txt"))
        for kind in ["game", "note", "task", "webhistory"] {
            #expect(matches("kind:\(kind)", in: Self.kindItems) == [], "\(kind)")
        }
        #expect(matches("kind:everything", in: Self.kindItems).count == Self.kindItems.count)
    }

    @Test func kindNegationForms() {
        let notPicture = matches("kind:<>picture", in: Self.kindItems)
        #expect(!notPicture.contains("photo.jpg"))
        #expect(matches("kind:≠picture", in: Self.kindItems) == notPicture)
        #expect(matches("kind:-picture", in: Self.kindItems) == notPicture)
        #expect(matches("kind:- -picture", in: Self.kindItems) == notPicture)
        #expect(matches("kind:- -picture", in: Self.kindItems) != matches("kind:picture", in: Self.kindItems))
        #expect(matches("-kind:folder", in: Self.kindItems).count == Self.kindItems.count - 1)
        #expect(matches("kind:<>movie", in: Self.kindItems).contains("clip.mp4") == false)
    }

    // MARK: String operators (SRCH-043)

    @Test func stringOperators() {
        let items = [
            F.item("/Fixture/Invoice 2024.pdf"), F.item("/Fixture/Old Invoice.pdf"), F.item("/Fixture/draft.txt"),
            F.item("/Fixture/Microsoft Word.app", kind: .package), F.item("/Fixture/Micro soft Word.app", kind: .package),
            F.item("/Fixture/rules.txt", extra: [.subject: .string("ground rules")]),
            F.item("/Fixture/sanjay.docx", extra: [.authors: .strings(["Sanjay Jacobs"])]),
            F.item("/Fixture/sanjay2.docx", extra: [.authors: .strings(["Jacobs Sanjay"])]),
            F.item("/Fixture/sanjay3.docx", extra: [.authors: .strings(["Dr. Sanjay Jacobs Jr."])]),
        ]
        #expect(matches("name:~<\"Inv\"", in: items) == ["Invoice 2024.pdf"])
        #expect(matches("name:~>\"2024.pdf\"", in: items) == ["Invoice 2024.pdf"])
        #expect(matches("subject:~=round", in: items) == ["rules.txt"])
        #expect(matches("subject:~~round", in: items) == ["rules.txt"])
        #expect(matches("subject:round", in: items) == [])
        #expect(matches("name:~!draft", in: items).contains("draft.txt") == false)
        #expect(matches("name:~!draft", in: items).count == items.count - 1)
        #expect(matches("name:~\"Mic?osoft W*d\"", in: items) == [])
        #expect(matches("name:~\"Mic?osoft W*d*\"", in: items) == ["Microsoft Word.app"])
        #expect(matches("author:$=\"Sanjay Jacobs\"", in: items) == ["sanjay.docx", "sanjay3.docx"])
        #expect(matches("author:$<\"Sanjay Ja\"", in: items) == ["sanjay.docx", "sanjay3.docx"])
    }

    @Test func dosPatternOnWholeDisplayName() {
        let items = [F.item("/Fixture/Microsoft Word", kind: .folder), F.item("/Fixture/Microsoft Wordpad", kind: .folder)]
        #expect(matches("name:~\"Mic?osoft W*d\"", in: items) == ["Microsoft Word", "Microsoft Wordpad"])
    }

    // MARK: Empty values (SRCH-044)

    @Test func emptyValues() {
        let items = [
            F.item("/Fixture/taken.jpg", extra: [.dateTaken: .date(F.wednesday)]),
            F.item("/Fixture/untaken.jpg"),
            F.item("/Fixture/empty-string.jpg", extra: [.dateTaken: .none]),
        ]
        #expect(matches("datetaken:-[]", in: items) == ["taken.jpg"])
        #expect(matches("datetaken:[]", in: items) == ["empty-string.jpg", "untaken.jpg"])
        #expect(matches("System.Photo.DateTaken:-[]", in: items) == ["taken.jpg"])
    }

    // MARK: Negation (SRCH-045)

    @Test func negation() {
        let items = Self.named(["report draft.docx", "report final.docx", "draft.txt"]) + [F.item("/Fixture/report folder", kind: .folder)]
        #expect(matches("report NOT draft", in: items) == ["report final.docx", "report folder"])
        #expect(matches("report -draft", in: items) == ["report final.docx", "report folder"])
        #expect(matches("-kind:folder report", in: items) == ["report draft.docx", "report final.docx"])
        #expect(matches("e-mail", in: Self.named(["e-mail.txt", "email.txt", "mail.txt"])) == ["e-mail.txt"])
        #expect(matches("2024-05", in: Self.named(["2024-05 report.txt", "2024 05.txt"])) == ["2024-05 report.txt"])
    }

    // MARK: Canonical and raw names (SRCH-046)

    @Test func canonicalAndRawNames() {
        let items = [
            F.item("/Fixture/big.txt", size: 2_048), F.item("/Fixture/small.txt", size: 100),
            F.item("/Fixture/wide.jpg", extra: [PropertyKey("kMDItemPixelWidth"): .integer(6000)]),
            F.item("/Fixture/narrow.jpg", extra: [PropertyKey("kMDItemPixelWidth"): .integer(1000)]),
        ]
        #expect(matches("System.Size:>1kb", in: items) == ["big.txt"])
        #expect(matches("System.Size:>1kb", in: items, parser: Self.german) == ["big.txt"])
        #expect(matches("System.FileExtension:=\".txt\"", in: items) == ["big.txt", "small.txt"])
        #expect(matches("kMDItemPixelWidth:>4000", in: items) == ["wide.jpg"])
        #expect(matches("System.Volume.BitLockerProtection:true", in: items) == [])
        #expect(matches("-System.Volume.BitLockerProtection:true", in: items).count == items.count)
        let dated = [F.item("/Fixture/today.txt", modified: F.wednesday), F.item("/Fixture/old.txt", modified: F.date(2020, 1, 1))]
        #expect(matches("System.ItemDate:System.StructuredQueryType.DateTime#Today", in: dated) == ["today.txt"])
        #expect(matches("System.ItemDate:System.StructuredQueryType.DateTime#Today", in: dated, parser: Self.german) == ["today.txt"])
    }

    // MARK: Localized keywords (SRCH-047)

    @Test func germanKeywords() {
        let items = [
            F.item("/Fixture/huge.iso", size: 200_000_000),
            F.item("/Fixture/bild.jpg", modified: F.wednesday),
            F.item("/Fixture/old.txt", modified: F.date(2020, 1, 1)),
        ]
        #expect(matches("größe:groß", in: items, parser: Self.german) == ["huge.iso"])
        #expect(matches("groesse:gross", in: items, parser: Self.german) == ["huge.iso"])
        #expect(matches("art:=bild", in: items, parser: Self.german) == ["bild.jpg"])
        #expect(matches("änderungsdatum:heute", in: items, parser: Self.german) == ["bild.jpg"])
        #expect(matches("size:large", in: items, parser: Self.german) == ["huge.iso"])
        #expect(matches("kind:picture", in: items, parser: Self.german) == ["bild.jpg"])
        #expect(matches("größe:groß", in: items) == [])
        #expect(matches("art:=bild", in: items) == [])
    }

    // MARK: Store (SRCH-048)

    @Test func store() {
        let items = [F.item("/Fixture/message.emlx"), F.item("/Fixture/doc.txt"), F.item("/Fixture/Folder", kind: .folder)]
        #expect(matches("store:files", in: items) == ["Folder", "doc.txt"])
        #expect(matches("store:desktop", in: items) == ["Folder", "doc.txt"])
        #expect(matches("store:mail", in: items) == ["message.emlx"])
        #expect(matches("store:outlook", in: items) == ["message.emlx"])
        #expect(matches("store:mapi", in: items) == ["message.emlx"])
        #expect(matches("store:csc", in: items) == [])
        #expect(matches("store:oe", in: items) == [])
        #expect(matches("System.Search.Store:file", in: items) == matches("store:files", in: items))
    }

    // MARK: Names and extensions (SRCH-049, SRCH-050)

    @Test func nameAndFileName() {
        let items = [F.item("/Fixture/report.pdf"), F.item("/Fixture/report.txt"), F.item("/Fixture/my annual report.doc")]
        let hidden = AQSEvaluator.Options(showsFileNameExtensions: false)
        #expect(matches("name:report.pdf", in: items, options: hidden) == [])
        #expect(matches("filename:report.pdf", in: items, options: hidden) == ["report.pdf"])
        #expect(matches("name:report.pdf", in: items) == ["report.pdf"])
        #expect(matches("filename:report.pdf", in: items) == ["report.pdf"])
        #expect(matches("name:\"annual report\"", in: items) == ["my annual report.doc"])
        #expect(matches("name:report", in: items, options: hidden) == ["my annual report.doc", "report.pdf", "report.txt"])
    }

    @Test func extensionsAndTypes() {
        let items = [
            F.item("/Fixture/a.pdf", typeDescription: "PDF document"), F.item("/Fixture/b.PDF", typeDescription: "PDF document"),
            F.item("/Fixture/c.docx", typeDescription: "Word document"), F.item("/Fixture/d.pdfx"), F.item("/Fixture/e"),
        ]
        let expected = ["a.pdf", "b.PDF"]
        #expect(matches("ext:pdf", in: items) == expected)
        #expect(matches("ext:.PDF", in: items) == expected)
        #expect(matches("fileext:pdf", in: items) == expected)
        #expect(matches("ext:(pdf OR docx)", in: items) == ["a.pdf", "b.PDF", "c.docx"])
        #expect(matches("type:\"PDF document\"", in: items) == expected)
        #expect(matches("type:com.adobe.pdf", in: items) == expected)
        #expect(matches("type:pdf", in: items) == expected)
        #expect(matches("uti:com.adobe.pdf", in: items) == expected)
        #expect(matches("uti:public.data", in: items).contains("a.pdf"))
        let german = [F.item("/Fixture/a.pdf", typeDescription: "PDF-Dokument"), F.item("/Fixture/c.docx", typeDescription: "Word-Dokument")]
        #expect(matches("typ:\"PDF-Dokument\"", in: german, parser: Self.german) == ["a.pdf"])
    }

    // MARK: Sizes (SRCH-052)

    static let boundaries: [(Int64, AQSKeywordTable.SizeBucket)] = [
        (0, .empty), (1, .tiny), (16_382, .tiny), (16_383, .small), (1_048_576, .small), (1_048_577, .medium),
        (134_217_728, .medium), (134_217_729, .large), (1_073_741_824, .large), (1_073_741_825, .huge),
        (4_294_967_296, .huge), (4_294_967_297, .gigantic),
    ]

    @Test(arguments: boundaries)
    func sizeBucketBoundaries(_ size: Int64, _ bucket: AQSKeywordTable.SizeBucket) {
        let item = F.item("/Fixture/file.bin", size: size)
        for candidate in AQSKeywordTable.SizeBucket.allCases {
            let found = !matches("size:\(candidate.rawValue)", in: [item]).isEmpty
            #expect(found == (candidate == bucket), "\(size) in \(candidate)")
        }
        #expect(AQSKeywordTable.SizeBucket.bucket(for: size) == bucket)
    }

    @Test func sizeUnitsAndSeparators() {
        let items = [F.item("/Fixture/ten.bin", size: 10_485_760), F.item("/Fixture/more.bin", size: 10_485_761), F.item("/Fixture/onefive.bin", size: 1_572_864)]
        #expect(matches("size:>10MB", in: items) == matches("size:>10485760", in: items))
        #expect(matches("size:>10MB", in: items) == ["more.bin"])
        #expect(matches("size:1.5MB", in: items) == ["onefive.bin"])
        #expect(matches("size:1.5MB", in: items, parser: Self.german) == ["onefive.bin"])
        #expect(matches("size:1,5MB", in: items, parser: Self.german) == ["onefive.bin"])
        #expect(matches("size:1,5MB", in: items) == [])
        #expect(matches("größe:sehrklein", in: [F.item("/Fixture/t.bin", size: 10)], parser: Self.german) == ["t.bin"])
        #expect(matches("größe:riesig", in: [F.item("/Fixture/g.bin", size: 5_000_000_000)], parser: Self.german) == ["g.bin"])
    }

    @Test func foldersNeverMatchSize() {
        let folder = F.item("/Fixture/Folder", kind: .folder)
        var sized = folder
        sized.size = 0
        #expect(matches("size:empty", in: [sized]) == [])
        #expect(matches("size:<1", in: [sized]) == [])
        #expect(matches("size:empty", in: [sized], options: .init(calculatesFolderSizes: true)) == ["Folder"])
    }

    // MARK: Dates (SRCH-053, SRCH-054)

    @Test func dateProperties() {
        let today = F.wednesday
        let old = F.date(2020, 1, 1)
        let items = [
            F.item("/Fixture/modified.txt", modified: today, created: old, accessed: old, added: old),
            F.item("/Fixture/created.txt", modified: old, created: today, accessed: old, added: old),
            F.item("/Fixture/accessed.txt", modified: old, created: old, accessed: today, added: old),
            F.item("/Fixture/added.txt", modified: old, created: old, accessed: old, added: today),
            F.item("/Fixture/taken.jpg", modified: old, created: old, extra: [.dateTaken: .date(today)]),
            F.item("/Fixture/video.mp4", modified: old, created: old, extra: [.mediaCreated: .date(today)]),
            F.item("/Fixture/untaken.jpg", modified: old, created: today),
        ]
        #expect(matches("datemodified:today", in: items) == ["modified.txt"])
        #expect(matches("datecreated:today", in: items) == ["created.txt", "untaken.jpg"])
        #expect(matches("dateaccessed:today", in: items) == ["accessed.txt"])
        #expect(matches("dateadded:today", in: items) == ["added.txt"])
        #expect(matches("datetaken:today", in: items) == ["taken.jpg"])
        #expect(matches("date:today", in: items) == ["modified.txt", "taken.jpg", "untaken.jpg", "video.mp4"])
        #expect(matches("due:today", in: items) == [])
        #expect(matches("birthday:today", in: items) == [])
        #expect(matches("anniversary:today", in: items) == [])
    }

    @Test func relativeDatesWithoutQuotes() {
        let items = [F.item("/Fixture/monday.txt", modified: F.date(2026, 9, 21, 12)), F.item("/Fixture/sunday.txt", modified: F.date(2026, 9, 20, 12))]
        #expect(matches("datemodified:this week", in: items) == ["monday.txt"])
        #expect(matches("änderungsdatum:diese woche", in: items, parser: Self.german) == ["monday.txt"])
        #expect(matches("datemodified:\"earlier this week\"", in: items) == ["monday.txt"])
        #expect(matches("datemodified:last week", in: items) == ["sunday.txt"])
    }

    // MARK: Tags, ratings, media, mail (SRCH-057, SRCH-058, SRCH-061, SRCH-062)

    @Test func ratings() {
        let items = [
            F.item("/Fixture/four.jpg", extra: [.rating: .rating(4)]), F.item("/Fixture/five.jpg", extra: [.rating: .rating(5)]),
            F.item("/Fixture/three.jpg", extra: [.rating: .rating(3)]), F.item("/Fixture/zero.jpg", extra: [.rating: .rating(0)]),
            F.item("/Fixture/none.jpg"),
        ]
        #expect(matches("rating:>=4 stars", in: items) == ["five.jpg", "four.jpg"])
        #expect(matches("rating:4", in: items) == ["four.jpg"])
        #expect(matches("rating:4 stars", in: items) == ["four.jpg"])
        #expect(matches("bewertung:4 sterne", in: items, parser: Self.german) == ["four.jpg"])
        #expect(matches("rating:75", in: items) == ["four.jpg"])
        #expect(matches("rating:unrated", in: items) == ["none.jpg", "zero.jpg"])
        #expect(matches("bewertung:nicht bewertet", in: items, parser: Self.german) == ["none.jpg", "zero.jpg"])
    }

    @Test func mediaProperties() {
        let items = [
            F.item("/Fixture/song.mp3", extra: [.album: .string("Abbey Road"), .genre: .strings(["Rock"]), .year: .integer(1969), .duration: .duration(120)]),
            F.item("/Fixture/modern.m4a", extra: [.album: .string("Future"), .genre: .strings(["Pop"]), .year: .integer(2010), .duration: .duration(240)]),
            F.item("/Fixture/long.m4a", extra: [.year: .integer(2020), .duration: .duration(4000)]),
        ]
        #expect(matches("album:abbey", in: items) == ["song.mp3"])
        #expect(matches("genre:pop", in: items) == ["modern.m4a"])
        #expect(matches("year:>2000", in: items) == ["long.m4a", "modern.m4a"])
        #expect(matches("length:short", in: items) == ["modern.m4a", "song.mp3"])
        #expect(matches("length:>3:00", in: items) == ["long.m4a", "modern.m4a"])
        #expect(matches("length:very long", in: items) == ["long.m4a"])
    }

    @Test func pictureProperties() {
        let items = [
            F.item("/Fixture/hd.jpg", extra: [.dimensions: .dimensions(width: 1920, height: 1080), .cameraMaker: .string("Canon"), .isoSpeed: .integer(1600)]),
            F.item("/Fixture/tall.jpg", extra: [.width: .integer(1080), .height: .integer(1920), .cameraMaker: .string("Nikon"), .isoSpeed: .integer(200)]),
            F.item("/Fixture/wide.jpg", extra: [.dimensions: .dimensions(width: 6000, height: 4000), .flashMode: .bool(true)]),
        ]
        #expect(matches("dimensions:1920x1080", in: items) == ["hd.jpg"])
        #expect(matches("width:>4000", in: items) == ["wide.jpg"])
        #expect(matches("height:>1900", in: items) == ["tall.jpg", "wide.jpg"])
        #expect(matches("orientation:portrait", in: items) == ["tall.jpg"])
        #expect(matches("orientation:landscape", in: items) == ["hd.jpg", "wide.jpg"])
        #expect(matches("ausrichtung:hochformat", in: items, parser: Self.german) == ["tall.jpg"])
        #expect(matches("cameramake:canon", in: items) == ["hd.jpg"])
        #expect(matches("iso:>800", in: items) == ["hd.jpg"])
        #expect(matches("flash:on", in: items) == ["wide.jpg"])
    }

    @Test func videoProperties() {
        let items = [F.item("/Fixture/sixty.mp4", extra: [.frameRate: .number(60)]), F.item("/Fixture/film.mp4", extra: [.frameRate: .number(24)])]
        #expect(matches("framerate:>50", in: items) == ["sixty.mp4"])
    }

    @Test func mailProperties() {
        let items = [
            F.item("/Fixture/a.eml", extra: [.from: .strings(["Alice Example"]), .to: .strings(["Bob Builder"]), .subject: .string("Invoice March"), .hasAttachments: .bool(true)]),
            F.item("/Fixture/b.eml", extra: [.from: .strings(["Carol"]), .to: .strings(["Dave"]), .subject: .string("Lunch"), .hasAttachments: .bool(false)]),
        ]
        #expect(matches("from:alice", in: items) == ["a.eml"])
        #expect(matches("to:bob", in: items) == ["a.eml"])
        #expect(matches("subject:invoice", in: items) == ["a.eml"])
        #expect(matches("hasattachments:true", in: items) == ["a.eml"])
        #expect(matches("hasattachments:false", in: items) == ["b.eml"])
        #expect(matches("isread:true", in: items) == [])
        #expect(matches("firstname:anna", in: items) == [])
        #expect(matches("von:alice", in: items, parser: Self.german) == ["a.eml"])
    }

    // MARK: Folders and paths (SRCH-063)

    @Test func folderAndPath() {
        let items = [
            F.item("/Fixture/Downloads/setup.dmg"), F.item("/Fixture/Downloads/Invoices/march.pdf"),
            F.item("/Fixture/Invoices/april.pdf"), F.item("/Fixture/downloads-list.txt"),
            F.item("/Fixture/Other/Invoices2/may.pdf"), F.item("/Users/test/Fixture/sub/deep.txt"),
            F.item("/Users/test/Fixture/subfolder.txt"),
        ]
        #expect(matches("folder:downloads", in: items) == ["march.pdf", "setup.dmg"])
        #expect(matches("foldername:invoices", in: items) == ["april.pdf", "march.pdf", "may.pdf"])
        #expect(matches("foldername:=invoices", in: items) == ["april.pdf", "march.pdf"])
        #expect(matches("path:/Users/test/Fixture/sub", in: items) == ["deep.txt"])
        #expect(matches("path:fixture/sub", in: items) == ["deep.txt", "subfolder.txt"])
        #expect(matches("ordner:downloads", in: items, parser: Self.german) == ["march.pdf", "setup.dmg"])
    }

    @Test func archiveEntriesUseTheirInnerPath() {
        let entry = F.item("/Fixture/archive.zip", kind: .archiveEntry, displayName: "readme.txt", archivePath: "docs/readme.txt")
        var fixed = entry
        fixed.name = "readme.txt"
        #expect(matches("folder:docs", in: [fixed]) == ["readme.txt"])
        #expect(matches("path:/Fixture/archive.zip/docs", in: [fixed]) == ["readme.txt"])
        #expect(matches("foldername:docs", in: [fixed]) == ["readme.txt"])
    }

    // MARK: Colon names (NAV-G006) and highlighting (SRCH-024)

    @Test func colonNames() {
        let items = [F.item("/Fixture/AC:DC.txt"), F.item("/Fixture/ACDC.txt")]
        #expect(matches("AC/DC", in: items) == ["AC:DC.txt"])
        #expect(matches("AC:DC", in: items) == ["AC:DC.txt"])
        #expect(matches("name:AC/DC", in: items) == ["AC:DC.txt"])
        let evaluator = AQSEvaluator(query: Self.english.parse("AC:DC"))
        let name = "AC/DC.txt"
        let ranges = evaluator.nameHighlightRanges(in: name)
        #expect(ranges.map { name.distance(from: name.startIndex, to: $0.lowerBound) } == [0])
        #expect(ranges.map { name.distance(from: $0.lowerBound, to: $0.upperBound) } == [5])
    }

    @Test func highlightRanges() {
        let evaluator = AQSEvaluator(query: Self.english.parse("rep -draft 2024"))
        let name = "Report 2024 rep.docx"
        let ranges = evaluator.nameHighlightRanges(in: name).map { name[$0] }
        #expect(ranges == ["Rep", "2024", "rep"])
        let wordStart = AQSEvaluator(query: Self.english.parse("port"), options: .init(nameMatching: .wordStart))
        #expect(wordStart.nameHighlightRanges(in: "report port.txt").map { "report port.txt"[$0] } == ["port"])
        let accent = AQSEvaluator(query: Self.english.parse("resume"))
        #expect(accent.nameHighlightRanges(in: "Résumé.pdf").count == 1)
    }

    // MARK: API

    @Test func predicateAndEvaluation() {
        let evaluator = AQSEvaluator(query: Self.english.parse("report OR notes"))
        let predicate = evaluator.predicate
        #expect(predicate(F.item("/Fixture/report.txt")))
        #expect(!predicate(F.item("/Fixture/other.txt")))
        #expect(AQSEvaluator(query: .all).matches(F.item("/Fixture/x")))
        #expect(!AQSEvaluator(query: .nothing).matches(F.item("/Fixture/x")))
        #expect(AQSEvaluator(query: .not(.nothing)).matches(F.item("/Fixture/x")))
        let kinds = AQSEvaluator(query: Self.english.parse("kind:game"), kindResolver: { _ in [.game] })
        #expect(kinds.matches(F.item("/Fixture/x")))
    }

    @Test func matchedInLocalized() {
        LocalizationOverride.withLanguage("en") {
            #expect(AQSEvaluator.MatchedIn.contents.localizedName == "Contents")
            #expect(AQSEvaluator.MatchedIn.property.localizedName == "Property")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AQSEvaluator.MatchedIn.contents.localizedName == "Inhalt")
            #expect(AQSEvaluator.MatchedIn.property.localizedName == "Eigenschaft")
            #expect(AQSEvaluator.MatchedIn.name.localizedName == "Name")
            #expect(AQSEvaluator.MatchedIn.tags.localizedName == "Tags")
        }
    }

    // MARK: Performance (budget × 4 in Debug)

    @Test func evaluatesHundredThousandItemsQuickly() {
        let items = (0..<100_000).map { F.item("/Fixture/file \($0) report.txt", size: Int64($0)) }
        let evaluator = AQSEvaluator(query: Self.english.parse("report size:>5000 -draft"))
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = items.filter(evaluator.predicate).count
        }
        // Generous Debug-build bound (4 × a 1.5 s release budget for 100,000 items).
        #expect(elapsed < .seconds(6))
    }
}
