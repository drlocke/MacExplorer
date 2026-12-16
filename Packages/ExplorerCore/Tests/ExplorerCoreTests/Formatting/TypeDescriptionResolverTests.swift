import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
import UniformTypeIdentifiers

/// The Type column text (VIEW-027, Appendix C `type`): the system kind like Finder's Kind,
/// with the Windows rules on top.
struct TypeDescriptionResolverTests {
    /// Counts the lookups of an injected kind table.
    final class KindTable: Sendable {
        let kinds: [String: String]
        private let calls = Mutex(0)

        init(_ kinds: [String: String]) {
            self.kinds = kinds
        }

        var callCount: Int { calls.withLock { $0 } }

        var lookup: TypeDescriptionResolver.KindLookup {
            { [self] fileExtension in
                calls.withLock { $0 += 1 }
                return kinds[fileExtension]
            }
        }
    }

    static let table = ["txt": "Plain Text Document", "rtf": "Rich Text Document", "app": "Application", "png": "PNG image"]

    @Test func systemKindsMatchFindersKindOfRealFiles() throws {
        // Finder's Kind is `localizedTypeDescription` of the file; the resolver gets the same text
        // from the extension alone, in the process language, without touching a file.
        let folder = try TemporaryDirectory()
        let resolver = TypeDescriptionResolver(notificationCenter: NotificationCenter())
        for name in ["Notes.txt", "Readme.rtf", "Budget.csv", "Photo.png", "Manual.pdf", "Page.html", "Song.mp3"] {
            let url = try folder.createFile(name, contents: "x")
            let values = try url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .contentTypeKey])
            let finderKind = try #require(values.localizedTypeDescription)
            #expect(resolver.systemKind(fileExtension: url.pathExtension, contentType: values.contentType) == finderKind, "\(name)")
            #expect(resolver.typeDescription(kind: .file, name: name, contentType: values.contentType) == finderKind, "\(name)")
        }
    }

    @Test func launchServicesKindIsNotTheTerseTypeDescription() throws {
        // "Plain Text Document" (Finder) instead of UTType's "text"; the Launch Services function
        // must still resolve on this system.
        let kind = try #require(TypeDescriptionResolver.launchServicesKind(forExtension: "txt"))
        #expect(!kind.isEmpty)
        #expect(kind != UTType.plainText.localizedDescription)
        #expect(TypeDescriptionResolver.launchServicesKind(forExtension: "") == nil)
    }

    @Test func declaredTypesShowTheSystemKind() {
        let table = KindTable(Self.table)
        let resolver = TypeDescriptionResolver(kindLookup: table.lookup, notificationCenter: NotificationCenter())
        #expect(resolver.typeDescription(kind: .file, name: "a.txt", contentType: .plainText) == "Plain Text Document")
        #expect(resolver.typeDescription(kind: .file, name: "B.RTF", contentType: .rtf) == "Rich Text Document")
        #expect(resolver.typeDescription(kind: .package, name: "Calculator.app", contentType: .applicationBundle) == "Application")
        #expect(resolver.typeDescription(kind: .archiveEntry, name: "logo.png", contentType: .png) == "PNG image")
        // A type without its own extension uses the preferred one.
        #expect(resolver.systemKind(fileExtension: "", contentType: .png) == "PNG image")
    }

    @Test func missingSystemKindsFallBackToTheTypeDescription() throws {
        let resolver = TypeDescriptionResolver(kindLookup: { _ in nil }, notificationCenter: NotificationCenter())
        let description = try #require(UTType.pdf.localizedDescription)
        #expect(resolver.typeDescription(kind: .file, name: "a.pdf", contentType: .pdf) == description)
    }

    @Test func windowsRulesComeFirst() {
        let resolver = TypeDescriptionResolver(kindLookup: { _ in "Document" }, notificationCenter: NotificationCenter())
        LocalizationOverride.withLanguage("en") {
            #expect(resolver.typeDescription(kind: .folder, name: "Projects", contentType: .folder) == "Folder")
            #expect(resolver.typeDescription(kind: .archiveFolder, name: "docs", contentType: nil) == "Folder")
            #expect(resolver.typeDescription(kind: .file, name: "a.qqq9", contentType: UTType(filenameExtension: "qqq9")) == "QQQ9 File")
            #expect(resolver.typeDescription(kind: .file, name: "noext", contentType: nil) == "File")
            // Windows shows "File" for every file without an extension, even with a known type.
            #expect(resolver.typeDescription(kind: .file, name: "Makefile", contentType: .data) == "File")
            #expect(resolver.typeDescription(kind: .file, name: "tool", contentType: .unixExecutable) == "File")
            #expect(resolver.typeDescription(kind: .symlink, name: "link.txt", contentType: nil) == "Symbolic Link")
            #expect(resolver.typeDescription(kind: .alias, name: "Report alias", contentType: nil) == "Alias")
            #expect(resolver.typeDescription(kind: .volume, name: "Data", contentType: nil) == "Volume")
            #expect(resolver.typeDescription(kind: .file, name: "Site.webloc", contentType: nil) == "Internet Shortcut")
            #expect(resolver.typeDescription(kind: .file, name: "App.lnk", contentType: nil) == "Windows Shortcut")
            #expect(resolver.typeDescription(kind: .file, name: "a.zip", contentType: .zip) == "Compressed (zipped) Folder")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(resolver.typeDescription(kind: .folder, name: "Projekte", contentType: .folder) == "Ordner")
            #expect(resolver.typeDescription(kind: .file, name: "a.qqq9", contentType: nil) == "QQQ9-Datei")
            #expect(resolver.typeDescription(kind: .file, name: "noext", contentType: nil) == "Datei")
            #expect(resolver.typeDescription(kind: .symlink, name: "x", contentType: nil) == "Symbolischer Link")
            #expect(resolver.typeDescription(kind: .file, name: "a.url", contentType: nil) == "Internetverknüpfung")
            #expect(resolver.typeDescription(kind: .file, name: "a.lnk", contentType: nil) == "Windows-Verknüpfung")
            #expect(resolver.typeDescription(kind: .file, name: "a.zip", contentType: .zip) == "ZIP-komprimierter Ordner")
        }
    }

    @Test func kindsAreCachedPerExtensionAndClearedOnLocaleChanges() {
        let center = NotificationCenter()
        let table = KindTable(Self.table)
        let resolver = TypeDescriptionResolver(kindLookup: table.lookup, notificationCenter: center)
        for _ in 0..<5 { _ = resolver.typeDescription(kind: .file, name: "a.txt", contentType: .plainText) }
        _ = resolver.typeDescription(kind: .file, name: "b.TXT", contentType: .plainText)
        #expect(table.callCount == 1)
        center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        _ = resolver.typeDescription(kind: .file, name: "a.txt", contentType: .plainText)
        #expect(table.callCount == 2)
        resolver.invalidate()
        _ = resolver.systemKind(fileExtension: "txt", contentType: .plainText)
        #expect(table.callCount == 3)
    }

    @Test func dynamicTypesHaveNoSystemKind() {
        let table = KindTable(["qqq9": "Document"])
        let resolver = TypeDescriptionResolver(kindLookup: table.lookup, notificationCenter: NotificationCenter())
        #expect(resolver.systemKind(fileExtension: "qqq9", contentType: UTType(filenameExtension: "qqq9")) == nil)
        #expect(table.callCount == 0)
    }
}
