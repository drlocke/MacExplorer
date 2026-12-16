import AppKit
import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import ImageIO
import Synchronization
import Testing
@testable import ExplorerOperations

/// New ▸ templates (OPS-096, OPS-097, OPS-098, D-44): menu contents and order, the built-in
/// file contents, default names in English and German, numbering, user templates and folder
/// templates, the Office documents of installed apps, and the Templates folder watcher.
@Suite(.timeLimit(.minutes(3)))
struct TemplateStoreTests {
    static let noOffice = StaticApplicationLookup(installed: [])
    static let allOffice = StaticApplicationLookup(installed: ["com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint"])

    func store(_ directory: TemporaryDirectory, applications: StaticApplicationLookup = noOffice) -> TemplateStore {
        TemplateStore(folder: directory.url("Templates"), applications: applications)
    }

    /// Creates an item from `template` in `folder` and returns the new item.
    @discardableResult
    func create(_ template: NewItemTemplate, in folder: URL, style: NameGenerator.Style = .windows,
                context: WriterTestContext = WriterTestContext()) async throws -> URL {
        let outcome = try await NewItemJob(template: template, destination: folder, namingStyle: style).run(in: context)
        return try #require(outcome.createdItems.first)
    }

    func builtIn(_ type: NewItemTemplate.BuiltIn, _ language: String) -> NewItemTemplate {
        LocalizationOverride.withLanguage(language) { NewItemTemplate.builtIn(type) }
    }

    // MARK: Menu

