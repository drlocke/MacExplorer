import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension AliasCreationTests {
    /// The jobs behind the New Alias wizard (OPS-102): a named alias for a path, a named internet
    /// shortcut for a web address and a location file for a server address.
    @Suite(.timeLimit(.minutes(3)))
    struct NewAliasWizard {
        @Test func theStepTwoNameNamesTheAlias() async throws {
            let harness = try EngineHarness()
            let target = try harness.file("A/Report.pdf", "pdf")
            try harness.folder("B")
            let first = try await harness.run(CreateAliasJob(targets: [target], in: harness.url("B"), name: "Budget", services: harness.services))
            let second = try await harness.run(CreateAliasJob(targets: [target], in: harness.url("B"), name: "Budget", services: harness.services))
            #expect(first.createdItems.map(\.lastPathComponent) == ["Budget"])
            #expect(second.createdItems.map(\.lastPathComponent) == ["Budget (2)"], "a taken name is numbered")
            var alias = harness.url("B/Budget")
            alias.removeAllCachedResourceValues()
            #expect(try alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true)
            let resolved = try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting])
            #expect(resolved.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path)
            // The display name's "/" is stored as ":".
            let slashed = try await harness.run(CreateAliasJob(targets: [target], in: harness.url("B"), name: "Q1/Q2 Report", services: harness.services))
            #expect(slashed.createdItems.map(\.lastPathComponent) == ["Q1:Q2 Report"])
            // Undo moves the named alias to the Trash, like every alias.
            let undo = try #require(first.undo)
            #expect(undo.kind == .createAlias)
            _ = try await harness.run(UndoExecutor(services: harness.services).job(for: undo))
            #expect(!harness.exists("B/Budget"))
        }

        @Test func theNameAlsoNamesASymbolicLinkAlias() async throws {
            let harness = try EngineHarness(settings: settings { $0.files.aliasKind = .symbolicLink })
            let target = try harness.file("A/a.txt", "a")
            let outcome = try await harness.run(CreateAliasJob(targets: [target], name: "Shortcut to a", services: harness.services))
            #expect(outcome.createdItems.map(\.lastPathComponent) == ["Shortcut to a"])
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: harness.url("A/Shortcut to a").path) == "a.txt")
        }

        @Test func anInvalidNameIsRefusedAndSeveralTargetsKeepTheAliasStyle() async throws {
            let harness = try EngineHarness()
            let a = try harness.file("A/a.txt", "a")
            let b = try harness.file("A/b.txt", "b")
            for invalid in ["", "   ", "a:b"] {
                let outcome = try await harness.run(CreateAliasJob(targets: [a], name: invalid, services: harness.services))
                #expect(outcome.createdItems.isEmpty, "“\(invalid)”")
                #expect(outcome.skippedItems == [a])
                #expect(outcome.failures.first?.error.kind == .invalidName)
            }
            #expect(harness.names("A") == ["a.txt", "b.txt"], "nothing was created")
            let several = try await LocalizationOverride.withLanguage("en") {
                try await harness.run(CreateAliasJob(targets: [a, b], name: "Ignored", services: harness.services))
            }
            #expect(several.createdItems.map(\.lastPathComponent) == ["a.txt - Alias", "b.txt - Alias"])
        }

        @Test func aNamedInternetShortcutGetsItsExtensionOnce() async throws {
            let harness = try EngineHarness()
            try harness.folder("A")
            let link = try #require(URL(string: "https://example.com/"))
            let named = try await harness.run(InternetShortcutJob(link: link, in: harness.url("A"), name: "Example Site", services: harness.services))
            #expect(named.createdItems.map(\.lastPathComponent) == ["Example Site.webloc"])
            let withExtension = try await harness.run(InternetShortcutJob(link: link, in: harness.url("A"), name: "Docs.webloc", services: harness.services))
            #expect(withExtension.createdItems.map(\.lastPathComponent) == ["Docs.webloc"])
            let invalid = try await harness.run(InternetShortcutJob(link: link, in: harness.url("A"), name: "a:b", services: harness.services))
            #expect(invalid.createdItems.isEmpty && invalid.failures.first?.error.kind == .invalidName)
        }

        @Test func serverAddressesBecomeLocationFiles() async throws {
            let harness = try EngineHarness()
            try harness.folder("A")
            let server = try #require(URL(string: "smb://files.example.com/Share"))
            let outcome = try await harness.run(LocationFileJob(address: server, in: harness.url("A"), services: harness.services))
            let created = try #require(outcome.createdItems.first)
            #expect(created.lastPathComponent == "files.example.com.inetloc", "named after the host")
            let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: created), format: nil) as? [String: String])
            #expect(plist == ["URL": "smb://files.example.com/Share"])
            #expect(outcome.undo?.kind == .createInternetShortcut)
            let named = try await harness.run(LocationFileJob(address: server, in: harness.url("A"), name: "Team Share", services: harness.services))
            #expect(named.createdItems.map(\.lastPathComponent) == ["Team Share.inetloc"])
            let again = try await harness.run(LocationFileJob(address: server, in: harness.url("A"), name: "Team Share", services: harness.services))
            #expect(again.createdItems.map(\.lastPathComponent) == ["Team Share (2).inetloc"])
            let invalid = try await harness.run(LocationFileJob(address: server, in: harness.url("A"), name: "a:b", services: harness.services))
            #expect(invalid.createdItems.isEmpty && invalid.failures.first?.error.kind == .invalidName)
            // The system opens location files by their declared type.
            var values = created
            values.removeAllCachedResourceValues()
            #expect(try values.resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier == "com.apple.generic-internet-location")
        }

        @Test func theExtensionFollowsTheTypeMacOSDeclaresForTheScheme() throws {
            func pathExtension(_ address: String) throws -> String {
                LocationFileJob.pathExtension(for: try #require(URL(string: address)))
            }
            #expect(try pathExtension("smb://server/share") == "inetloc")
            #expect(try pathExtension("SMB://server/share") == "inetloc")
            #expect(try pathExtension("afp://server/share") == "afploc")
            #expect(try pathExtension("ftp://server/pub") == "ftploc")
            #expect(try pathExtension("vnc://server") == "vncloc")
            #expect(try pathExtension("ssh://server") == "inetloc")
            #expect(try pathExtension("mailto:alex@example.com") == "mailloc")
            let smb = try #require(URL(string: "smb://server"))
            let https = try #require(URL(string: "https://example.com"))
            let http = try #require(URL(string: "http://example.com"))
            #expect(LocationFileJob.isLocationAddress(smb))
            #expect(!LocationFileJob.isLocationAddress(https) && !LocationFileJob.isLocationAddress(http))
        }
    }
}
