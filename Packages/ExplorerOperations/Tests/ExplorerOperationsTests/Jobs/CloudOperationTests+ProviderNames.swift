import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

extension CloudOperationTests {
    /// Names, sizes and items that providers reject or exclude (OPS-G027): copying into a OneDrive
    /// fixture domain lists what OneDrive can't sync, with the reasons; items excluded from sync
    /// are no error and add a summary line.
    @Suite(.timeLimit(.minutes(3)))
    struct ProviderNames {
        /// A harness with a OneDrive fixture domain at `OneDrive` and the three rejected sources of
        /// the CHECK (POSIX `a:b.txt` is shown as `a/b.txt`) plus an ordinary file.
        static func oneDriveHarness() throws -> EngineHarness {
            let harness = try EngineHarness()
            let domain = try harness.folder("OneDrive")
            harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive", isFolder: true, nameRuleProvider: .oneDrive), for: domain)
            for name in ["a:b.txt", "desktop.ini", "~$x.docx", "ok.txt"] { try harness.file("A/\(name)", name) }
            return harness
        }

        static let sources = ["A/a:b.txt", "A/desktop.ini", "A/~$x.docx", "A/ok.txt"]

        @Test func copyingIntoOneDriveListsTheItemsItCantSync() async throws {
            let harness = try Self.oneDriveHarness()
            harness.interaction.answer(["providerRejects": .skipThese, "busyItems": .copyAnyway])
            let outcome = try await harness.copy(Self.sources, to: "OneDrive")
            // "~$x.docx" is also an Office lock file that the busy check asks about (OPS-G016).
            let asked = harness.interaction.askedQuestions.filter { if case .providerRejects = $0.kind { return true }; return false }
            let question = try #require(asked.first)
            #expect(asked.count == 1)
            guard case .providerRejects(let provider, let issues) = question.kind else {
                Issue.record("expected the provider question, got \(question.kind)")
                return
            }
            #expect(provider == "OneDrive")
            #expect(issues.map(\.name) == ["a/b.txt", "desktop.ini", "~$x.docx"], "names in display form")
            #expect(issues[0].reasons == [.invalidCharacters(["/"])])
            #expect(issues[1].reasons == [.desktopIni])
            #expect(issues[2].reasons == [.officeTemporaryFile])
            let text = texts { (question.title, question.message, question.informativeText) }
            #expect(text.en.0 == "OneDrive can’t sync some of these items")
            #expect(text.de.0 == "OneDrive kann einige dieser Objekte nicht synchronisieren")
            #expect(text.en.1 == "You can rename them automatically, copy them anyway (they then stay on this Mac only) or skip them.")
            let lines = try #require(text.en.2).split(separator: "\n").map(String.init)
            #expect(lines.count == 3)
            #expect(lines[0].hasPrefix("a/b.txt – "))
            #expect(lines[1].hasPrefix("desktop.ini – "))
            #expect(lines[2].hasPrefix("~$x.docx – "))
            let germanLines = try #require(text.de.2).split(separator: "\n")
            #expect(germanLines.count == 3)
            #expect(question.choices == [.renameAutomatically, .copyAnyway, .skipThese])
            #expect(question.defaultChoice == .renameAutomatically && question.safeChoice == .skipThese)
            // Skip These: only the ordinary file arrives.
            #expect(harness.names("OneDrive") == ["ok.txt"])
            #expect(outcome.skippedItems.count == 3)
        }

        @Test func renameAutomaticallyGivesNamesOneDriveAccepts() async throws {
            let harness = try Self.oneDriveHarness()
            harness.interaction.answer(["providerRejects": .renameAutomatically, "busyItems": .copyAnyway])
            let outcome = try await harness.copy(Self.sources, to: "OneDrive")
            #expect(harness.names("OneDrive") == ["_x.docx", "a_b.txt", "desktop_.ini", "ok.txt"])
            #expect(harness.contents("OneDrive/a_b.txt") == "a:b.txt")
            let renamed = outcome.notes.compactMap { note -> String? in
                if case .renamed(let original, let url) = note { return "\(original)→\(url.lastPathComponent)" }
                return nil
            }
            #expect(renamed == ["a/b.txt→a_b.txt", "desktop.ini→desktop_.ini", "~$x.docx→_x.docx"])
            for name in harness.names("OneDrive") {
                #expect(NameValidator.providerReasons(for: FileNameCodec.display(fromPOSIX: name), fileSize: nil, provider: .oneDrive).isEmpty, "\(name)")
            }
        }

        @Test func copyAnywayKeepsTheNames() async throws {
            let harness = try Self.oneDriveHarness()
            harness.interaction.answer(["providerRejects": .copyAnyway, "busyItems": .copyAnyway])
            _ = try await harness.copy(Self.sources, to: "OneDrive")
            #expect(harness.names("OneDrive") == ["a:b.txt", "desktop.ini", "ok.txt", "~$x.docx"])
        }

        @Test func cancelCopiesNothing() async throws {
            let harness = try Self.oneDriveHarness()
            harness.interaction.answer(["providerRejects": .cancel, "busyItems": .copyAnyway])
            let outcome = try await harness.copy(Self.sources, to: "OneDrive")
            #expect(outcome.wasCancelled)
            #expect(harness.names("OneDrive").isEmpty)
        }

