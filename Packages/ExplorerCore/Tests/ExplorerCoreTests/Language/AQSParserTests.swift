import Foundation
import Testing
@testable import ExplorerCore

/// Golden and behavioural tests of the AQS parser (SRCH-035 … SRCH-055). The clock is
/// Wednesday 2026-09-23 10:00 Europe/Berlin with a Monday-first calendar; dates print in UTC.
@Suite("AQS parser")
struct AQSParserTests {
    static let english = LanguageFixtures.parser()
    static let german = LanguageFixtures.parser(language: .german, locale: "de_DE")

    // MARK: Golden ASTs (English UI)

    static let englishGolden: [(String, String)] = [
        // Terms, implicit AND, precedence (SRCH-035, SRCH-040)
        ("", "ALL"),
        ("report", "\"report\""),
        ("budget 2024", "AND(\"budget\", \"2024\")"),
        ("a b c", "AND(\"a\", \"b\", \"c\")"),
        ("apple AND pear OR plum", "OR(AND(\"apple\", \"pear\"), \"plum\")"),
        ("apple OR pear AND plum", "AND(OR(\"apple\", \"pear\"), \"plum\")"),
        ("a OR b OR c", "OR(\"a\", \"b\", \"c\")"),
        ("a b OR c", "OR(AND(\"a\", \"b\"), \"c\")"),
        ("a OR b c", "AND(OR(\"a\", \"b\"), \"c\")"),
        ("a and b", "AND(\"a\", \"and\", \"b\")"),
        ("a or b", "AND(\"a\", \"or\", \"b\")"),
        ("(a OR b) c", "AND(OR(\"a\", \"b\"), \"c\")"),
        ("a (b OR c)", "AND(\"a\", OR(\"b\", \"c\"))"),
        ("((a))", "\"a\""),
        ("(a (b OR (c d)))", "AND(\"a\", OR(\"b\", AND(\"c\", \"d\")))"),
        ("AND", "\"AND\""),
        ("OR a", "AND(\"OR\", \"a\")"),
        ("a AND", "AND(\"a\", \"AND\")"),
        ("a AND OR b", "AND(\"a\", \"OR\", \"b\")"),
        ("UND x", "AND(\"UND\", \"x\")"),
        // Error tolerance (SRCH-040)
        ("(report", "\"(report\""),
        ("( report", "AND(\"(\", \"report\")"),
        ("report)", "\"report)\""),
        ("kind:", "\"kind:\""),
        ("size:>", "\"size:>\""),
        ("foo:bar", "\"foo:bar\""),
        ("foo:\"a b\"", "\"foo:a b\""),
        ("size:abc", "\"size:abc\""),
        ("datemodified:someday", "\"datemodified:someday\""),
        ("kind:unicorn", "\"kind:unicorn\""),
        ("rating:9 stars", "AND(rating=1, \"stars\")"),
        ("<html>", "\"<html>\""),
        ("=", "\"=\""),
        ("-", "\"-\""),
        ("NOT", "\"NOT\""),
        ("()", "ALL"),
        // Phrases (SRCH-037)
        ("\"annual report\"", "'annual report'"),
        ("\"The \"\"blue\"\" team\"", "'The \"blue\" team'"),
        ("\"kind:document\"", "'kind:document'"),
        ("\"a AND b\"", "'a AND b'"),
        ("name:\"my file\"", "name~='my file'"),
        ("title:\"annual report\"", "title$<'annual report'"),
        // Negation (SRCH-045)
        ("report NOT draft", "AND(\"report\", NOT(\"draft\"))"),
        ("report -draft", "AND(\"report\", NOT(\"draft\"))"),
        ("social NOT security", "AND(\"social\", NOT(\"security\"))"),
        ("NOT a b", "AND(NOT(\"a\"), \"b\")"),
        ("NOT NOT a", "NOT(NOT(\"a\"))"),
        ("-kind:folder", "NOT(kind=kind(folder))"),
        ("-\"exact phrase\"", "NOT('exact phrase')"),
        ("-(a OR b)", "NOT(OR(\"a\", \"b\"))"),
        ("e-mail", "\"e-mail\""),
        ("2024-05", "\"2024-05\""),
        ("x -y -z", "AND(\"x\", NOT(\"y\"), NOT(\"z\"))"),
        // Wildcards (SRCH-036)
        ("*.pdf", "\"*.pdf\""),
        ("report??.docx", "\"report??.docx\""),
        ("name:IMG_*", "name~\"IMG_*\""),
        ("name:~\"Mic?osoft W*d\"", "name~'Mic?osoft W*d'"),
        // Colon names (NAV-G006)
        ("AC:DC", "\"AC:DC\""),
        ("12:30 Notes", "AND(\"12:30\", \"Notes\")"),
        ("http://example.com", "\"http://example.com\""),
        // String properties and operators (SRCH-041, SRCH-043)
        ("author:jo", "authors$<\"jo\""),
        ("authors:jo", "authors$<\"jo\""),
        ("by:king", "authors|artist$<\"king\""),
        ("author:(john OR joanne)", "OR(authors$<\"john\", authors$<\"joanne\")"),
        ("tags:(red blue)", "AND(tags|keywords$<\"red\", tags|keywords$<\"blue\")"),
        ("tag:work", "tags|keywords$<\"work\""),
        ("keywords:work", "keywords|tags$<\"work\""),
        ("tags:=Work", "tags|keywords=\"Work\""),
        ("name:~<\"Inv\"", "name~<'Inv'"),
        ("name:~>\"2024.pdf\"", "name~>'2024.pdf'"),
        ("subject:~=round", "subject~=\"round\""),
        ("subject:~~round", "subject~=\"round\""),
        ("name:~!draft", "name~!\"draft\""),
        ("author:$=\"Sanjay Jacobs\"", "authors$='Sanjay Jacobs'"),
        ("author:$$\"Sanjay Jacobs\"", "authors$='Sanjay Jacobs'"),
        ("author:$<san", "authors$<\"san\""),
        ("name:-draft", "NOT(name$<\"draft\")"),
        ("name:NOT draft", "NOT(name$<\"draft\")"),
        ("name:<>draft", "name<>\"draft\""),
        ("filename:report.pdf", "fileName$<\"report.pdf\""),
        ("file:report.pdf", "fileName$<\"report.pdf\""),
        ("ext:pdf", "extension$<\"pdf\""),
        ("fileext:pdf", "extension$<\"pdf\""),
        ("ext:(pdf OR docx)", "OR(extension$<\"pdf\", extension$<\"docx\")"),
        ("type:\"PDF document\"", "type$<'PDF document'"),
        ("folder:downloads", "folderPath$<\"downloads\""),
        ("under:downloads", "folderPath$<\"downloads\""),
        ("in:downloads", "folderPath$<\"downloads\""),
        ("foldername:invoices", "folderName$<\"invoices\""),
        ("path:/Users/test", "path$<\"/Users/test\""),
        ("subject:invoice", "subject$<\"invoice\""),
        ("about:invoice", "subject$<\"invoice\""),
        ("from:alice", "from$<\"alice\""),
        ("to:bob", "to$<\"bob\""),
        ("cc:carol", "cc$<\"carol\""),
        ("album:abbey", "album$<\"abbey\""),
        ("genre:rock", "genre$<\"rock\""),
        ("cameramake:canon", "cameraMaker$<\"canon\""),
        ("cameramaker:canon", "cameraMaker$<\"canon\""),
        ("comment:todo", "comments$<\"todo\""),
        ("category:work", "categories$<\"work\""),
        ("documentformat:application/pdf", "contentType$<\"application/pdf\""),
        ("contenttype:image", "contentType$<\"image\""),
        ("director:nolan", "director$<\"nolan\""),
        // Derived keywords (Appendix C §C.5.1)
        ("lastsavedby:anna", "lastSavedBy$<\"anna\""),
        ("programname:word", "programName$<\"word\""),
        ("35mmfocallength:>50", "focalLength35mm>50"),
        // Numbers, comparisons, ranges (SRCH-042)
        ("year:>1980 <1990", "AND(year>1980, year<1990)"),
        ("year:1980..1990", "year=[1980,1990]"),
        ("year:>=2000", "year>=2000"),
        ("year:≥2000", "year>=2000"),
        ("year:<=1999", "year<=1999"),
        ("year:≤1999", "year<=1999"),
        ("year:<>2000", "year<>2000"),
        ("year:≠2000", "year<>2000"),
        ("pages:>10", "pages>10"),
        ("width:>4000", "width>4000"),
        ("iso:>800", "isoSpeed>800"),
        ("framerate:>50", "frameRate>50"),
        ("fstop:2,8", "fStop=2.8"),
        ("fstop:2.8", "fStop=2.8"),
        ("slidecount:>20", "slideCount>20"),
        // Sizes (SRCH-052)
        ("size:0", "size=0"),
        ("size:>500", "size>500"),
        ("size:5kb..10kb", "size=[5120,10240]"),
        ("size:>10MB", "size>10485760"),
        ("size:>10485760", "size>10485760"),
        ("size:<=1kb", "size<=1024"),
        ("size:1.5MB", "size=1572864"),
        ("size:1.5 MB", "size=1572864"),
        ("size:2GB", "size=2147483648"),
        ("size:1TB", "size=1099511627776"),
        ("size:100B", "size=100"),
        ("size:empty", "size=0"),
        ("size:tiny", "size=[1,16382]"),
        ("size:small", "size=[16383,1048576]"),
        ("size:medium", "size=[1048577,134217728]"),
        ("size:large", "size=[134217729,1073741824]"),
        ("size:huge", "size=[1073741825,4294967296]"),
        ("size:gigantic", "size=[4294967297,inf]"),
        ("size:>large", "size>[134217729,1073741824]"),
        ("size:1,5MB", "\"size:1,5MB\""),
        ("size:groß", "\"size:groß\""),
        ("System.Size:>1kb", "size>1024"),
        // Kinds (SRCH-051)
        ("kind:picture", "kind=kind(picture)"),
        ("kind:pics", "kind=kind(picture)"),
        ("kind:=picture", "kind=kind(picture)"),
        ("kind:<>picture", "kind<>kind(picture)"),
        ("kind:≠picture", "kind<>kind(picture)"),
        ("kind:-picture", "NOT(kind=kind(picture))"),
        ("kind:- -picture", "NOT(kind=kind(picture))"),
        ("kind:everything", "ALL"),
        ("kind:item", "ALL"),
        ("kind:-everything", "NOT(ALL)"),
        ("kind:docs", "kind=kind(document)"),
        ("kind:text", "kind=kind(document)"),
        ("kind:spreadsheets", "kind=kind(document)"),
        ("kind:presentations", "kind=kind(document)"),
        ("kind:im", "kind=kind(instantMessage)"),
        ("kind:folders", "kind=kind(folder)"),
        ("kind:programs", "kind=kind(program)"),
        ("kind:email", "kind=kind(email)"),
        ("kind:e-mail", "kind=kind(email)"),
        ("kind:communications", "kind=kind(communication)"),
        ("kind:contacts", "kind=kind(contact)"),
        ("kind:meetings", "kind=kind(calendar)"),
        ("kind:tasks", "kind=kind(task)"),
        ("kind:notes", "kind=kind(note)"),
        ("kind:videos", "kind=kind(video)"),
        ("kind:movie", "kind=kind(movie)"),
        ("kind:searchfolder", "kind=kind(savedSearch)"),
        ("kind:savedsearch", "kind=kind(savedSearch)"),
        ("kind:other", "kind=kind(unknown)"),
        ("kind:\"recorded tv\"", "kind=kind(recordedTV)"),
        ("kind:recorded tv", "kind=kind(recordedTV)"),
        ("kind:webhistory", "kind=kind(webHistory)"),
        ("kind:game", "kind=kind(game)"),
        ("kind:(picture OR video)", "OR(kind=kind(picture), kind=kind(video))"),
        ("art:bild", "\"art:bild\""),
        // Dates (SRCH-053 … SRCH-055)
        ("datemodified:today", "dateModified=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("modified:yesterday", "dateModified=[2026-09-21T22:00:00Z,2026-09-22T22:00:00Z)"),
        ("datecreated:tomorrow", "dateCreated=[2026-09-23T22:00:00Z,2026-09-24T22:00:00Z)"),
        ("created:this week", "dateCreated=[2026-09-20T22:00:00Z,2026-09-27T22:00:00Z)"),
        ("datemodified:this week", "dateModified=[2026-09-20T22:00:00Z,2026-09-27T22:00:00Z)"),
        ("datemodified:\"this week\"", "dateModified=[2026-09-20T22:00:00Z,2026-09-27T22:00:00Z)"),
        ("datemodified:last week", "dateModified=[2026-09-13T22:00:00Z,2026-09-20T22:00:00Z)"),
        ("datemodified:next week", "dateModified=[2026-09-27T22:00:00Z,2026-10-04T22:00:00Z)"),
        ("datemodified:this month", "dateModified=[2026-08-31T22:00:00Z,2026-09-30T22:00:00Z)"),
        ("datemodified:last month", "dateModified=[2026-07-31T22:00:00Z,2026-08-31T22:00:00Z)"),
        ("datemodified:next month", "dateModified=[2026-09-30T22:00:00Z,2026-10-31T23:00:00Z)"),
        ("datemodified:this year", "dateModified=[2025-12-31T23:00:00Z,2026-12-31T23:00:00Z)"),
        ("datemodified:last year", "dateModified=[2024-12-31T23:00:00Z,2025-12-31T23:00:00Z)"),
        ("datemodified:next year", "dateModified=[2026-12-31T23:00:00Z,2027-12-31T23:00:00Z)"),
        ("datemodified:past week", "dateModified=[2026-09-16T08:00:00Z,2026-09-23T08:00:00Z)"),
        ("datemodified:\"earlier this week\"", "dateModified=[2026-09-20T22:00:00Z,2026-09-21T22:00:00Z)"),
        ("datemodified:earlier this month", "dateModified=[2026-08-31T22:00:00Z,2026-09-13T22:00:00Z)"),
        ("datemodified:earlierThisYear", "dateModified=[2025-12-31T23:00:00Z,2026-07-31T22:00:00Z)"),
        ("datemodified:a long time ago", "dateModified=[-inf,2025-12-31T23:00:00Z)"),
        ("datemodified:monday", "dateModified=[2026-09-20T22:00:00Z,2026-09-21T22:00:00Z)"),
        ("datemodified:wednesday..friday", "dateModified=[2026-09-22T22:00:00Z,2026-09-25T22:00:00Z)"),
        ("datemodified:february", "dateModified=[2026-01-31T23:00:00Z,2026-02-28T23:00:00Z)"),
        ("datemodified:1/1/2024", "dateModified=[2023-12-31T23:00:00Z,2024-01-01T23:00:00Z)"),
        ("datemodified:1/1/2024..1/31/2024", "dateModified=[2023-12-31T23:00:00Z,2024-01-31T23:00:00Z)"),
        ("datemodified:>1/1/2024", "dateModified>[2023-12-31T23:00:00Z,2024-01-01T23:00:00Z)"),
        ("datemodified:1/1/24", "dateModified=[2023-12-31T23:00:00Z,2024-01-01T23:00:00Z)"),
        ("datemodified:10/15/2002 19:00", "dateModified=[2002-10-15T17:00:00Z,2002-10-15T17:01:00Z)"),
        ("datemodified:10/15/2002 7:00 PM", "dateModified=[2002-10-15T17:00:00Z,2002-10-15T17:01:00Z)"),
        ("datemodified:2010-01-26", "dateModified=[2010-01-25T23:00:00Z,2010-01-26T23:00:00Z)"),
        ("datemodified:2010-01-26T10:00:00Z", "dateModified=[2010-01-26T10:00:00Z,2010-01-26T10:00:01Z)"),
        ("datemodified:2023", "dateModified=[2022-12-31T23:00:00Z,2023-12-31T23:00:00Z)"),
        ("datemodified:2023-05", "dateModified=[2023-04-30T22:00:00Z,2023-05-31T22:00:00Z)"),
        ("datemodified:\"Jan 26, 2010\"", "dateModified=[2010-01-25T23:00:00Z,2010-01-26T23:00:00Z)"),
        ("datemodified:\u{200E}1/1/2024", "dateModified=[2023-12-31T23:00:00Z,2024-01-01T23:00:00Z)"),
        ("date:today", "date=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("dateadded:today", "dateAdded=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("dateaccessed:today", "dateAccessed=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("datetaken:2024", "dateTaken=[2023-12-31T23:00:00Z,2024-12-31T23:00:00Z)"),
        ("sent:today", "dateSent=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("received:yesterday", "dateReceived=[2026-09-21T22:00:00Z,2026-09-22T22:00:00Z)"),
        ("datelastprinted:2024", "lastPrinted=[2023-12-31T23:00:00Z,2024-12-31T23:00:00Z)"),
        ("datemodified:today report", "AND(dateModified=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z), \"report\")"),
        ("System.ItemDate:System.StructuredQueryType.DateTime#Today", "date=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("System.DateModified:System.StructuredQueryType.DateTime#LastWeek", "dateModified=[2026-09-13T22:00:00Z,2026-09-20T22:00:00Z)"),
        ("datemodified:heute", "\"datemodified:heute\""),
        // Durations, ratings, Booleans, dimensions, orientation (SRCH-058, SRCH-061, SRCH-062)
        ("length:>3:00", "duration>180"),
        ("length:1:00:00", "duration=3600"),
        ("length:90", "duration=90"),
        ("duration:short", "duration=[60,300)"),
        ("length:very short", "duration=[0,60)"),
        ("length:\"very long\"", "duration=[3600,inf]"),
        ("length:medium", "duration=[300,1800)"),
        ("rating:4", "rating=4"),
        ("rating:4 stars", "rating=4"),
        ("rating:>=4 stars", "rating>=4"),
        ("rating:1 star", "rating=1"),
        ("rating:75", "rating=4"),
        ("rating:12", "rating=1"),
        ("rating:13", "rating=2"),
        ("rating:62", "rating=3"),
        ("rating:99", "rating=5"),
        ("rating:unrated", "rating=unrated"),
        ("hasattachments:true", "hasAttachments=true"),
        ("hasattachment:yes", "hasAttachments=true"),
        ("hasattachments:false", "hasAttachments=false"),
        ("hasattachments:System.StructuredQueryType.Boolean#True", "hasAttachments=true"),
        ("dimensions:1920x1080", "dimensions=1920x1080"),
        ("dimensions:8X10", "dimensions=8x10"),
        ("orientation:portrait", "orientation=portrait"),
        ("orientation:landscape", "orientation=landscape"),
        ("flash:on", "flashMode=true"),
        ("flash:off", "flashMode=false"),
        // Empty values (SRCH-044)
        ("tags:[]", "tags|keywords=[]"),
        ("tags:=[]", "tags|keywords=[]"),
        ("tags:-[]", "NOT(tags|keywords=[])"),
        ("tags:<>[]", "tags|keywords<>[]"),
        ("datetaken:-[]", "NOT(dateTaken=[])"),
        ("System.Keywords:=[]", "tags|keywords=[]"),
        ("System.Photo.DateTaken:-[]", "NOT(dateTaken=[])"),
        // Canonical and raw names (SRCH-046)
        ("System.FileExtension:=\".txt\"", "extension='.txt'"),
        ("System.Author:Jacobs", "authors$<\"Jacobs\""),
        ("system.author:Jacobs", "authors$<\"Jacobs\""),
        ("System.Kind:picture", "kind=kind(picture)"),
        ("System.Kind:System.Kind#Picture", "kind=kind(picture)"),
        ("kMDItemPixelWidth:>4000", "kMDItemPixelWidth>4000"),
        ("kMDItemTitle:report", "kMDItemTitle$<\"report\""),
        ("System.Volume.BitLockerProtection:true", "encryptionStatus$<\"true\""),
        ("System.Foo.Bar:x", "?Foo.Bar$<\"x\""),
        ("System.Priority:System.Priority#High", "?Priority$<\"System.Priority#High\""),
        // Store and contents (SRCH-048, SRCH-059)
        ("store:files", "store=store(files)"),
        ("store:file", "store=store(files)"),
        ("store:desktop", "store=store(files)"),
        ("store:mail", "store=store(mail)"),
        ("store:outlook", "store=store(mail)"),
        ("store:mapi", "store=store(mail)"),
        ("store:csc", "store=store(unavailable)"),
        ("store:oe", "store=store(unavailable)"),
        ("System.Search.Store:file", "store=store(files)"),
        ("content:quarterly", "content~=\"quarterly\""),
        ("contents:\"quarterly results\"", "content~='quarterly results'"),
        // Accepted keywords without Mac source (SRCH-053, SRCH-060, SRCH-062)
        ("isread:true", "?isread$<\"true\""),
        ("due:today", "?due$<\"today\""),
        ("birthday:today", "?birthday$<\"today\""),
        ("firstname:anna", "?firstname$<\"anna\""),
        ("status:done", "?status$<\"done\""),
        ("importance:high", "?importance$<\"high\""),
        // Inherited comparisons
        ("size:>1mb <5mb", "AND(size>1048576, size<5242880)"),
        ("size:(>1mb <5mb)", "AND(size>1048576, size<5242880)"),
        ("<5 year:>1", "AND(\"<5\", year>1)"),
    ]

    @Test(arguments: englishGolden)
    func englishAST(_ input: String, _ expected: String) {
        #expect(Self.english.parse(input).description == expected, "\(input)")
    }

    // MARK: Golden ASTs (German UI, SRCH-047)

    static let germanGolden: [(String, String)] = [
        ("größe:groß", "size=[134217729,1073741824]"),
        ("groesse:gross", "size=[134217729,1073741824]"),
        ("größe:sehrgroß", "size=[1073741825,4294967296]"),
        ("größe:sehrgross", "size=[1073741825,4294967296]"),
        ("größe:sehr klein", "size=[1,16382]"),
        ("größe:sehrklein", "size=[1,16382]"),
        ("größe:riesig", "size=[4294967297,inf]"),
        ("größe:leer", "size=0"),
        ("größe:klein", "size=[16383,1048576]"),
        ("größe:mittel", "size=[1048577,134217728]"),
        ("size:1,5MB", "size=1572864"),
        ("size:1.5MB", "size=1572864"),
        ("size:large", "size=[134217729,1073741824]"),
        ("art:=bild", "kind=kind(picture)"),
        ("art:bilder", "kind=kind(picture)"),
        ("art:dokument", "kind=kind(document)"),
        ("art:ordner", "kind=kind(folder)"),
        ("art:alles", "ALL"),
        ("art:\"gespeicherte suche\"", "kind=kind(savedSearch)"),
        ("art:tv-aufzeichnung", "kind=kind(recordedTV)"),
        ("kind:picture", "kind=kind(picture)"),
        ("änderungsdatum:heute", "dateModified=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("aenderungsdatum:heute", "dateModified=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("geändert:gestern", "dateModified=[2026-09-21T22:00:00Z,2026-09-22T22:00:00Z)"),
        ("geaendert:gestern", "dateModified=[2026-09-21T22:00:00Z,2026-09-22T22:00:00Z)"),
        ("änderungsdatum:diese woche", "dateModified=[2026-09-20T22:00:00Z,2026-09-27T22:00:00Z)"),
        ("datemodified:this week", "dateModified=[2026-09-20T22:00:00Z,2026-09-27T22:00:00Z)"),
        ("änderungsdatum:letzte woche", "dateModified=[2026-09-13T22:00:00Z,2026-09-20T22:00:00Z)"),
        ("änderungsdatum:nächste woche", "dateModified=[2026-09-27T22:00:00Z,2026-10-04T22:00:00Z)"),
        ("änderungsdatum:naechste woche", "dateModified=[2026-09-27T22:00:00Z,2026-10-04T22:00:00Z)"),
        ("änderungsdatum:diesen monat", "dateModified=[2026-08-31T22:00:00Z,2026-09-30T22:00:00Z)"),
        ("änderungsdatum:dieser monat", "dateModified=[2026-08-31T22:00:00Z,2026-09-30T22:00:00Z)"),
        ("änderungsdatum:letzten monat", "dateModified=[2026-07-31T22:00:00Z,2026-08-31T22:00:00Z)"),
        ("änderungsdatum:dieses jahr", "dateModified=[2025-12-31T23:00:00Z,2026-12-31T23:00:00Z)"),
        ("änderungsdatum:letztes jahr", "dateModified=[2024-12-31T23:00:00Z,2025-12-31T23:00:00Z)"),
        ("änderungsdatum:vor langer zeit", "dateModified=[-inf,2025-12-31T23:00:00Z)"),
        ("änderungsdatum:\"anfang dieser woche\"", "dateModified=[2026-09-20T22:00:00Z,2026-09-21T22:00:00Z)"),
        ("änderungsdatum:montag", "dateModified=[2026-09-20T22:00:00Z,2026-09-21T22:00:00Z)"),
        ("änderungsdatum:märz", "dateModified=[2026-02-28T23:00:00Z,2026-03-31T22:00:00Z)"),
        ("änderungsdatum:maerz", "dateModified=[2026-02-28T23:00:00Z,2026-03-31T22:00:00Z)"),
        ("änderungsdatum:26.01.2010", "dateModified=[2010-01-25T23:00:00Z,2010-01-26T23:00:00Z)"),
        ("änderungsdatum:26.01.2010 19:00", "dateModified=[2010-01-26T18:00:00Z,2010-01-26T18:01:00Z)"),
        ("änderungsdatum:\"26. Januar 2010\"", "dateModified=[2010-01-25T23:00:00Z,2010-01-26T23:00:00Z)"),
        ("erstellt:heute", "dateCreated=[2026-09-22T22:00:00Z,2026-09-23T22:00:00Z)"),
        ("autor:king", "authors$<\"king\""),
        ("autoren:king", "authors$<\"king\""),
        ("von:alice", "authors|artist|from$<\"alice\""),
        ("an:bob", "to$<\"bob\""),
        ("markierung:rot", "tags|keywords$<\"rot\""),
        ("markierungen:rot", "tags|keywords$<\"rot\""),
        ("schlüsselwörter:x", "keywords|tags$<\"x\""),
        ("schluesselwoerter:x", "keywords|tags$<\"x\""),
        ("bewertung:4 sterne", "rating=4"),
        ("bewertung:nicht bewertet", "rating=unrated"),
        ("ausrichtung:hochformat", "orientation=portrait"),
        ("ausrichtung:querformat", "orientation=landscape"),
        ("hasattachments:ja", "hasAttachments=true"),
        ("länge:sehr kurz", "duration=[0,60)"),
        ("dauer:kurz", "duration=[60,300)"),
        ("inhalt:bericht", "content~=\"bericht\""),
        ("dateiname:bericht", "fileName$<\"bericht\""),
        ("erweiterung:pdf", "extension$<\"pdf\""),
        ("typ:pdf", "type$<\"pdf\""),
        ("ordner:downloads", "folderPath$<\"downloads\""),
        ("pfad:/Users", "path$<\"/Users\""),
        ("zuletztgespeichertvon:anna", "lastSavedBy$<\"anna\""),
        ("höhe:>100", "height>100"),
        ("gpshöhe:>100", "altitude>100"),
        ("rot UND blau", "AND(\"rot\", \"blau\")"),
        ("rot AND blau", "AND(\"rot\", \"blau\")"),
        ("rot ODER blau", "OR(\"rot\", \"blau\")"),
        ("rot NICHT blau", "AND(\"rot\", NOT(\"blau\"))"),
        ("art:NICHT bild", "NOT(kind=kind(picture))"),
        ("System.Size:>1kb", "size>1024"),
    ]

    @Test(arguments: germanGolden)
    func germanAST(_ input: String, _ expected: String) {
        #expect(Self.german.parse(input).description == expected, "\(input)")
    }

    @Test func goldenSuiteSize() {
        #expect(Self.englishGolden.count + Self.germanGolden.count >= 300)
    }

    // MARK: Language rules (SRCH-047)

    @Test(arguments: ["größe:groß", "groesse:gross", "art:=bild", "änderungsdatum:heute", "autor:king", "inhalt:x"])
    func germanKeywordsAreTextWithEnglishUI(_ input: String) {
        guard case .term = Self.english.parse(input) else {
            Issue.record("\(input) should be text with English UI")
            return
        }
    }

    @Test(arguments: [("*.pdf", true), ("*.3mf OR *.stl", true), ("NOT *.pdf", true), ("report", false), ("*.pdf invoice", false), ("content:x", false)])
    func onlyNameAndAttributeQueriesAreAnsweredByAListing(text: String, expected: Bool) {
        #expect(AQSParser(language: .english).parse(text).isAnsweredByListing == expected)
    }

    @Test func undIsAWordWithEnglishUI() {
        #expect(Self.english.parse("rot UND blau") == .and([.term(.init("rot")), .term(.init("UND")), .term(.init("blau"))]))
        #expect(Self.german.parse("rot UND blau") == Self.german.parse("rot AND blau"))
    }

    @Test func englishAndGermanDateKeywordsMeanTheSameInterval() {
        #expect(Self.english.parse("datemodified:this week") == Self.german.parse("änderungsdatum:diese woche"))
        #expect(Self.german.parse("datemodified:this week") == Self.german.parse("änderungsdatum:diese woche"))
    }

    // MARK: Robustness (SRCH-040)

    @Test func neverFailsOnGarbage() {
        let pieces = ["(", ")", "\"", ":", "-", "AND", "OR", "NOT", "[]", "..", "kind:", "size:>", "~", "$", "a", " ", "é", "\u{200E}", "\\", "*"]
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let text = (0..<Int.random(in: 1...12, using: &generator)).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
            _ = Self.english.parse(text)
            _ = Self.german.parse(text)
        }
    }

    @Test func directionalMarksAreIgnored() {
        #expect(Self.english.parse("datemodified:\u{200E}1/1/2024\u{200E}") == Self.english.parse("datemodified:1/1/2024"))
        #expect(Self.english.parse("re\u{200F}port") == Self.english.parse("report"))
    }

    @Test func swappedTermsGiveTheSameSet() {
        guard case .and(let first) = Self.english.parse("budget 2024"), case .and(let second) = Self.english.parse("2024 budget") else {
            Issue.record("expected conjunctions")
            return
        }
        #expect(Set(first) == Set(second))
    }

    // MARK: Refinement (SRCH-107)

    @Test func conjunctiveExtension() {
        let report = Self.english.parse("report")
        let refined = Self.english.parse("report 2024")
        #expect(refined.isConjunctiveExtension(of: report))
        #expect(!report.isConjunctiveExtension(of: refined))
        #expect(!report.isConjunctiveExtension(of: report))
        #expect(Self.english.parse("report 2024 kind:document").isConjunctiveExtension(of: refined))
        #expect(!Self.english.parse("report OR 2024").isConjunctiveExtension(of: report))
        #expect(!Self.english.parse("reports 2024").isConjunctiveExtension(of: report))
        #expect(Self.english.parse("x").isConjunctiveExtension(of: .all))
        #expect(Self.english.parse("2024 report").isConjunctiveExtension(of: report))
    }

    // MARK: Top-level restrictions (QueryEditor support)

    @Test func topLevelRestrictionRanges() {
        let text = "report datemodified:this week -kind:folder (size:large)"
        let result = Self.english.parseDetailed(text, normalizing: false)
        #expect(result.topLevelRestrictions.map { String(text[$0.range]) } == ["datemodified:this week"])
        let group = "author:(john OR joanne) x"
        let groupResult = Self.english.parseDetailed(group, normalizing: false)
        #expect(groupResult.topLevelRestrictions.map { String(group[$0.range]) } == ["author:(john OR joanne)"])
    }

    // MARK: Query helpers

    @Test func evaluatedPropertiesIncludeWhatTheEvaluatorDerives() {
        // orientation:landscape compares the dimensions; lazily loading consumers need them too.
        let orientation = Self.english.parse("orientation:landscape")
        #expect(orientation.evaluatedProperties.isSuperset(of: [.dimensions, .width, .height]))
        #expect(orientation.evaluatedProperties.isSuperset(of: orientation.referencedProperties))
        let date = Self.english.parse("date:today")
        #expect(date.evaluatedProperties.isSuperset(of: [.date, .dateTaken, .mediaCreated, .dateSent]))
        let plain = Self.english.parse("report size:large")
        #expect(plain.evaluatedProperties == plain.referencedProperties)
        #expect(SearchQuery.evaluationDependencies[.width] == [.dimensions])
    }

    @Test func helpers() {
        let query = Self.english.parse("report -draft content:x tags:red")
        #expect(query.restrictsContents)
        #expect(query.positiveTerms.map(\.text) == ["report"])
        #expect(query.referencedProperties == [.tags, .keywords])
        #expect(!Self.english.parse("report").restrictsContents)
        #expect(SearchQuery.Term("*.pdf").hasWildcards)
        #expect(!SearchQuery.Term("*.pdf", isPhrase: true).hasWildcards)
        #expect(SearchQuery.Term("report??.docx").longestLiteralSegment == "report")
        #expect(SearchQuery.Term("IMG_*2024*").longestLiteralSegment == "IMG_")
        #expect(SearchQuery.Term("*").longestLiteralSegment == "")
        #expect(SearchQuery.Term("plain").longestLiteralSegment == "plain")
        let node: QueryNode = .all
        #expect(node == SearchQuery.all)
    }
}
