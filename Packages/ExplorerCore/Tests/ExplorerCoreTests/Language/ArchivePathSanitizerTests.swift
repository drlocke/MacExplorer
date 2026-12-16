import Foundation
import Testing
@testable import ExplorerCore

/// Zip-slip protection and zip-bomb checks (DEV-090, SRCH-017).
@Suite("Archive path sanitizer")
struct ArchivePathSanitizerTests {
    typealias S = ArchivePathSanitizer

    static let accepted: [(String, String)] = [
        ("docs/readme.txt", "docs/readme.txt"),
        ("./docs//readme.txt", "docs/readme.txt"),
        ("docs\\sub\\file.txt", "docs/sub/file.txt"),
        ("folder/", "folder"),
        ("a/./b", "a/b"),
        ("Cafe\u{0301}.txt", "Café.txt"),
        ("a:b.txt", "a:b.txt"),
        ("..hidden", "..hidden"),
        ("x..y/z", "x..y/z"),
    ]

    @Test(arguments: accepted)
    func acceptedPaths(_ input: String, _ expected: String) throws {
        let result = try S.sanitize(input).get()
        #expect(result.relativePath == expected)
    }

    static let rejected: [(String, S.Rejection)] = [
        ("../evil", .parentTraversal),
        ("../../x", .parentTraversal),
        ("docs/../../x", .parentTraversal),
        ("docs\\..\\..\\x", .parentTraversal),
        ("/etc/evil", .absolutePath),
        ("\\etc\\evil", .absolutePath),
        ("C:\\Windows\\evil", .driveLetter),
        ("c:/x", .driveLetter),
        ("D:", .driveLetter),
        ("a\u{0}b", .containsNUL),
        ("", .empty),
        ("./", .empty),
        ("//", .absolutePath),
    ]

    @Test(arguments: rejected)
    func rejectedPaths(_ input: String, _ rejection: S.Rejection) {
        #expect(S.sanitize(input) == .failure(rejection), "\(input)")
    }

    @Test func destinationURLs() throws {
        let destination = URL(fileURLWithPath: "/tmp/out", isDirectory: true)
        let path = try S.sanitize("docs/readme.txt").get()
        #expect(path.url(in: destination).path(percentEncoded: false) == "/tmp/out/docs/readme.txt")
        #expect(S.isInside("/tmp/out/docs", destination: "/tmp/out"))
        #expect(S.isInside("/tmp/out", destination: "/tmp/out/"))
        #expect(!S.isInside("/tmp/outside", destination: "/tmp/out"))
        #expect(!S.isInside("/tmp/out/../x", destination: "/tmp/out"))
        #expect(S.isInside("/anything", destination: "/"))
    }

    @Test func symbolicLinksCannotEscape() {
        var guardrail = S.ExtractionGuard()
        let result1 = guardrail.check("link", isSymbolicLink: true, linkTarget: "/tmp") == .failure(.symbolicLinkOutside)
        #expect(result1)
        let result2 = guardrail.check("link/evil") == .failure(.throughSymbolicLink)
        #expect(result2)
        let result3 = guardrail.check("up", isSymbolicLink: true, linkTarget: "../..") == .failure(.symbolicLinkOutside)
        #expect(result3)
        let result4 = guardrail.check("up/evil") == .failure(.throughSymbolicLink)
        #expect(result4)
        let result5 = guardrail.check("dir/inner", isSymbolicLink: true, linkTarget: "../sibling").map(\.relativePath) == .success("dir/inner")
        #expect(result5)
        let result6 = guardrail.check("dir/inner/file.txt").map(\.relativePath) == .success("dir/inner/file.txt")
        #expect(result6)
        let result7 = guardrail.check("dir/escape", isSymbolicLink: true, linkTarget: "../../x") == .failure(.symbolicLinkOutside)
        #expect(result7)
        let result8 = guardrail.check("safe/file.txt").map(\.relativePath) == .success("safe/file.txt")
        #expect(result8)
        let result9 = guardrail.check("../evil") == .failure(.parentTraversal)
        #expect(result9)
    }

