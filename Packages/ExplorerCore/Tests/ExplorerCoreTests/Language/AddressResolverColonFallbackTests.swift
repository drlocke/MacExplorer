import Foundation
import Synchronization
import Testing
@testable import ExplorerCore

/// The colon fallback of the can't-find sheet (NAV-G004, NAV-G007 row "Typed `…/Q1/Q2 Folder`"):
/// a path typed or pasted in the display form, in which `/` stands for the `:` of a POSIX name,
/// is never navigated to, but offered as "Go to “Q1/Q2 Folder”" for absolute, `~`, `./`,
/// drive-letter and relative input alike.
@Suite("Address resolver colon fallback", .timeLimit(.minutes(1)))
struct AddressResolverColonFallbackTests {
    typealias R = AddressResolver

    static let root = "/Users/alex/Fixture"

    /// The colon-name tree of NAV-G007 below ``root`` (POSIX names), plus `Shadow`, where a
    /// folder `Q1` exists next to `Q1:Q2 Folder`, `Both`, where the nested path
    /// `Q1/Q2 Folder` exists too, and an alias to `Q1:Q2 Folder`.
    static let probe: AddressResolverFakeProbe = {
        var probe = AddressResolverFakeProbe.standard
        probe.entries[root] = .folder()
        let folders = [
            "Q1:Q2 Folder", "Q1:Q2 Folder/deeper:x", "Reports: 2025", "Shadow", "Shadow/Q1", "Shadow/Q1:Q2 Folder",
            "Both", "Both/Q1", "Both/Q1/Q2 Folder", "Both/Q1:Q2 Folder",
        ]
        for folder in folders { probe.entries[root + "/" + folder] = .folder() }
        for file in ["AC:DC.txt", "Q1:Q2 Folder/in:side.md", "Reports: 2025/Summary: Final.pdf", "12:30 Meeting.md"] {
            probe.entries[root + "/" + file] = .file
        }
        probe.entries[root + "/Link"] = .alias(target: root + "/Q1:Q2 Folder", isFolder: true)
        return probe
    }()

    static let resolver = AddressResolver(probe: probe)

    static func context(in folder: String = root, driveLetters: Bool = false) -> R.Context {
        AddressResolverTests.context(.folder(URL(fileURLWithPath: folder, isDirectory: true)), driveLetters: driveLetters)
    }

