import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSearch

/// The AST → Spotlight compilation (SRCH-031, SRCH-034 … SRCH-063, SRCH-099, SRCH-103, NAV-G006).
struct SpotlightQueryCompilerTests {
    func compile(_ text: String, _ options: SpotlightQueryCompiler.Options = SpotlightQueryCompiler.Options(includesHiddenItems: true), language: AQSKeywordTable.Language = .english) -> SpotlightQueryCompiler.Compilation {
        SpotlightQueryCompiler(options: options).compile(TestSupport.parse(text, language: language))
    }

    func string(_ text: String, _ options: SpotlightQueryCompiler.Options = SpotlightQueryCompiler.Options(includesHiddenItems: true), language: AQSKeywordTable.Language = .english) -> String {
        compile(text, options, language: language).queryString ?? "<nothing>"
    }

    // MARK: Terms

    @Test func bareTermMatchesNamesPropertiesAndContents() {
        let compiled = compile("report")
        #expect(compiled.isExact)
        let query = compiled.queryString ?? ""
        #expect(query.contains(#"kMDItemFSName == "*report*"cd"#))
        #expect(query.contains(#"kMDItemDisplayName == "*report*"cd"#))
        for attribute in ["kMDItemTitle", "kMDItemAuthors", "kMDItemKeywords", "kMDItemUserTags", "kMDItemKind"] {
            #expect(query.contains("\(attribute) == \"report*\"cdw"), "\(attribute)")
        }
        #expect(query.contains(#"kMDItemTextContent == "report*"cdw"#))
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
    }

    @Test func wordStartModeUsesWordMatchingForNames() {
        let query = string("april", SpotlightQueryCompiler.Options(nameMatching: .wordStart, includesHiddenItems: true))
        #expect(query.contains(#"kMDItemFSName == "april*"cdw"#))
        #expect(!query.contains(#""*april*""#))
    }

    @Test func multipleTermsAreConjunctions() {
        let query = string("budget 2024")
        #expect(query.contains(" && "))
        #expect(query.contains("*budget*"))
        #expect(query.contains("*2024*"))
    }

    @Test func colonNamesUsePOSIXFormForFSNameAndDisplayFormForDisplayName() {
        // NAV-G006: AC/DC and AC:DC both compile to AC:DC for kMDItemFSName.
        for text in ["AC/DC", "AC:DC"] {
            let query = string(text)
            #expect(query.contains(#"kMDItemFSName == "*AC:DC*"cd"#), "\(text)")
            #expect(query.contains(#"kMDItemDisplayName == "*AC/DC*"cd"#), "\(text)")
            #expect(query.contains(#"kMDItemDisplayName == "*AC:DC*"cd"#), "\(text)")
        }
    }

    @Test func wildcardTermsAreCandidateFiltersOnTheLongestLiteral() {
        let compiled = compile("report??.docx")
        #expect(!compiled.isExact)
        #expect(compiled.queryString?.contains(#"kMDItemFSName == "*report*"cd"#) == true)
        #expect(compiled.residual == TestSupport.parse("report??.docx"))
        let pdf = compile("*.pdf")
        #expect(pdf.queryString?.contains(#"kMDItemFSName == "*.pdf*"cd"#) == true)
        #expect(!pdf.isExact)
    }

    @Test func phrasesAreVerifiedOnlyWhileExactPhrasesAreOn() {
        let verified = compile("\"quarterly results\"")
        #expect(!verified.isExact)
        #expect(verified.queryString?.contains(#"kMDItemTextContent == "quarterly results"cdw"#) == true)
        #expect(verified.queryString?.contains(#"kMDItemFSName == "*quarterly results*"cd"#) == true)
        let unverified = compile("\"quarterly results\"", SpotlightQueryCompiler.Options(verifiesExactPhrases: false, includesHiddenItems: true))
        #expect(unverified.isExact)
    }