        @Test func namesInsideFoldersAreCheckedToo() async throws {
            let harness = try Self.oneDriveHarness()
            try harness.file("A/Folder/CON.txt", "c")
            try harness.file("A/Folder/fine.txt", "f")
            harness.interaction.answer(["providerRejects": .renameAutomatically, "busyItems": .copyAnyway])
            _ = try await harness.copy(["A/Folder"], to: "OneDrive")
            let question = try #require(harness.interaction.askedQuestions.first { if case .providerRejects = $0.kind { return true }; return false })
            guard case .providerRejects(_, let issues) = question.kind else { return }
            #expect(issues.map(\.name) == ["CON.txt"])
            #expect(issues.first?.reasons == [.reservedName("CON")])
            #expect(harness.names("OneDrive/Folder") == ["CON_.txt", "fine.txt"])
        }

        @Test func otherDestinationsAreNotChecked() async throws {
            let harness = try Self.oneDriveHarness()
            try harness.folder("Local")
            let cloud = try harness.folder("Dropbox")
            harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "Dropbox", isFolder: true), for: cloud)
            harness.interaction.answer(["busyItems": .copyAnyway])
            _ = try await harness.copy(Self.sources, to: "Local")
            _ = try await harness.copy(Self.sources, to: "Dropbox")
            #expect(!harness.interaction.askedQuestions.contains { if case .providerRejects = $0.kind { return true }; return false })
            #expect(harness.names("Dropbox").count == 4)
        }

        @Test func itemsExcludedFromSyncAddASummaryLineInsteadOfAnError() async throws {
            let harness = try EngineHarness()
            let domain = try harness.folder("OneDrive")
            harness.ubiquity.set(UbiquityInfo(isUbiquitous: true, providerName: "OneDrive", isFolder: true, nameRuleProvider: .oneDrive), for: domain)
            try harness.file("A/local.txt", "l")
            harness.setXattr("A/local.txt", UbiquityInfo.ignoreAttribute, Data([1]))
            try harness.file("A/notes.txt", "n")
            let outcome = try await harness.copy(["A/local.txt", "A/notes.txt"], to: "OneDrive")
            #expect(harness.interaction.askedQuestions.isEmpty, "excluded items are no error")
            #expect(outcome.failures.isEmpty)
            #expect(harness.names("OneDrive") == ["local.txt", "notes.txt"])
            let note = try #require(outcome.notes.first { if case .notSyncedByProvider = $0 { return true }; return false })
            #expect(note == .notSyncedByProvider(count: 1, providerName: "OneDrive"))
            let text = texts { note.text }
            #expect(text.en == "1 item won’t be synced by OneDrive")
            #expect(text.de == "1 Objekt wird von OneDrive nicht synchronisiert")
            let many = texts { OperationNote.notSyncedByProvider(count: 3, providerName: "iCloud Drive").text }
            #expect(many.en == "3 items won’t be synced by iCloud Drive")
            #expect(many.de == "3 Objekte werden von iCloud Drive nicht synchronisiert")
        }

        @Test func noSyncFoldersCountOnceWithTheirContents() async throws {
            let harness = try EngineHarness()
            let domain = try harness.folder("Cloud")
            harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, providerName: "iCloud Drive", isFolder: true), for: domain)
            try harness.file("A/Build.nosync/x.o", "x")
            try harness.file("A/Build.nosync/y.o", "y")
            let outcome = try await harness.copy(["A/Build.nosync"], to: "Cloud")
            #expect(outcome.notes.contains(.notSyncedByProvider(count: 1, providerName: "iCloud Drive")))
            #expect(harness.names("Cloud/Build.nosync") == ["x.o", "y.o"])
        }

        @Test func theSystemFactsKnowOneDriveDomains() throws {
            let directory = try TemporaryDirectory()
            let info = SystemUbiquityInfo(homeDirectory: directory.url)
            let personal = try directory.createFolder("Library/CloudStorage/OneDrive-Personal/Documents")
            let business = try directory.createFolder("Library/CloudStorage/OneDrive-SharedLibraries-Contoso/Team")
            let google = try directory.createFolder("Library/CloudStorage/GoogleDrive-alex@example.com/My Drive")
            let personalInfo = info.info(for: personal)
            #expect(personalInfo.isUbiquitous && !personalInfo.isInICloudDrive)
            #expect(personalInfo.nameRuleProvider == .oneDrive)
            #expect(personalInfo.providerName != nil)
            #expect(info.info(for: business).nameRuleProvider == .oneDrive, "SharePoint libraries follow OneDrive's rules")
            #expect(info.info(for: google).nameRuleProvider == nil)
            #expect(info.info(for: try directory.createFolder("Local")).nameRuleProvider == nil)
            #expect(SystemUbiquityInfo.providerName(ofDomainFolder: "OneDrive-Personal") == "OneDrive")
            let excluded = try directory.createFile("Local/cache.nosync")
            #expect(info.isExcludedFromSync(excluded))
            #expect(!info.isExcludedFromSync(try directory.createFile("Local/plain.txt")))
        }
    }
}
