import Foundation
import Testing
@testable import ExplorerCore

/// The library edit text `Libraries/<name>` resolves to the library (NAV-031).
extension AddressResolverTests {
    static func libraryContext(language: String = "en") -> R.Context {
        var context = Self.context(language: language)
        context.libraryNames = ["user-lib": "Projects", "other-lib": "Ärchiv"]
        return context
    }

    static let libraryTable: [(String, String)] = [
        ("Libraries/Music", "library music"),
        ("libraries/documents", "library documents"),
        ("Libraries\\Pictures", "library pictures"),
        ("Libraries/Videos/", "library videos"),
        ("Libraries/Projects", "library user-lib"),
        ("Libraries/archiv", "library other-lib"),
        ("Libraries/", "libraries"),
        ("Libraries/Nothing", "notfound"),
        ("Trash/Music", "notfound"),
    ]

    @Test(arguments: libraryTable)
    func libraryEditText(input: String, expected: String) async {
        let result = Self.describe(await Self.resolver.resolve(input, context: Self.libraryContext()))
        if expected == "notfound" {
            #expect(result.hasPrefix("notfound"), "\(input): \(result)")
        } else {
            #expect(result == expected, "\(input)")
        }
    }

    @Test func germanLibraryEditText() async {
        let german = Self.libraryContext(language: "de")
        #expect(Self.describe(await Self.resolver.resolve("Bibliotheken/Musik", context: german)) == "library music")
        #expect(Self.describe(await Self.resolver.resolve("Bibliotheken/Dokumente", context: german)) == "library documents")
        #expect(Self.describe(await Self.resolver.resolve("Libraries/Music", context: german)) == "library music", "English names are always accepted")
        #expect(Self.describe(await Self.resolver.resolve("Bibliotheken/Projects", context: german)) == "library user-lib")
    }

    @Test func existingFoldersWinOverLibraryNames() async {
        let probe = AddressResolverFakeProbe(entries: AddressResolverFakeProbe.standard.entries.merging([
            "/Users/alex/Documents/Libraries": .folder(), "/Users/alex/Documents/Libraries/Music": .folder(),
        ]) { $1 })
        let resolver = AddressResolver(probe: probe)
        #expect(Self.describe(await resolver.resolve("Libraries/Music", context: Self.libraryContext())) == "folder /Users/alex/Documents/Libraries/Music")
    }

    @Test func wellKnownLibrariesHaveNames() {
        #expect(LibraryID.wellKnown.count == 6)
        for id in LibraryID.wellKnown {
            #expect(Location.wellKnownLibraryName(id) != nil, "\(id.rawValue)")
        }
        #expect(Location.wellKnownLibraryName(LibraryID(rawValue: "user-lib")) == nil)
    }
}
