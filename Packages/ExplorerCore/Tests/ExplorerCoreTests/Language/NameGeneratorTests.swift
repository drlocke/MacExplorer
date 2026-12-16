import Foundation
import Testing
@testable import ExplorerCore

/// Copy, keep-both, new-item and alias names (OPS-005, OPS-006, OPS-061, OPS-091, OPS-095,
/// OPS-105, D-11) in English and German, Windows and Finder style.
@Suite("Name generator", .timeLimit(.minutes(3)))
struct NameGeneratorTests {
    let windows = NameGenerator(style: .windows)
    let finder = NameGenerator(style: .finder)

    func taken(_ names: [String]) -> (String) -> Bool {
        let set = Set(names.map { $0.lowercased() })
        return { set.contains($0.lowercased()) }
    }

    // MARK: Splitting

    @Test func splittingRules() {
        #expect(NameGenerator.split("archive.tar.gz", isFolder: false) == ("archive.tar", "gz"))
        #expect(NameGenerator.split("README", isFolder: false) == ("README", nil))
        #expect(NameGenerator.split(".gitignore", isFolder: false) == (".gitignore", nil))
        #expect(NameGenerator.split("v1.2", isFolder: true) == ("v1.2", nil))
        #expect(NameGenerator.split("name.", isFolder: false) == ("name.", nil))
        #expect(NameGenerator.split("Report.final.docx", isFolder: false) == ("Report.final", "docx"))
        #expect(NameGenerator.split(".env.local", isFolder: false) == (".env", "local"))
    }

    @Test func archiveBaseNames() {
        #expect(NameGenerator.archiveBaseName("photos.tar.gz") == "photos")
        #expect(NameGenerator.archiveBaseName("photos.TAR.BZ2") == "photos")
        #expect(NameGenerator.archiveBaseName("backup.tar.xz") == "backup")
        #expect(NameGenerator.archiveBaseName("backup.tar.zst") == "backup")
        #expect(NameGenerator.archiveBaseName("data.zip") == "data")
        #expect(NameGenerator.archiveBaseName("data.v2.7z") == "data.v2")
        #expect(NameGenerator.archiveBaseName("README") == "README")
        #expect(NameGenerator.archiveBaseName(".tar.gz") == ".tar")
        LocalizationOverride.withLanguage("en") {
            let folder = NameGenerator().newItemName(NameGenerator.archiveBaseName("photos.tar.gz"), isFolder: true, exists: taken(["photos"]))
            #expect(folder == "photos (2)")
        }
    }

    // MARK: Copies (OPS-006)

    @Test func windowsCopiesInEnglish() {
        LocalizationOverride.withLanguage("en") {
            #expect(windows.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report - Copy.docx")
            #expect(windows.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 2) == "Report - Copy (2).docx")
            #expect(windows.candidate(for: "archive.tar.gz", isFolder: false, strategy: .copySuffix, attempt: 1) == "archive.tar - Copy.gz")
            #expect(windows.candidate(for: "README", isFolder: false, strategy: .copySuffix, attempt: 1) == "README - Copy")
            #expect(windows.candidate(for: ".gitignore", isFolder: false, strategy: .copySuffix, attempt: 1) == ".gitignore - Copy")
            #expect(windows.candidate(for: "v1.2", isFolder: true, strategy: .copySuffix, attempt: 1) == "v1.2 - Copy")
            #expect(windows.candidate(for: "Photos", isFolder: true, strategy: .copySuffix, attempt: 1) == "Photos - Copy")
            #expect(windows.candidate(for: "Report - Copy.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report - Copy - Copy.docx")
            #expect(windows.candidate(for: "Safari.app", isFolder: false, strategy: .copySuffix, attempt: 1) == "Safari - Copy.app")
        }
    }

    @Test func lowestFreeNumber() {
        LocalizationOverride.withLanguage("en") {
            let existing = taken(["Report.docx", "Report - Copy.docx", "Report - Copy (2).docx"])
            #expect(windows.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: existing) == "Report - Copy (3).docx")
            let gap = taken(["Report.docx", "Report - Copy.docx", "Report - Copy (3).docx"])
            #expect(windows.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: gap) == "Report - Copy (2).docx")
            let onlyNumbered = taken(["Report.docx", "Report - Copy (2).docx"])
            #expect(windows.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: onlyNumbered) == "Report - Copy.docx")
            let caseInsensitive = taken(["report.docx", "report - copy.docx"])
            #expect(windows.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: caseInsensitive) == "Report - Copy (2).docx")
        }
    }