    @Test func builtInsAreSortedByTitleInEachLanguage() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        let english = try await LocalizationOverride.withLanguage("en") { try await store.templates() }
        #expect(english.map(\.menuTitle) == ["Bitmap Image", "Compressed (zipped) Folder", "Markdown Document", "Rich Text Document", "Text Document"])
        let german = try await LocalizationOverride.withLanguage("de") { try await store.templates() }
        #expect(german.map(\.menuTitle) == ["Bitmapbild", "Markdown-Dokument", "RTF-Dokument", "Textdokument", "ZIP-komprimierter Ordner"])
        #expect(german.allSatisfy { !$0.isFolder })
    }

    @Test func officeEntriesAppearOnlyWhileTheirAppIsInstalled() async throws {
        let directory = try TemporaryDirectory()
        let wordOnly = TemplateStore(folder: directory.url("Templates"), applications: StaticApplicationLookup(installed: ["com.microsoft.Word"]))
        let titles = try await LocalizationOverride.withLanguage("en") { try await wordOnly.templates() }.map(\.menuTitle)
        #expect(titles.contains("Microsoft Word Document"))
        #expect(!titles.contains("Microsoft Excel Worksheet"))
        #expect(!titles.contains("Microsoft PowerPoint Presentation"))
        let all = try await LocalizationOverride.withLanguage("de") { try await store(directory, applications: Self.allOffice).templates() }
        #expect(all.map(\.menuTitle) == [
            "Bitmapbild", "Markdown-Dokument", "Microsoft Excel-Arbeitsblatt", "Microsoft PowerPoint-Präsentation", "Microsoft Word-Dokument",
            "RTF-Dokument", "Textdokument", "ZIP-komprimierter Ordner",
        ])
        #expect(store(directory).availableBuiltIns() == [.textDocument, .richTextDocument, .markdownDocument, .bitmapImage, .compressedFolder])
        #expect(NewItemTemplate.BuiltIn.wordDocument.requiredApplication == "com.microsoft.Word")
        #expect(NewItemTemplate.BuiltIn.textDocument.requiredApplication == nil)
    }

    @Test func theWorkspaceLookupFindsInstalledApps() {
        let lookup = WorkspaceApplicationLookup()
        #expect(lookup.isInstalled(bundleIdentifier: "com.apple.finder"))
        #expect(!lookup.isInstalled(bundleIdentifier: "de.macexplorer.tests.no-such-app"))
    }

    @Test func entriesUseTheirCommands() {
        #expect(NewItemTemplate.BuiltIn.textDocument.commandID == .fileNewTextDocument)
        #expect(NewItemTemplate.BuiltIn.richTextDocument.commandID == .fileNewRichTextDocument)
        #expect(NewItemTemplate.BuiltIn.bitmapImage.commandID == .fileNewBitmapImage)
        #expect(NewItemTemplate.BuiltIn.compressedFolder.commandID == .fileNewCompressedFolder)
        #expect(NewItemTemplate.BuiltIn.markdownDocument.commandID == .fileNewFromTemplate)
        #expect(NewItemTemplate.BuiltIn.wordDocument.commandID == .fileNewFromTemplate)
        #expect(NewItemTemplate.user(URL(fileURLWithPath: "/t/Invoice.docx"), isFolder: false).commandID == .fileNewFromTemplate)
    }

    // MARK: Default names (OPS-097)

    @Test func defaultNamesInEnglishAndGerman() {
        let expected: [(NewItemTemplate.BuiltIn, String, String)] = [
            (.textDocument, "New Text Document.txt", "Neues Textdokument.txt"),
            (.richTextDocument, "New Rich Text Document.rtf", "Neues RTF-Dokument.rtf"),
            (.markdownDocument, "New Markdown Document.md", "Neues Markdown-Dokument.md"),
            (.bitmapImage, "New Bitmap Image.bmp", "Neues Bitmapbild.bmp"),
            (.compressedFolder, "New Compressed (zipped) Folder.zip", "Neuer ZIP-komprimierter Ordner.zip"),
            (.wordDocument, "New Microsoft Word Document.docx", "Neues Microsoft Word-Dokument.docx"),
            (.excelWorksheet, "New Microsoft Excel Worksheet.xlsx", "Neues Microsoft Excel-Arbeitsblatt.xlsx"),
            (.powerPointPresentation, "New Microsoft PowerPoint Presentation.pptx", "Neue Microsoft PowerPoint-Präsentation.pptx"),
        ]
        for (type, english, german) in expected {
            #expect(builtIn(type, "en").defaultName == english)
            #expect(builtIn(type, "de").defaultName == german)
        }
        #expect(Set(expected.map(\.0)) == Set(NewItemTemplate.BuiltIn.allCases))
    }

    @Test func secondCreationsAreNumberedInBothStyles() async throws {
        let directory = try TemporaryDirectory()
        let folder = directory.url("")
        let english = builtIn(.textDocument, "en")
        #expect(try await create(english, in: folder).lastPathComponent == "New Text Document.txt")
        #expect(try await create(english, in: folder).lastPathComponent == "New Text Document (2).txt")
        #expect(try await create(english, in: folder).lastPathComponent == "New Text Document (3).txt")
        #expect(try await create(english, in: folder, style: .finder).lastPathComponent == "New Text Document 2.txt")
        let german = builtIn(.textDocument, "de")
        #expect(try await create(german, in: folder).lastPathComponent == "Neues Textdokument.txt")
        #expect(try await create(german, in: folder).lastPathComponent == "Neues Textdokument (2).txt")
        let zip = builtIn(.compressedFolder, "de")
        #expect(try await create(zip, in: folder).lastPathComponent == "Neuer ZIP-komprimierter Ordner.zip")
        #expect(try await create(zip, in: folder).lastPathComponent == "Neuer ZIP-komprimierter Ordner (2).zip")
        // Nothing but the published items is left behind.
        #expect(try directory.listing().allSatisfy { !WriterTemporaryNames.isTemporaryName($0) })
    }

    @Test func renameModeSelectsTheBaseName() {
        let text = builtIn(.textDocument, "en")
        #expect(text.baseNameLength == "New Text Document".count)
        let folder = NewItemTemplate.user(URL(fileURLWithPath: "/t/Project v1.2"), isFolder: true)
        #expect(folder.baseNameLength == "Project v1.2".count)
        #expect(folder.menuTitle == "Project v1.2")
        let invoice = NewItemTemplate.user(URL(fileURLWithPath: "/t/Invoice.docx"), isFolder: false)
        #expect(invoice.menuTitle == "Invoice")
        #expect(invoice.defaultName == "Invoice.docx")
        #expect(invoice.baseNameLength == "Invoice".count)
    }

    // MARK: Built-in contents (OPS-096)

    @Test func textAndMarkdownDocumentsAreEmpty() async throws {
        let directory = try TemporaryDirectory()
        for type in [NewItemTemplate.BuiltIn.textDocument, .markdownDocument] {
            let item = try await create(builtIn(type, "en"), in: directory.url(""))
            #expect(try Data(contentsOf: item).isEmpty)
            #expect(item.pathExtension == type.pathExtension)
        }
    }

    @Test func theBitmapIsAValidOneByOneWhiteImage() async throws {
        let directory = try TemporaryDirectory()
        let item = try await create(builtIn(.bitmapImage, "en"), in: directory.url(""))
        let data = try Data(contentsOf: item)
        #expect(data.count == 58)
        #expect(data.prefix(2) == Data("BM".utf8))
        let source = try #require(CGImageSourceCreateWithURL(item as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1)
        #expect(image.height == 1)
        let bitmap = NSBitmapImageRep(cgImage: image)
        let color = try #require(bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.99 && color.greenComponent > 0.99 && color.blueComponent > 0.99)
    }

    @Test func theCompressedFolderIsTheEmpty22ByteZip() async throws {
        let directory = try TemporaryDirectory()
        let item = try await create(builtIn(.compressedFolder, "en"), in: directory.url(""))
        let data = try Data(contentsOf: item)
        #expect(data.count == 22)
        #expect(data == ZipFormat.emptyArchive)
        let info = try runTool("/usr/bin/zipinfo", [item.path])
        #expect(info.output.contains("number of entries: 0"))
        #expect(try archiveEntries(item).isEmpty)
    }

    @Test func theRichTextDocumentIsReadableRTF() async throws {
        let directory = try TemporaryDirectory()
        let item = try await create(builtIn(.richTextDocument, "en"), in: directory.url(""))
        let text = try NSAttributedString(url: item, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        #expect(text.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(String(decoding: try Data(contentsOf: item), as: UTF8.self).hasPrefix("{\\rtf1"))
    }

    // MARK: Office documents

    /// Checks an OOXML package: every part is well-formed XML, every part has a content type,
    /// every relationship target exists, and `[Content_Types].xml` is the first entry.
    func verifyPackage(_ item: URL, mainPart: String) throws {
        let test = try runTool("/usr/bin/unzip", ["-tqq", item.path])
        #expect(test.status == 0, "\(test.error)")
        let names = try archiveEntries(item)
        #expect(names.first == "[Content_Types].xml")
        #expect(names.contains(mainPart))
        let extract = try TemporaryDirectory()
        _ = try runTool("/usr/bin/unzip", ["-qq", item.path, "-d", extract.url.path])
        let contentTypes = try XMLDocument(contentsOf: extract.url("[Content_Types].xml"))
        let overrides = try contentTypes.nodes(forXPath: "//*[local-name()='Override']/@PartName").compactMap(\.stringValue)
        for name in names {
            let url = extract.url(name)
            let document = try XMLDocument(contentsOf: url)
            #expect(document.rootElement() != nil, "\(name)")
            if !name.hasSuffix(".rels"), name != "[Content_Types].xml" {
                #expect(overrides.contains("/" + name), "\(name) has no content type")
            }
            guard name.hasSuffix(".rels") else { continue }
            let base = name.hasPrefix("_rels/") ? extract.url("") : url.deletingLastPathComponent().deletingLastPathComponent()
            for target in try document.nodes(forXPath: "//*[local-name()='Relationship']/@Target").compactMap(\.stringValue) {
                let resolved = base.appending(path: target).standardizedFileURL
                #expect(FileManager.default.fileExists(atPath: resolved.path), "\(name) → \(target)")
            }
        }
    }

    @Test func theWordDocumentIsAValidEmptyDocument() async throws {
        let directory = try TemporaryDirectory()
        let item = try await create(builtIn(.wordDocument, "en"), in: directory.url(""))
        #expect(item.lastPathComponent == "New Microsoft Word Document.docx")
        try verifyPackage(item, mainPart: "word/document.xml")
        // The system's own OOXML reader opens it.
        let text = try runTool("/usr/bin/textutil", ["-convert", "txt", "-stdout", item.path])
        #expect(text.status == 0, "\(text.error)")
        #expect(text.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let attributed = try NSAttributedString(url: item, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil)
        #expect(attributed.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test func wordPagesFollowTheLocalesMeasurementSystem() {
        #expect(OfficeTemplates.pageSetup(locale: Locale(identifier: "en_US")).contains(#"w:w="12240""#))
        #expect(OfficeTemplates.pageSetup(locale: Locale(identifier: "de_DE")).contains(#"w:w="11906""#))
    }

    @Test func theExcelWorkbookHasOneLocalizedEmptySheet() async throws {
        let directory = try TemporaryDirectory()
        let english = try await LocalizationOverride.withLanguage("en") { try await create(builtIn(.excelWorksheet, "en"), in: directory.url("")) }
        try verifyPackage(english, mainPart: "xl/workbook.xml")
        let german = try await LocalizationOverride.withLanguage("de") { try await create(builtIn(.excelWorksheet, "de"), in: directory.url("")) }
        #expect(german.lastPathComponent == "Neues Microsoft Excel-Arbeitsblatt.xlsx")
        for (item, sheet) in [(english, "Sheet1"), (german, "Tabelle1")] {
            let workbook = try runTool("/usr/bin/unzip", ["-p", item.path, "xl/workbook.xml"]).output
            let document = try XMLDocument(xmlString: workbook)
            let names = try document.nodes(forXPath: "//*[local-name()='sheet']/@name").compactMap(\.stringValue)
            #expect(names == [sheet])
        }
    }

    @Test func thePowerPointPresentationHasAMasterLayoutAndTheme() async throws {
        let directory = try TemporaryDirectory()
        let item = try await create(builtIn(.powerPointPresentation, "en"), in: directory.url(""))
        try verifyPackage(item, mainPart: "ppt/presentation.xml")
        let names = try archiveEntries(item)
        #expect(names.contains("ppt/slideMasters/slideMaster1.xml"))
        #expect(names.contains("ppt/slideLayouts/slideLayout1.xml"))
        #expect(names.contains("ppt/theme/theme1.xml"))
        let theme = try XMLDocument(xmlString: try runTool("/usr/bin/unzip", ["-p", item.path, "ppt/theme/theme1.xml"]).output)
        #expect(try theme.nodes(forXPath: "//*[local-name()='fillStyleLst']/*").count == 3)
        #expect(try theme.nodes(forXPath: "//*[local-name()='clrScheme']/*").count == 12)
    }

    @Test func contentsAreAvailableForJobsThatWriteData() throws {
        #expect(try NewItemTemplate.BuiltIn.textDocument.contents().isEmpty)
        #expect(try NewItemTemplate.BuiltIn.bitmapImage.contents() == TemplateContents.whiteBitmap)
        #expect(try NewItemTemplate.BuiltIn.compressedFolder.contents() == ZipFormat.emptyArchive)
        #expect(try NewItemTemplate.BuiltIn.richTextDocument.contents() == Data(TemplateContents.minimalRTF.utf8))
        for type in [NewItemTemplate.BuiltIn.wordDocument, .excelWorksheet, .powerPointPresentation] {
            let data = try type.contents()
            #expect(data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]), "\(type)")
            let directory = try TemporaryDirectory()
            let file = try directory.createFile("blank." + type.pathExtension, data: data)
            #expect(try runTool("/usr/bin/unzip", ["-tqq", file.path]).status == 0)
        }
    }

    @Test func officeTemplatesEscapeAttributeText() {
        #expect(OfficeTemplates.xmlEscaped(#"A&B <"C">"#) == "A&amp;B &lt;&quot;C&quot;&gt;")
    }

    // MARK: User templates (OPS-098)

    @Test func aUserTemplateAppearsAndIsCopiedUnderItsName() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        #expect(try await store.templates().allSatisfy { if case .builtIn = $0.source { true } else { false } })
        _ = try await store.ensureFolderExists()
        let contents = Data("invoice template".utf8)
        _ = try directory.createFile("Templates/Invoice.docx", data: contents)
        let templates = try await LocalizationOverride.withLanguage("en") { try await store.templates() }
        let invoice = try #require(templates.first { $0.menuTitle == "Invoice" })
        #expect(templates.map(\.menuTitle).firstIndex(of: "Invoice")! > templates.map(\.menuTitle).firstIndex(of: "Compressed (zipped) Folder")!)
        #expect(templates.map(\.menuTitle).firstIndex(of: "Invoice")! < templates.map(\.menuTitle).firstIndex(of: "Markdown Document")!)
        let target = try directory.createFolder("Target")
        let first = try await create(invoice, in: target)
        #expect(first.lastPathComponent == "Invoice.docx")
        #expect(try Data(contentsOf: first) == contents)
        let second = try await create(invoice, in: target)
        #expect(second.lastPathComponent == "Invoice (2).docx")
    }

    @Test func folderTemplatesAreCopiedRecursively() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        try directory.createTree(["Templates/Project/README.md": "readme", "Templates/Project/src/main.swift": "print(1)"])
        _ = try directory.createFolder("Templates/Project/empty")
        let template = try #require(try await store.templates().first { $0.menuTitle == "Project" })
        #expect(template.isFolder)
        let target = try directory.createFolder("Work")
        let copy = try await create(template, in: target)
        #expect(copy.lastPathComponent == "Project")
        #expect(try String(contentsOf: copy.appending(path: "src/main.swift"), encoding: .utf8) == "print(1)")
        #expect(try String(contentsOf: copy.appending(path: "README.md"), encoding: .utf8) == "readme")
        #expect(directory.exists("Work/Project/empty"))
        #expect(try await create(template, in: target).lastPathComponent == "Project (2)")
    }

    @Test func hiddenItemsAreIgnoredAndLinksAreFollowed() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        _ = try directory.createFile("Templates/.DS_Store", contents: "x")
        _ = try directory.createFile("Templates/.secret.txt", contents: "x")
        _ = try directory.createFile("Templates/Flagged.txt", contents: "x")
        try directory.setHidden("Templates/Flagged.txt")
        _ = try directory.createFile("Elsewhere/Letter.rtf", contents: "{\\rtf1 hello}")
        _ = try directory.createSymlink("Templates/Letter.rtf", to: directory.url("Elsewhere/Letter.rtf").path)
        let user = try await store.templates().filter { if case .user = $0.source { true } else { false } }
        #expect(user.map(\.menuTitle) == ["Letter"])
        let copy = try await create(try #require(user.first), in: try directory.createFolder("Out"))
        #expect(!WriterPOSIX.isSymbolicLink(try WriterPOSIX.linkStatus(copy)))
        #expect(try String(contentsOf: copy, encoding: .utf8) == "{\\rtf1 hello}")
    }

    @Test func aCopiedTemplateIsANewUnquarantinedItem() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        let old = Date(timeIntervalSince1970: 1_000_000_000)
        let source = try directory.createFile("Templates/Old.txt", contents: "old", modified: old)
        try WriterXattr.set("com.apple.quarantine", Data("0081;00000000;Safari;".utf8), on: source)
        let template = try #require(try await store.templates().first { $0.menuTitle == "Old" })
        let before = Date().addingTimeInterval(-5)
        let copy = try await create(template, in: try directory.createFolder("Out"))
        let values = try copy.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        #expect(try #require(values.contentModificationDate) > before)
        #expect(try #require(values.creationDate) > before)
        #expect(try WriterXattr.get("com.apple.quarantine", of: copy) == nil)
        #expect(try WriterPOSIX.flags(copy) & UInt32(UF_HIDDEN) == 0)
    }

    @Test func theTemplatesFolderIsCreatedOnFirstUse() async throws {
        let directory = try TemporaryDirectory()
        let support = directory.url("Application Support")
        let folder = TemplateStore.defaultFolder(applicationSupport: support)
        #expect(folder.path.hasSuffix("Application Support/MacExplorer/Templates"))
        let store = TemplateStore(folder: folder, applications: Self.noOffice)
        #expect(try await store.templates().count == 5)
        #expect(!directory.exists("Application Support/MacExplorer/Templates"))
        #expect(try await store.ensureFolderExists() == folder)
        #expect(directory.exists("Application Support/MacExplorer/Templates"))
        #expect(try await store.ensureFolderExists() == folder)
    }

    @Test func theMenuUpdatesWhenTheFolderChanges() async throws {
        let directory = try TemporaryDirectory()
        let store = store(directory)
        let events = TemplateEventCounter()
        let task = Task {
            for await _ in store.changes() { events.increment() }
        }
        defer { task.cancel() }
        // The watcher is armed asynchronously; creating the folder is noticed through its parent.
        try await Task.sleep(for: .milliseconds(200))
        _ = try await store.ensureFolderExists()
        try await eventually("folder creation") { events.value >= 1 }
        // Adding an item is noticed through the folder itself.
        try await Task.sleep(for: .milliseconds(100))
        let seen = events.value
        _ = try directory.createFile("Templates/Agenda.txt", contents: "a")
        try await eventually("new template") { events.value > seen }
        #expect(try await store.templates().contains { $0.menuTitle == "Agenda" })
    }

    // MARK: Job behaviour

    @Test func theNewItemIsUndoableAndReported() async throws {
        let directory = try TemporaryDirectory()
        let context = WriterTestContext()
        let job = NewItemJob(template: builtIn(.textDocument, "en"), destination: directory.url(""))
        #expect(job.kind == .newDocument)
        #expect(job.involvedVolumeURLs == [directory.url("")])
        #expect(job.initialProgress.currentItemName == "New Text Document.txt")
        let outcome = try await job.run(in: context)
        let item = try #require(outcome.createdItems.first)
        let undo = try #require(outcome.undo)
        #expect(undo.kind == .newDocument)
        #expect(undo.items.count == 1)
        guard case .path(let state) = undo.items[0].after else { Issue.record("no state"); return }
        #expect(state.path == item.path)
        #expect(context.reports.last?.phase == .finished)
        #expect(context.reports.allSatisfy { $0.id == context.jobID })
        #expect(store(directory).makeJob(builtIn(.textDocument, "en"), in: directory.url("")).destination == directory.url(""))
    }

    @Test func anUnwritableFolderAsksAndLeavesNothingBehind() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("ReadOnly")
        try directory.setPermissions("ReadOnly", 0o555)
        defer { try? directory.setPermissions("ReadOnly", 0o755) }
        let context = WriterTestContext(recovery: { _ in .skip })
        let outcome = try await NewItemJob(template: builtIn(.textDocument, "en"), destination: folder).run(in: context)
        #expect(outcome.createdItems.isEmpty)
        #expect(outcome.failures.first?.error.kind == .accessDenied)
        #expect(context.failures.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func cancellingBeforeTheStartCreatesNothing() async throws {
        let directory = try TemporaryDirectory()
        let context = WriterTestContext(cancelAfterCheckpoints: 0)
        let outcome = try await NewItemJob(template: builtIn(.textDocument, "en"), destination: directory.url("")).run(in: context)
        #expect(outcome.wasCancelled)
        #expect(outcome.createdItems.isEmpty)
        #expect(context.reports.last?.phase == .cancelled)
        #expect(try directory.listing().isEmpty)
    }
}

/// A thread-safe event counter for the Templates folder watcher test.
private final class TemplateEventCounter: Sendable {
    private let count = Mutex(0)

    var value: Int { count.withLock { $0 } }

    func increment() { count.withLock { $0 += 1 } }
}