    @Test func chainedLinks() {
        var guardrail = S.ExtractionGuard()
        let result10 = guardrail.check("a", isSymbolicLink: true, linkTarget: "b")
        #expect(result10.isSuccess)
        let result11 = guardrail.check("b", isSymbolicLink: true, linkTarget: "c")
        #expect(result11.isSuccess)
        let result12 = guardrail.check("a/file")
        #expect(result12.isSuccess)
        var loop = S.ExtractionGuard()
        let result13 = loop.check("x", isSymbolicLink: true, linkTarget: "y")
        #expect(result13.isSuccess)
        let result14 = loop.check("y", isSymbolicLink: true, linkTarget: "x")
        #expect(result14.isSuccess)
        let result15 = loop.check("x/file") == .failure(.throughSymbolicLink)
        #expect(result15)
    }

    @Test func resolvedTargets() throws {
        let link = try S.sanitize("a/b/link").get()
        #expect(S.resolvedTarget(of: link, target: "../c") == ["a", "c"])
        #expect(S.resolvedTarget(of: link, target: "./d/./e") == ["a", "b", "d", "e"])
        #expect(S.resolvedTarget(of: link, target: "../../..") == nil)
        #expect(S.resolvedTarget(of: link, target: "/abs") == nil)
        #expect(S.resolvedTarget(of: link, target: "..\\c") == ["a", "c"])
    }

    @Test func skipMessage() {
        LocalizationOverride.withLanguage("en") {
            #expect(S.skippedMessage(for: "../../x") == "“../../x” was skipped because it points outside the destination folder.")
            #expect(S.expansionWarning(archiveName: "X.zip", formattedSize: "2.40 TB") == "“X.zip” would expand to 2.40 TB. Extract anyway?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(S.skippedMessage(for: "../../x") == "„../../x“ wurde übersprungen, da es auf einen Ort außerhalb des Zielordners verweist.")
            #expect(S.expansionWarning(archiveName: "X.zip", formattedSize: "2,40 TB") == "„X.zip“ würde auf 2,40 TB anwachsen. Trotzdem extrahieren?")
        }
    }

    // MARK: Zip bombs (DEV-090) and search limits (SRCH-017)

    @Test func expansionAssessment() {
        let bomb = S.assessExpansion(uncompressedTotal: 5_000_000, compressedTotal: 1_000, availableCapacity: 1_000_000_000_000)
        #expect(bomb.ratio == 5_000)
        #expect(bomb.exceedsRatio)
        #expect(bomb.needsConfirmation)
        let normal = S.assessExpansion(uncompressedTotal: 10_000, compressedTotal: 5_000, availableCapacity: 1_000_000)
        #expect(!normal.needsConfirmation)
        let exactly = S.assessExpansion(uncompressedTotal: 1_000_000, compressedTotal: 1_000, availableCapacity: nil)
        #expect(!exactly.exceedsRatio)
        let tooBig = S.assessExpansion(uncompressedTotal: 11_000, compressedTotal: 10_000, availableCapacity: 1_000)
        #expect(tooBig.exceedsFreeSpace)
        #expect(tooBig.needsConfirmation)
        let fits = S.assessExpansion(uncompressedTotal: 10_000, compressedTotal: 10_000, availableCapacity: 1_000)
        #expect(!fits.exceedsFreeSpace)
        #expect(S.assessExpansion(uncompressedTotal: 10, compressedTotal: 0, availableCapacity: nil).ratio == .infinity)
        #expect(S.assessExpansion(uncompressedTotal: 0, compressedTotal: 0, availableCapacity: nil).ratio == 1)
        #expect(!S.assessExpansion(uncompressedTotal: .max, compressedTotal: .max, availableCapacity: .max).exceedsFreeSpace)
    }

    @Test func searchLimits() {
        #expect(S.isSearchable(entryCount: 100_000, uncompressedTotal: 1_000, compressedTotal: 1_000))
        #expect(!S.isSearchable(entryCount: 100_001, uncompressedTotal: 1_000, compressedTotal: 1_000))
        #expect(!S.isSearchable(entryCount: 10, uncompressedTotal: 1_001_000, compressedTotal: 1_000))
    }

    @Test func entrySizeGuard() {
        var guardrail = S.EntrySizeGuard(declaredSize: 10)
        let first = guardrail.record(6)
        let second = guardrail.record(4)
        let third = guardrail.record(1)
        #expect(first)
        #expect(second)
        #expect(!third)
        #expect(guardrail.writtenBytes == 11)
    }
}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
