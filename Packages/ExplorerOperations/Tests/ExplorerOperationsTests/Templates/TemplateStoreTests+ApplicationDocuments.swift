import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension TemplateStoreTests {
    /// OPS-096 and OPS-097: Pages, Numbers and Keynote documents appear in New ▸ only while the
    /// app is installed (the injected lookup), named "New Pages Document.pages" /
    /// „Neues Pages-Dokument.pages“ …, and are created as copies of the app's own blank template.
    /// The apps are fake bundles in a temporary folder.
    @Suite(.timeLimit(.minutes(3)))
    struct ApplicationDocuments {
        /// Fake iWork app bundles: Pages with a package template, Numbers with a single-file
        /// template, Keynote with themes.
        struct Applications {
            let directory: TemporaryDirectory
            let pages: URL
            let numbers: URL
            let keynote: URL

            init() throws {
                directory = try TemporaryDirectory(prefix: "MacExplorerFakeApps")
                pages = try directory.createFolder("Pages.app")
                try directory.createFile("Pages.app/Contents/Resources/Templates/Blank.template/Index/Document.iwa", contents: "pages blank")
                try directory.createFile("Pages.app/Contents/Resources/Templates/Blank.template/Metadata/Properties.plist", contents: "<plist/>")
                try directory.createFile("Pages.app/Contents/Resources/Templates/Letters/Classic Letter.template/Index/Document.iwa", contents: "letter")
                try directory.createFile("Pages.app/Contents/Resources/Templates/Blank Portrait.template/Index/Document.iwa", contents: "portrait")
                numbers = try directory.createFolder("Numbers.app")
                try directory.createFile("Numbers.app/Contents/Resources/Templates/Basic/Blank.nmbtemplate", contents: "numbers blank")
                try directory.createFile("Numbers.app/Contents/Resources/Templates/Basic/Checklist.nmbtemplate", contents: "checklist")
                keynote = try directory.createFolder("Keynote.app")
                try directory.createFile("Keynote.app/Contents/Resources/Themes/White.kth", contents: "white")
                try directory.createFile("Keynote.app/Contents/Resources/Themes/Basic White.kth", contents: "basic white")
                try directory.createFile("Keynote.app/Contents/Resources/Themes/Gradient.kth", contents: "gradient")
            }

            var all: StaticApplicationLookup {
                StaticApplicationLookup(installed: [], locations: [
                    "com.apple.iWork.Pages": pages, "com.apple.iWork.Numbers": numbers, "com.apple.iWork.Keynote": keynote,
                ])
            }
        }

        @Test func theEntriesAppearOnlyWhileTheAppIsInstalled() async throws {
            let apps = try Applications()
            let directory = try TemporaryDirectory()
            let store = TemplateStore(folder: directory.url("Templates"), applications: apps.all)
            let english = try await LocalizationOverride.withLanguage("en") { try await store.templates() }
            #expect(english.map(\.menuTitle) == [
                "Bitmap Image", "Compressed (zipped) Folder", "Keynote Presentation", "Markdown Document", "Numbers Spreadsheet",
                "Pages Document", "Rich Text Document", "Text Document",
            ])
            let german = try await LocalizationOverride.withLanguage("de") { try await store.templates() }
            #expect(german.map(\.menuTitle) == [
                "Bitmapbild", "Keynote-Präsentation", "Markdown-Dokument", "Numbers-Tabelle", "Pages-Dokument", "RTF-Dokument",
                "Textdokument", "ZIP-komprimierter Ordner",
            ])
            let pages = try #require(english.first { $0.id == "app.pagesDocument" })
            #expect(pages.commandID == .fileNewFromTemplate)
            #expect(!pages.isFolder)
            #expect(pages.baseNameLength == "New Pages Document".count)

            // Absent apps offer nothing, also when Launch Services says "installed" without a bundle.
            let none = TemplateStore(folder: directory.url("Templates"), applications: StaticApplicationLookup(installed: ["com.apple.iWork.Pages"]))
            let titles = try await LocalizationOverride.withLanguage("en") { try await none.templates() }.map(\.menuTitle)
            #expect(!titles.contains("Pages Document"))
            #expect(!titles.contains("Numbers Spreadsheet"))
            #expect(!titles.contains("Keynote Presentation"))
            // An app bundle without a blank template offers nothing either.
            let empty = try apps.directory.createFolder("Empty/Pages.app/Contents/Resources/Templates")
            let bare = TemplateStore(folder: directory.url("Templates"), applications: StaticApplicationLookup(
                installed: [], locations: ["com.apple.iWork.Pages": empty.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()]
            ))
            #expect(try await bare.templates().allSatisfy { $0.id != "app.pagesDocument" })
        }

        @Test func defaultNamesInEnglishAndGerman() throws {
            let blank = URL(filePath: "/Applications/Pages.app/Contents/Resources/Templates/Blank.template")
            let expected: [(ApplicationDocumentTemplate, String, String)] = [
                (.pagesDocument, "New Pages Document.pages", "Neues Pages-Dokument.pages"),
                (.numbersSpreadsheet, "New Numbers Spreadsheet.numbers", "Neue Numbers-Tabelle.numbers"),
                (.keynotePresentation, "New Keynote Presentation.key", "Neue Keynote-Präsentation.key"),
            ]
            for (type, english, german) in expected {
                #expect(LocalizationOverride.withLanguage("en") { type.template(copying: blank).defaultName } == english)
                #expect(LocalizationOverride.withLanguage("de") { type.template(copying: blank).defaultName } == german)
            }
            #expect(Set(expected.map(\.0)) == Set(ApplicationDocumentTemplate.allCases))
            #expect(ApplicationDocumentTemplate.pagesDocument.bundleIdentifier == "com.apple.iWork.Pages")
            #expect(ApplicationDocumentTemplate.numbersSpreadsheet.bundleIdentifier == "com.apple.iWork.Numbers")
            #expect(ApplicationDocumentTemplate.keynotePresentation.bundleIdentifier == "com.apple.iWork.Keynote")
        }

        @Test func theAppsOwnBlankTemplateIsChosen() throws {
            let apps = try Applications()
            #expect(ApplicationDocumentTemplate.pagesDocument.blankTemplate(inApplication: apps.pages)?.lastPathComponent == "Blank.template")
            #expect(ApplicationDocumentTemplate.numbersSpreadsheet.blankTemplate(inApplication: apps.numbers)?.lastPathComponent == "Blank.nmbtemplate")
            #expect(ApplicationDocumentTemplate.keynotePresentation.blankTemplate(inApplication: apps.keynote)?.lastPathComponent == "Basic White.kth")
            // A Pages bundle is not a Numbers bundle.
            #expect(ApplicationDocumentTemplate.numbersSpreadsheet.blankTemplate(inApplication: apps.pages) == nil)
            // Names are matched without case, spaces and sort prefixes.
            #expect(ApplicationDocumentTemplate.comparableName("01_BasicWhite") == "basicwhite")
            #expect(ApplicationDocumentTemplate.comparableName("Basic White") == "basicwhite")
            #expect(ApplicationDocumentTemplate.comparableName("Blank Portrait") != ApplicationDocumentTemplate.comparableName("Blank"))
            let prefixed = try apps.directory.createFolder("Prefixed/Keynote.app")
            try apps.directory.createFile("Prefixed/Keynote.app/Contents/Resources/Themes/Standard/01_BasicWhite.kth", contents: "white")
            try apps.directory.createFile("Prefixed/Keynote.app/Contents/Resources/Themes/Standard/02_Gradient.kth", contents: "gradient")
            #expect(ApplicationDocumentTemplate.keynotePresentation.blankTemplate(inApplication: prefixed)?.lastPathComponent == "01_BasicWhite.kth")
        }

        @Test func newDocumentsAreCopiesOfTheBlankTemplate() async throws {
            let apps = try Applications()
            let directory = try TemporaryDirectory()
            let store = TemplateStore(folder: directory.url("Templates"), applications: apps.all)
            let templates = try await LocalizationOverride.withLanguage("en") { try await store.templates() }
            let target = try directory.createFolder("Documents")
            // Pages: the template is a package; the new document is a package with the same contents.
            let pages = try #require(templates.first { $0.id == "app.pagesDocument" })
            let first = try #require(try await NewItemJob(template: pages, destination: target).run(in: WriterTestContext()).createdItems.first)
            #expect(first.lastPathComponent == "New Pages Document.pages")
            #expect(try String(contentsOf: first.appending(path: "Index/Document.iwa"), encoding: .utf8) == "pages blank")
            #expect(FileManager.default.fileExists(atPath: first.appending(path: "Metadata/Properties.plist").path))
            let second = try #require(try await NewItemJob(template: pages, destination: target).run(in: WriterTestContext()).createdItems.first)
            #expect(second.lastPathComponent == "New Pages Document (2).pages")
            // Numbers: a single-file template.
            let numbers = try #require(templates.first { $0.id == "app.numbersSpreadsheet" })
            let sheet = try #require(try await NewItemJob(template: numbers, destination: target).run(in: WriterTestContext()).createdItems.first)
            #expect(sheet.lastPathComponent == "New Numbers Spreadsheet.numbers")
            #expect(try String(contentsOf: sheet, encoding: .utf8) == "numbers blank")
            // Keynote, in German.
            let german = try await LocalizationOverride.withLanguage("de") { try await store.templates() }
            let keynote = try #require(german.first { $0.id == "app.keynotePresentation" })
            let presentation = try #require(try await NewItemJob(template: keynote, destination: target).run(in: WriterTestContext()).createdItems.first)
            #expect(presentation.lastPathComponent == "Neue Keynote-Präsentation.key")
            #expect(try String(contentsOf: presentation, encoding: .utf8) == "basic white")
            // The app bundle is untouched.
            #expect(try String(contentsOf: apps.pages.appending(path: "Contents/Resources/Templates/Blank.template/Index/Document.iwa"), encoding: .utf8) == "pages blank")
        }
    }
}