    @Test func threeCopiesInARow() {
        LocalizationOverride.withLanguage("en") {
            var existing = ["Report.docx"]
            for _ in 0..<3 {
                existing.append(windows.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: taken(existing)))
            }
            #expect(Array(existing.dropFirst()) == ["Report - Copy.docx", "Report - Copy (2).docx", "Report - Copy (3).docx"])
        }
    }

    @Test func germanCopies() {
        LocalizationOverride.withLanguage("de") {
            #expect(windows.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report - Kopie.docx")
            #expect(windows.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 2) == "Report - Kopie (2).docx")
            #expect(finder.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report Kopie.docx")
            #expect(finder.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 2) == "Report Kopie 2.docx")
        }
    }

    @Test func finderCopiesInEnglish() {
        LocalizationOverride.withLanguage("en") {
            #expect(finder.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report copy.docx")
            #expect(finder.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 2) == "Report copy 2.docx")
            #expect(finder.uniqueName(for: "Report.docx", isFolder: false, strategy: .copySuffix, exists: taken(["Report copy.docx"])) == "Report copy 2.docx")
        }
    }

    @Test func otherLanguagesFallBackToEnglish() {
        LocalizationOverride.withLanguage("fr") {
            #expect(windows.candidate(for: "Report.docx", isFolder: false, strategy: .copySuffix, attempt: 1) == "Report - Copy.docx")
        }
    }

    // MARK: Keep both and new items (OPS-061, OPS-095)

    @Test func keepBoth() {
        LocalizationOverride.withLanguage("en") {
            #expect(windows.uniqueName(for: "photo.jpg", isFolder: false, strategy: .numbered, exists: taken(["photo.jpg"])) == "photo (2).jpg")
            #expect(windows.uniqueName(for: "photo.jpg", isFolder: false, strategy: .numbered, exists: taken(["photo.jpg", "photo (2).jpg"])) == "photo (3).jpg")
            #expect(finder.uniqueName(for: "photo.jpg", isFolder: false, strategy: .numbered, exists: taken(["photo.jpg"])) == "photo 2.jpg")
            #expect(windows.uniqueName(for: "free.jpg", isFolder: false, strategy: .numbered, exists: taken([])) == "free.jpg")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(windows.uniqueName(for: "photo.jpg", isFolder: false, strategy: .numbered, exists: taken(["photo.jpg"])) == "photo (2).jpg")
        }
    }

    @Test func newFolders() {
        LocalizationOverride.withLanguage("en") {
            #expect(NameGenerator.newFolderBaseName == "New folder")
            #expect(NameGenerator.newFolderWithItemsBaseName == "New Folder With Items")
            let name = windows.newItemName(NameGenerator.newFolderBaseName, isFolder: true, exists: taken(["New folder", "New folder (2)"]))
            #expect(name == "New folder (3)")
            #expect(windows.newItemName("New folder", isFolder: true, exists: taken([])) == "New folder")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(NameGenerator.newFolderBaseName == "Neuer Ordner")
            #expect(NameGenerator.newFolderWithItemsBaseName == "Neuer Ordner mit Objekten")
            #expect(windows.newItemName(NameGenerator.newFolderBaseName, isFolder: true, exists: taken(["Neuer Ordner"])) == "Neuer Ordner (2)")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(windows.newItemName("New Text Document.txt", isFolder: false, exists: taken(["New Text Document.txt"])) == "New Text Document (2).txt")
        }
    }

    // MARK: Aliases (D-11, OPS-105)

    @Test func aliases() {
        LocalizationOverride.withLanguage("en") {
            #expect(windows.uniqueName(for: "Report.pdf", isFolder: false, strategy: .aliasSuffix, exists: taken([])) == "Report.pdf - Alias")
            #expect(windows.uniqueName(for: "Report.pdf", isFolder: false, strategy: .aliasSuffix, exists: taken(["Report.pdf - Alias"])) == "Report.pdf - Alias (2)")
            #expect(windows.candidate(for: "archive.tar.gz", isFolder: false, strategy: .aliasSuffix, attempt: 1) == "archive.tar.gz - Alias")
            #expect(windows.candidate(for: "Folder", isFolder: true, strategy: .aliasSuffix, attempt: 1) == "Folder - Alias")
            #expect(finder.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 1) == "a.txt alias")
            #expect(finder.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 2) == "a.txt alias 2")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(windows.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 1) == "a.txt - Alias")
            #expect(windows.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 3) == "a.txt - Alias (3)")
            #expect(finder.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 1) == "a.txt Alias")
            #expect(finder.candidate(for: "a.txt", isFolder: false, strategy: .aliasSuffix, attempt: 2) == "a.txt Alias 2")
        }
    }

    // MARK: Length limit (OPS-006, OPS-105)

    @Test func lengthLimitTruncatesTheBaseOnGraphemes() {
        LocalizationOverride.withLanguage("en") {
            let base = String(repeating: "a", count: 250)
            let name = windows.candidate(for: base + ".txt", isFolder: false, strategy: .copySuffix, attempt: 2)
            #expect(name.utf8.count <= 255)
            #expect(name.hasSuffix(" - Copy (2).txt"))
            let emoji = String(repeating: "👩‍👩‍👧‍👦", count: 20) + ".txt"
            let emojiName = windows.candidate(for: emoji, isFolder: false, strategy: .copySuffix, attempt: 1)
            #expect(emojiName.utf8.count <= 255)
            #expect(emojiName.hasSuffix(" - Copy.txt"))
            #expect(emojiName.dropLast(" - Copy.txt".count).allSatisfy { $0 == "👩‍👩‍👧‍👦" })
            let combining = String(repeating: "e\u{0301}", count: 120) + ".txt"
            let combiningName = windows.candidate(for: combining, isFolder: false, strategy: .copySuffix, attempt: 1)
            #expect(combiningName.utf8.count <= 255)
            #expect(combiningName.dropLast(" - Copy.txt".count).allSatisfy { $0 == "e\u{0301}" })
            let alias = windows.candidate(for: String(repeating: "b", count: 254), isFolder: false, strategy: .aliasSuffix, attempt: 1)
            #expect(alias.utf8.count == 255)
            #expect(alias.hasSuffix(" - Alias"))
        }
        #expect(NameGenerator.truncated("héllo", toBytes: 2) == "h")
        #expect(NameGenerator.truncated("héllo", toBytes: 3) == "hé")
        #expect(NameGenerator(maximumBytes: 10).candidate(for: "abcdefghij.txt", isFolder: false, strategy: .numbered, attempt: 1) == "abcdef.txt")
    }

    @Test func candidateSequenceIsLazyAndInfinite() {
        LocalizationOverride.withLanguage("en") {
            let names = Array(windows.candidates(for: "a.txt", isFolder: false, strategy: .numbered).prefix(4))
            #expect(names == ["a.txt", "a (2).txt", "a (3).txt", "a (4).txt"])
            let limited = windows.uniqueName(for: "a.txt", isFolder: false, strategy: .numbered, limit: 3, exists: { _ in true })
            #expect(limited == "a (3).txt")
        }
    }

    @Test func asyncProbe() async {
        await LocalizationOverride.withLanguage("en") {
            let name = await windows.uniqueName(for: "a.txt", isFolder: false, strategy: .numbered) { candidate async in
                candidate == "a.txt"
            }
            #expect(name == "a (2).txt")
        }
    }

    // MARK: Multiple rename (OPS-091)

    @Test func multipleRename() {
        LocalizationOverride.withLanguage("en") {
            let items = [NameGenerator.MultiRenameItem(name: "a.jpg", isFolder: false), .init(name: "b.png", isFolder: false), .init(name: "c.jpg", isFolder: false)]
            let names = windows.multiRenameNames(typedName: "Page", focusedItemName: "a.jpg", items: items, showsExtensions: false, isTaken: { _ in false })
            #expect(names == ["Page (1).jpg", "Page (2).png", "Page (3).jpg"])
            let withExtensionShown = windows.multiRenameNames(typedName: "Page.jpg", focusedItemName: "a.jpg", items: items, showsExtensions: true, isTaken: { _ in false })
            #expect(withExtensionShown == ["Page (1).jpg", "Page (2).png", "Page (3).jpg"])
            let newExtension = windows.multiRenameNames(typedName: "Page.heic", focusedItemName: "a.jpg", items: items, showsExtensions: true, isTaken: { _ in false })
            #expect(newExtension == ["Page (1).heic", "Page (2).heic", "Page (3).heic"])
            let skipping = windows.multiRenameNames(typedName: "Page", focusedItemName: "a.jpg", items: [.init(name: "a.jpg", isFolder: false), .init(name: "c.jpg", isFolder: false)], showsExtensions: false, isTaken: taken(["Page (2).jpg"]))
            #expect(skipping == ["Page (1).jpg", "Page (3).jpg"])
            let folders = windows.multiRenameNames(typedName: "Page.heic", focusedItemName: "a.jpg", items: [.init(name: "a.jpg", isFolder: false), .init(name: "Folder.v2", isFolder: true)], showsExtensions: true, isTaken: { _ in false })
            #expect(folders == ["Page (1).heic", "Page (2)"])
            let trimmed = windows.multiRenameNames(typedName: "  Page  ", focusedItemName: "a.jpg", items: [.init(name: "a.jpg", isFolder: false)], showsExtensions: false, isTaken: { _ in false })
            #expect(trimmed == ["Page (1).jpg"])
        }
    }
}