    /// Input, the suggested item, the button's display name and where the button goes.
    static let suggestions: [(String, String, String, String)] = [
        // The NAV-G007 row and CHECK NAV-G004 criterion 2: the absolute display form.
        ("/Users/alex/Fixture/Q1/Q2 Folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("/Users/alex/Fixture/Q1/Q2 Folder/", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("/users/alex/fixture/q1/q2 folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("\"/Users/alex/Fixture/Q1/Q2 Folder\"", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("~/Fixture/Q1/Q2 Folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("$HOME/Fixture/Q1/Q2 Folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("./Q1/Q2 Folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        ("Q1/Q2 Folder", "/Q1:Q2 Folder", "Q1/Q2 Folder", "/Q1:Q2 Folder"),
        // Files go to their folder.
        ("/Users/alex/Fixture/AC/DC.txt", "/AC:DC.txt", "AC/DC.txt", ""),
        ("/Users/alex/Fixture/12/30 Meeting.md", "/12:30 Meeting.md", "12/30 Meeting.md", ""),
        // Several colon names in one path, and display names below an existing colon folder.
        ("/Users/alex/Fixture/Q1/Q2 Folder/in/side.md", "/Q1:Q2 Folder/in:side.md", "Q1/Q2 Folder › in/side.md", "/Q1:Q2 Folder"),
        ("/Users/alex/Fixture/Reports/ 2025/Summary/ Final.pdf", "/Reports: 2025/Summary: Final.pdf", "Reports/ 2025 › Summary/ Final.pdf", "/Reports: 2025"),
        ("/Users/alex/Fixture/Q1:Q2 Folder/deeper/x", "/Q1:Q2 Folder/deeper:x", "deeper/x", "/Q1:Q2 Folder/deeper:x"),
        ("Q1/Q2 Folder/in/side.md", "/Q1:Q2 Folder/in:side.md", "Q1/Q2 Folder › in/side.md", "/Q1:Q2 Folder"),
        // A folder `Q1` exists too: the walk moves up and joins `Q1` with `Q2 Folder`.
        ("/Users/alex/Fixture/Shadow/Q1/Q2 Folder", "/Shadow/Q1:Q2 Folder", "Q1/Q2 Folder", "/Shadow/Q1:Q2 Folder"),
        // Through an alias to a folder.
        ("/Users/alex/Fixture/Link/deeper/x", "/Q1:Q2 Folder/deeper:x", "deeper/x", "/Q1:Q2 Folder/deeper:x"),
    ]

    @Test(arguments: suggestions)
    func displayFormPathsOfferTheColonName(_ input: String, _ item: String, _ displayName: String, _ target: String) async throws {
        let resolution = await Self.resolver.resolve(input, context: Self.context())
        guard case .notFound(let notFound) = resolution else {
            Issue.record("\(input) must not navigate silently: \(AddressResolverTests.describe(resolution))")
            return
        }
        let suggestion = try #require(notFound.suggestion, "\(input) offers a Go to button")
        #expect(notFound.input == input.trimmingCharacters(in: .whitespaces), "the sheet names the input as typed")
        #expect(AddressResolverTests.path(suggestion.url) == Self.root + item, "\(input)")
        #expect(suggestion.displayName == displayName, "\(input)")
        let expectedTarget = target.isEmpty ? URL(fileURLWithPath: Self.root + item).deletingLastPathComponent() : URL(fileURLWithPath: Self.root + target)
        #expect(AddressResolverTests.describe(suggestion.target) == "folder " + AddressResolverTests.path(expectedTarget), "\(input)")
    }

    /// The suggestion carries the display form for the "Go to “Q1/Q2 Folder”" button and the
    /// folder the button opens, from any current folder.
    @Test func theSuggestionNamesTheDisplayFormAndOpensTheColonFolder() async throws {
        let resolution = await Self.resolver.resolve("/Users/alex/Fixture/Q1/Q2 Folder", context: Self.context(in: "/tmp"))
        guard case .notFound(let notFound) = resolution else {
            Issue.record("expected the can't-find sheet")
            return
        }
        let suggestion = try #require(notFound.suggestion)
        #expect(suggestion.displayName == "Q1/Q2 Folder")
        #expect(suggestion.target == .folder(URL(fileURLWithPath: Self.root + "/Q1:Q2 Folder")))
        #expect(notFound.reason == nil)
    }

    /// Drive-letter input (when that mode is on) gets the same fallback.
    @Test func driveLetterPathsGetTheFallbackToo() async {
        let resolution = await Self.resolver.resolve("C:\\Users\\alex\\Fixture\\Q1\\Q2 Folder", context: Self.context(driveLetters: true))
        #expect(AddressResolverTests.describe(resolution) == "notfound suggest \(Self.root)/Q1:Q2 Folder")
    }

    /// The separator rule stays absolute: an existing nested path wins, and `:` input is the
    /// POSIX form that navigates at once.
    @Test func existingPathsNavigateWithoutTheFallback() async {
        let context = Self.context()
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/Both/Q1/Q2 Folder", context: context)) == "folder \(Self.root)/Both/Q1/Q2 Folder")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/Q1:Q2 Folder", context: context)) == "folder \(Self.root)/Q1:Q2 Folder")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/Q1:Q2 Folder/in:side.md", context: context)) == "open \(Self.root)/Q1:Q2 Folder/in:side.md")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("~/Fixture/Reports: 2025/Summary: Final.pdf", context: context)) == "open \(Self.root)/Reports: 2025/Summary: Final.pdf")
    }

    /// Without a colon name to offer, the close match of NAV-052 still applies, and a path
    /// that matches nothing gets no button.
    @Test func otherwiseTheCloseMatchOrNothing() async {
        let context = Self.context()
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/Q1/Q3 Folder", context: context)) == "notfound")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/Shadw", context: context)) == "notfound suggest \(Self.root)/Shadow")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/Users/alex/Fixture/AC/DC.txt/more", context: context)) == "notfound")
        #expect(AddressResolverTests.describe(await Self.resolver.resolve("/nothing/at/all", context: context)) == "notfound")
    }

    /// Long mistyped paths stay cheap: the joins are bounded in components and probes.
    @Test(arguments: [
        "/Users/alex/Fixture/a/b/c/d/e/f/g",
        "/Users/alex/Fixture/a/b/c/d/e/f/g/h/i/j/k/l/m/n/o/p",
        "/a/b/c/d/e/f/g/h",
    ])
    func theFallbackIsBounded(_ path: String) async {
        let counter = ProbeCounter()
        let resolver = AddressResolver(probe: CountingProbe(base: Self.probe, counter: counter))
        let url = URL(fileURLWithPath: path)
        #expect(await resolver.colonSuggestion(for: url) == nil)
        let probes = counter.items.withLock { $0 }
        #expect(probes <= R.colonFallbackProbeLimit + url.pathComponents.count, "\(probes) probes")
    }
}

/// Counts the item probes of the resolver.
final class ProbeCounter: Sendable {
    let items = Mutex(0)
}

/// A probe that forwards to ``AddressResolverFakeProbe`` and counts `item(at:)` calls.
struct CountingProbe: AddressResolver.FileSystemProbe {
    let base: AddressResolverFakeProbe
    let counter: ProbeCounter

    func item(at url: URL) async -> AddressResolver.ProbedItem? {
        counter.items.withLock { $0 += 1 }
        return await base.item(at: url)
    }

    func children(of folder: URL) async -> [AddressResolver.ProbedChild] { await base.children(of: folder) }
    func homeDirectory(forUser name: String) async -> URL? { await base.homeDirectory(forUser: name) }
    func applicationURL(named name: String) async -> URL? { await base.applicationURL(named: name) }
    func executableURL(named name: String) async -> URL? { await base.executableURL(named: name) }
    func canOpenURLs(withScheme scheme: String) async -> Bool { await base.canOpenURLs(withScheme: scheme) }
}