    @Test func quotesAndStarsAreEscaped() {
        let query = string("\"say \"\"hi\"\" *now\"")
        #expect(query.contains(#"say \"hi\" \*now"#))
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
        #expect(SpotlightQueryCompiler.escape("a*b\"c?") == #"a\*b\"c?"#)
    }

    @Test func termsWithBackslashesAreCandidateFilters() {
        let compiled = compile(#"back\slash"#)
        #expect(!compiled.isExact)
        #expect(compiled.queryString?.contains("*slash*") == true)
    }

    @Test func fuzzyNamesBroadenToTheFirstThreeCharacters() {
        let compiled = compile("reprot", SpotlightQueryCompiler.Options(fuzzyNames: true, includesHiddenItems: true))
        #expect(!compiled.isExact)
        #expect(compiled.queryString?.contains(#"kMDItemFSName == "*rep*"cd"#) == true)
    }

    // MARK: Hidden items, system files, diacritics

    @Test func hiddenItemsAreLeftToTheResultFilter() {
        // SRCH-031: any kMDItemFSInvisible comparison empties the whole query on macOS 27
        // (SpotlightIntegrationTests), so no clause is compiled; the backends post-filter.
        let off = compile("report", SpotlightQueryCompiler.Options(includesHiddenItems: false))
        let on = compile("report", SpotlightQueryCompiler.Options(includesHiddenItems: true))
        #expect(off == on)
        #expect(off.isExact)
        #expect(!(off.queryString ?? "").contains("kMDItemFSInvisible"))
        #expect(compile("", SpotlightQueryCompiler.Options(includesHiddenItems: false)).queryString == SpotlightQueryCompiler.matchAllClause)
    }

    @Test func noClauseUsesAnAttributeTheIndexCannotAnswer() {
        // kMDItemFSName == "*", kMDItemFSInvisible and positive kMDItemPath comparisons match
        // nothing on macOS 27 (SpotlightIntegrationTests); no compiled query may contain them.
        #expect(SpotlightQueryCompiler.matchAllClause == #"(kMDItemContentTypeTree == "public.item")"#)
        let folders = SearchPaths.systemFolders(volumeRoot: "/", homeDirectory: URL(fileURLWithPath: "/Users/alex"))
        let queries = ["", "report", "folder:downloads", "path:/Users/test", "path:=\"/Users/test/a.txt\"", "foldername:x", "kind:-picture", "-report",
                       "tags:[]", "name:~!draft", "System.Size:>1kb"]
        for options in [SpotlightQueryCompiler.Options(), SpotlightQueryCompiler.Options(includesSystemFiles: false, systemFolders: folders)] {
            for text in queries {
                let query = compile(text, options).queryString ?? ""
                #expect(!query.contains(#"kMDItemFSName == "*")"#), "\(text)")
                #expect(!query.contains("kMDItemFSInvisible"), "\(text)")
                #expect(!query.contains("kMDItemPath =="), "\(text)")
            }
        }
    }

    @Test func systemFoldersAreExcludedWhileSystemFilesAreOff() {
        // SRCH-067
        let folders = SearchPaths.systemFolders(volumeRoot: "/", homeDirectory: URL(fileURLWithPath: "/Users/alex"))
        let query = string("report", SpotlightQueryCompiler.Options(includesHiddenItems: true, includesSystemFiles: false, systemFolders: folders))
        for folder in ["/System", "/Library", "/usr", "/bin", "/sbin", "/private", "/opt", "/Users/alex/Library"] {
            #expect(query.contains("kMDItemPath != \"\(folder)/*\""), "\(folder)")
        }
        let on = string("report", SpotlightQueryCompiler.Options(includesHiddenItems: true, includesSystemFiles: true, systemFolders: folders))
        #expect(!on.contains("kMDItemPath !="))
    }

    @Test func distinguishingDiacriticsDropsTheDModifier() {
        // SRCH-103
        let query = string("resume", SpotlightQueryCompiler.Options(distinguishesDiacritics: true, includesHiddenItems: true))
        #expect(!query.contains("\"cd"))
        #expect(query.contains(#"kMDItemFSName == "*resume*"c"#))
        #expect(query.contains(#""resume*"cw"#))
    }

    @Test func valuesWithMarksAlsoMatchTheirBaseLetters() {
        // Open issue 10 (SpotlightIntegrationTests.diacriticFoldingOfNames): Spotlight's `d`
        // keeps ä, ö, ü and å, so "grün" also searches "grun"; NFD input compiles like NFC.
        let compiled = compile("grün")
        #expect(compiled.isExact)
        let query = compiled.queryString ?? ""
        #expect(query.hasPrefix("(("))
        #expect(query.contains(#"kMDItemFSName == "*grün*"cd"#))
        #expect(query.contains(#"kMDItemFSName == "*grun*"cd"#))
        #expect(query.contains(#"kMDItemTextContent == "grun*"cdw"#))
        #expect(query.contains(") || ("), "the two spellings are alternatives")
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
        #expect(string("gru\u{308}n") == query, "decomposed input is composed first")
        #expect(SpotlightQueryCompiler().baseLetterVariant(of: "Résumé") == "Resume")
        #expect(SpotlightQueryCompiler().baseLetterVariant(of: "report") == nil)
        #expect(SpotlightQueryCompiler().baseLetterVariant(of: "groß") == nil, "ß is a letter, not a mark")
        // Restrictions: positive comparisons get the variant, negative ones stay candidates.
        let name = string("name:Köln")
        #expect(name.contains(#""Köln*"cdw"#))
        #expect(name.contains(#""Koln*"cdw"#))
        #expect(string("content:Müller").contains(#"(kMDItemTextContent == "Muller*"cdw)"#))
        #expect(!string("name:<>Köln").contains("Koln"))
        // Diacritics distinguished: no variant.
        let distinguished = string("grün", SpotlightQueryCompiler.Options(distinguishesDiacritics: true, includesHiddenItems: true))
        #expect(!distinguished.contains("grun"))
        #expect(distinguished.contains(#"kMDItemFSName == "*grün*"c"#))
    }

    @Test func emptyQueryMatchesEverything() {
        let compiled = compile("")
        #expect(compiled.queryString == SpotlightQueryCompiler.matchAllClause)
        #expect(compiled.isExact)
    }

    // MARK: Boolean operators

    @Test func notAndOrCompile() {
        let query = string("social NOT security")
        #expect(query.contains("!("))
        let or = string("apple OR pear")
        #expect(or.contains(" || "))
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
        #expect(NSPredicate(fromMetadataQueryString: or) != nil)
    }

    @Test func negatedCandidateFiltersBecomeResiduals() {
        let compiled = compile("-*.pdf")
        #expect(!compiled.isExact)
        #expect(compiled.queryString == SpotlightQueryCompiler.matchAllClause)
    }

    // MARK: Properties

    @Test func nameAndFileNameRestrictions() {
        // SRCH-049
        #expect(string("name:report").contains(#"kMDItemDisplayName == "report*"cdw"#))
        #expect(string("filename:report.pdf").contains(#"kMDItemFSName == "report.pdf*"cdw"#))
        let hidden = compile("name:report", SpotlightQueryCompiler.Options(showsFileNameExtensions: false, includesHiddenItems: true))
        #expect(!hidden.isExact)
    }

    @Test func extensionRestrictions() {
        // SRCH-050
        for text in ["ext:pdf", "ext:.PDF", "fileext:pdf"] {
            #expect(string(text).lowercased().contains(#"kmditemfsname == "*.pdf"cd"#), "\(text)")
        }
        let union = string("ext:(pdf OR docx)")
        #expect(union.contains(#""*.pdf"cd"#) && union.contains(#""*.docx"cd"#) && union.contains(" || "))
    }

    @Test func typeRestrictionsCoverExtensionUTIAndKindText() {
        let query = string("type:com.adobe.pdf")
        #expect(query.contains(#"kMDItemContentTypeTree == "com.adobe.pdf"c"#))
        let text = compile("type:\"PDF document\"")
        #expect(text.queryString?.contains("kMDItemKind == \"*PDF document*\"cd") == true)
        #expect(!text.isExact)
    }

    @Test func kindRestrictionsUseTypeTreesAndExtensions() {
        let picture = compile("kind:picture")
        #expect(picture.queryString?.contains(#"kMDItemContentTypeTree == "public.image""#) == true)
        #expect(!picture.isExact)
        let playlist = string("kind:playlist")
        #expect(playlist.contains(#"kMDItemFSName == "*.pls"cd"#))
        #expect(compile("kind:game").matchesNothing)
    }

    @Test func sizeRestrictionsCompileToByteRanges() {
        // SRCH-052
        #expect(string("size:>10MB").contains("kMDItemFSSize > 10485760"))
        #expect(string("size:<=1kb").contains("kMDItemFSSize <= 1024"))
        let bucket = string("size:small")
        #expect(bucket.contains("kMDItemFSSize >= 16383") && bucket.contains("kMDItemFSSize <= 1048576"))
        let range = string("size:5kb..10kb")
        #expect(range.contains("kMDItemFSSize >= 5120") && range.contains("kMDItemFSSize <= 10240"))
    }

    @Test func dateRestrictionsUseAbsoluteISOBounds() {
        // SRCH-053, SRCH-054: never $time.this_week.
        let query = string("datemodified:today")
        #expect(query.contains("kMDItemFSContentChangeDate >= $time.iso(2026-06-17T00:00:00Z)"))
        #expect(query.contains("kMDItemFSContentChangeDate < $time.iso(2026-06-18T00:00:00Z)"))
        #expect(!query.contains("this_week"))
        #expect(string("datecreated:>2024-01-01").contains("kMDItemFSCreationDate >= $time.iso(2024-01-02"))
        #expect(string("dateaccessed:today").contains("kMDItemLastUsedDate"))
        #expect(string("dateadded:today").contains("kMDItemDateAdded"))
        #expect(NSPredicate(fromMetadataQueryString: query) != nil)
    }

    @Test func kindDependentDatesAreVerified() {
        let date = compile("date:today")
        #expect(!date.isExact)
        #expect(date.queryString?.contains("kMDItemContentCreationDate") == true)
        #expect(!compile("datetaken:today").isExact)
    }

    @Test func unavailablePropertiesMatchNothingAndTheirNegationEverything() {
        // SRCH-053, SRCH-060, SRCH-062
        #expect(compile("due:today").matchesNothing)
        #expect(compile("birthday:today").matchesNothing)
        #expect(compile("status:final").matchesNothing)
        #expect(compile("isread:true").matchesNothing)
        let negated = compile("report -status:final")
        #expect(!negated.matchesNothing)
        #expect(negated.isExact)
    }

    @Test func authorAndTagRestrictions() {
        // SRCH-056, SRCH-057
        #expect(string("author:king").contains(#"kMDItemAuthors == "king*"cdw"#))
        let tags = string("tags:work")
        #expect(tags.contains(#"kMDItemUserTags == "work*"cdw"#) && tags.contains(#"kMDItemKeywords == "work*"cdw"#))
        let exact = string("tags:=Work")
        #expect(exact.contains(#"kMDItemUserTags == "Work"cd"#))
        let empty = string("tags:[]")
        #expect(empty.contains(#"!(kMDItemUserTags == "*" || kMDItemKeywords == "*")"#))
        #expect(!compile("author:\"Stephen King\"").isExact)
    }

    @Test func contentRestrictionsUseTextContent() {
        // SRCH-059 (German UI keyword inhalt:)
        #expect(string("contents:invoice").contains(#"kMDItemTextContent == "invoice*"cdw"#))
        #expect(string("inhalt:rechnung", language: .german).contains(#"kMDItemTextContent == "rechnung*"cdw"#))
        #expect(!compile("content:\"quarterly results\"").isExact)
    }

    @Test func propertiesWithoutSpotlightAttributeAreEvaluatedOnCandidates() {
        // SRCH-099: wordcount:>1000
        let compiled = compile("report wordcount:>1000")
        #expect(!compiled.isExact)
        #expect(compiled.residual == TestSupport.parse("wordcount:>1000"))
        #expect(compiled.queryString?.contains("*report*") == true)
    }

    @Test func folderRestrictionsAreDecidedByTheEvaluator() {
        // SRCH-063: the index cannot compare kMDItemPath, so folder restrictions are verified on
        // the scope's items; an exact absolute path (item-list tabs) is a candidate by name.
        let folder = compile("folder:downloads")
        #expect(folder.queryString == SpotlightQueryCompiler.matchAllClause)
        #expect(folder.residual == TestSupport.parse("folder:downloads"))
        let path = compile("path:/Users/test/Fixture/sub")
        #expect(path.queryString == SpotlightQueryCompiler.matchAllClause)
        #expect(!path.isExact)
        let exact = compile(#"path:="/Users/test/Fixture/Notes 1.txt""#)
        #expect(exact.queryString == #"(kMDItemFSName == "Notes 1.txt"cd)"#)
        #expect(!exact.isExact)
        let items = compile(#"path:="/Users/test/a.txt" OR path:="/Users/test/sub/b.pdf""#)
        #expect(items.queryString == #"((kMDItemFSName == "a.txt"cd) || (kMDItemFSName == "b.pdf"cd))"#)
        #expect(compile("report folder:downloads").queryString?.contains("*report*") == true, "the other conjuncts still narrow the candidates")
    }

    @Test func mediaAndDocumentProperties() {
        // SRCH-060, SRCH-061
        #expect(string("pages:>10").contains("kMDItemNumberOfPages > 10"))
        #expect(string("width:>4000").contains("kMDItemPixelWidth > 4000"))
        #expect(string("dimensions:1920x1080").contains("kMDItemPixelWidth == 1920 && kMDItemPixelHeight == 1080"))
        #expect(string("year:>2000").contains("kMDItemRecordingYear > 2000"))
        #expect(string("album:abbey").contains(#"kMDItemAlbum == "abbey*"cdw"#))
        #expect(!compile("orientation:portrait").isExact)
        #expect(string("flash:on").contains("kMDItemFlashOnOff == 1"))
        #expect(string("rating:>=4 stars").contains("kMDItemStarRating >= 4"))
        #expect(string("rating:unrated").contains("!(kMDItemStarRating > 0)"))
    }

    @Test func stringOperatorsCompileToTheirGoldenStrings() {
        // SRCH-043: "Each operator compiles to the golden Spotlight string." Starts/ends with and
        // contains are exact; `~!` and the DOS pattern `~` are candidate filters the evaluator
        // verifies; `$=` matches the words in Spotlight and the evaluator checks the whole value.
        let golden: [(String, String, Bool)] = [
            (#"name:~<"Inv""#, #"(kMDItemDisplayName == "Inv*"cd)"#, true),
            (#"name:~>"2024.pdf""#, #"(kMDItemDisplayName == "*2024.pdf"cd)"#, true),
            ("subject:~=round", #"(kMDItemSubject == "*round*"cd || kMDItemHeadline == "*round*"cd)"#, true),
            ("subject:~~round", #"(kMDItemSubject == "*round*"cd || kMDItemHeadline == "*round*"cd)"#, true),
            ("name:~!draft", #"(kMDItemDisplayName == "*")"#, false),
            (#"name:~"Mic?osoft W*d""#, #"(kMDItemDisplayName == "*osoft W*"cd)"#, false),
            (#"author:$="Sanjay Jacobs""#, #"(kMDItemAuthors == "Sanjay Jacobs"cdw)"#, false),
            (#"author:$$"Sanjay Jacobs""#, #"(kMDItemAuthors == "Sanjay Jacobs"cdw)"#, false),
            ("author:$<san", #"(kMDItemAuthors == "san*"cdw)"#, true),
        ]
        for (text, expected, exact) in golden {
            let compiled = compile(text)
            #expect(compiled.queryString == expected, "\(text)")
            #expect(compiled.isExact == exact, "\(text)")
            #expect(NSPredicate(fromMetadataQueryString: expected) != nil, "\(text)")
            #expect(compiled.isExact || compiled.residual == TestSupport.parse(text), "\(text): the evaluator post-filters the whole restriction")
        }
        // With diacritics distinguished the same operators drop the `d` modifier (SRCH-103).
        let distinguished = SpotlightQueryCompiler.Options(distinguishesDiacritics: true, includesHiddenItems: true)
        #expect(string(#"name:~<"Inv""#, distinguished) == #"(kMDItemDisplayName == "Inv*"c)"#)
        #expect(string("subject:~=round", distinguished) == #"(kMDItemSubject == "*round*"c || kMDItemHeadline == "*round*"c)"#)
    }

    @Test func ownerRestrictionsCompileToTheOwnerUserID() throws {
        // SRCH-060: `owner:<current user>`; Spotlight stores the uid.
        let name = try #require(AccountNames.userName(forID: getuid()))
        let equal = compile("owner:=\"\(name)\"")
        #expect(equal.queryString == "(kMDItemFSOwnerUserID == \(getuid()))")
        #expect(equal.isExact)
        let prefix = compile("owner:\"\(name)\"")
        #expect(prefix.queryString == "(kMDItemFSOwnerUserID == \(getuid()))")
        #expect(!prefix.isExact, "a word-prefix comparison is verified on the account name")
        #expect(compile("owner:=root").queryString == "(kMDItemFSOwnerUserID == 0)")
        // An unknown account name cannot be a uid: every candidate is verified (and none matches).
        let unknown = compile("owner:=nobody-account-\(UUID().uuidString.prefix(8))")
        #expect(unknown.queryString == SpotlightQueryCompiler.matchAllClause)
        #expect(!unknown.isExact)
        #expect(SpotlightItemFactory.baseAttributes.contains("kMDItemFSOwnerUserID"), "results carry the owner for the post-filter")
    }

    @Test func rawSpotlightAttributesPassThrough() {
        #expect(string("kMDItemPixelWidth:>4000").contains("kMDItemPixelWidth > 4000"))
    }

    @Test func storeKeyword() {
        #expect(string("store:mail").contains(#"kMDItemContentType == "com.apple.mail.emlx""#))
        #expect(string("store:files").contains(#"kMDItemContentType != "com.apple.mail.emlx""#))
        #expect(compile("store:csc").matchesNothing)
    }

    @Test func everyCompiledStringParses() {
        let queries = [
            "report", "\"annual report\"", "kind:document size:large", "datemodified:last week", "author:(john OR joanne)", "NOT kind:folder",
            "ext:pdf OR ext:docx", "tags:[] -kind:folder", "contents:invoice", "folder:downloads name:~<Invoice", "rating:4", "AC:DC",
        ]
        for text in queries {
            for options in [SpotlightQueryCompiler.Options(), SpotlightQueryCompiler.Options(distinguishesDiacritics: true, includesHiddenItems: true)] {
                let compiled = compile(text, options)
                if let query = compiled.queryString {
                    #expect(NSPredicate(fromMetadataQueryString: query) != nil, "\(text): \(query)")
                }
            }
        }
    }
}
