import Foundation
import Testing
@testable import ExplorerCore

/// The breadcrumb takes search and tag URIs from `SearchURLCodec` and display names from
/// `FileNameCodec` (NAV-031, NAV-050, NAV-G001, SEARCH-G011).
@Suite(.timeLimit(.minutes(3)))
struct BreadcrumbCodecTests {
    private func context() -> BreadcrumbModel.Context {
        BreadcrumbModel.Context(volumes: LocationHierarchyTests.snapshot, libraryNames: ["user-lib": "Projects"])
    }

    @Test func searchEditTextIsTheCodecURL() throws {
        var options = SearchOptions()
        options.includesFileContents = !options.includesFileContents
        let request = SearchRequest(query: "report kind:document", scope: LocationHierarchyTests.folder("/Users/alex/Documents"), options: options)
        let text = BreadcrumbModel.editText(for: .search(request), context: context())
        #expect(text == SearchURLCodec.url(for: request)?.absoluteString)
        let decoded = try #require(SearchURLCodec.decode(text))
        #expect(decoded.query == "report kind:document")
        #expect(decoded.scope == SearchScope(location: LocationHierarchyTests.folder("/Users/alex/Documents")))
        #expect(decoded.options?.includesFileContents == options.includesFileContents)
    }

    @Test func scopesWithoutURLFormKeepTheQuery() throws {
        let request = SearchRequest(query: "a&b", scope: .libraries)
        let text = BreadcrumbModel.editText(for: .search(request), context: context())
        #expect(text == "macexplorer://search?q=a%26b")
        #expect(try #require(SearchURLCodec.decode(text)).query == "a&b")
    }

    @Test func tagEditTextIsTheCodecURL() throws {
        let red = TagRef(name: "Rot & Grün", color: .red)
        let text = BreadcrumbModel.editText(for: .tag(red), context: context())
        #expect(text == SearchURLCodec.url(for: red)?.absoluteString)
        let decoded = try #require(SearchURLCodec.decode(text))
        #expect(decoded.tag == red)
        #expect(decoded.tag?.color == .red)
    }

    @Test func displayNamesUseTheFileNameCodec() {
        for name in ["AC:DC", "12:30 Notes", "plain", ":", "a::b"] {
            #expect(BreadcrumbModel.displayName(fromPOSIXName: name) == FileNameCodec.display(fromPOSIX: name))
        }
        let model = BreadcrumbModel(location: LocationHierarchyTests.folder("/Users/alex/AC:DC"), context: context())
        #expect(model.currentSegment?.title == "AC/DC")
        #expect(model.displayPath == FileNameCodec.displayPath(model.segments.map(\.title)))
        #expect(model.displayPath.hasSuffix(FileNameCodec.displayPathSeparator + "AC/DC"))
    }

    @Test func libraryEditTextResolvesBack() async {
        let resolver = AddressResolver(probe: AddressResolverFakeProbe.standard)
        let address = AddressResolverTests.context(language: "en")
        for id in [LibraryID.documents, .music, .pictures, .videos] {
            let text = LocalizationOverride.withLanguage("en") { BreadcrumbModel.editText(for: .library(id), context: context()) }
            #expect(await resolver.resolve(text, context: address) == .navigate(.library(id)), "\(text)")
        }
    }
}
