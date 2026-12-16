import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The localization gate of `make l10n-check` (OPS-G040): `scripts/l10n-check.swift` runs on a
    /// seeded repository in a temporary folder (one package catalog and one source file, nothing of
    /// the real repository is touched) and must fail with one message per seeded rule violation,
    /// and pass on the same repository without them. It runs with the serialized hosted suites,
    /// because the descriptor stress test lowers this process's descriptor limit meanwhile.
    @Suite(.timeLimit(.minutes(3))) struct LocalizationGateTests {
        /// The repository the tests were built from.
        static var repositoryRoot: URL {
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        }

        /// One catalog entry of the seeded catalog: the English and German values (`nil` = missing).
        nonisolated struct Entry {
            var english: String?
            var german: String?
            /// English plural forms (`one`, `other`) instead of a plain value.
            var englishPlural: [String: String]?
            /// German plural forms instead of a plain value.
            var germanPlural: [String: String]?

            init(english: String? = nil, german: String? = nil, englishPlural: [String: String]? = nil, germanPlural: [String: String]? = nil) {
                self.english = english
                self.german = german
                self.englishPlural = englishPlural
                self.germanPlural = germanPlural
            }
        }

        /// A string unit of a catalog.
        static func unit(_ value: String) -> [String: Any] { ["stringUnit": ["state": "translated", "value": value]] }

        /// A plural variation of a catalog.
        static func plural(_ forms: [String: String]) -> [String: Any] {
            ["variations": ["plural": forms.mapValues { unit($0) }]]
        }

        /// Writes a seeded repository: `Packages/Seed/Sources/Seed` with a catalog of `entries` and a
        /// source file that calls `loc` with `usedKeys`.
        static func seed(entries: [String: Entry], usedKeys: [String], in root: URL) throws {
            let sources = root.appending(components: "Packages", "Seed", "Sources", "Seed", directoryHint: .isDirectory)
            let resources = sources.appending(component: "Resources", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
            var strings: [String: Any] = [:]
            for (key, entry) in entries {
                var localizations: [String: Any] = [:]
                if let forms = entry.englishPlural { localizations["en"] = Self.plural(forms) } else if let english = entry.english { localizations["en"] = Self.unit(english) }
                if let forms = entry.germanPlural { localizations["de"] = Self.plural(forms) } else if let german = entry.german { localizations["de"] = Self.unit(german) }
                strings[key] = ["localizations": localizations]
            }
            let catalog: [String: Any] = ["sourceLanguage": "en", "version": "1.0", "strings": strings]
            let data = try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: resources.appending(component: "Seed.xcstrings"))
            let calls = usedKeys.map { "    _ = loc(\"\($0)\")" }.joined(separator: "\n")
            let source = "func seededUsages(count: Int) {\n\(calls)\n}\n"
            try Data(source.utf8).write(to: sources.appending(component: "Seed.swift"))
        }

        /// Runs the gate (with `--release`: also the release gate of OPS-G041) on a seeded
        /// repository and returns its exit status and output.
        static func runGate(on root: URL, release: Bool = false) async throws -> (status: Int32?, output: String) {
            let script = repositoryRoot.appending(components: "scripts", "l10n-check.swift")
            try #require(FileManager.default.fileExists(atPath: script.path), "the gate script exists")
            let log = root.appending(component: "gate.log")
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let handle = try FileHandle(forWritingTo: log)
            defer { try? handle.close() }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            process.arguments = ["swift", script.path] + (release ? ["--release"] : []) + [root.path]
            // Not a test host: no XCTest or injection variables reach the interpreter.
            var environment = ProcessInfo.processInfo.environment.filter { key, _ in !key.hasPrefix("XC") && !key.hasPrefix("DYLD_") && !key.hasPrefix("__XC") }
            environment["LLVM_PROFILE_FILE"] = "/dev/null"
            process.environment = environment
            process.standardOutput = handle
            process.standardError = handle
            try process.run()
            let status = await awaitChildExit(process, timeout: .seconds(120))
            let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            return (status, output)
        }

        /// The entries of a clean catalog: a plain string, a format string and a plural.
        static let cleanEntries: [String: Entry] = [
            "seed.title": Entry(english: "Title", german: "Titel"),
            "seed.named %@": Entry(english: "Named %@", german: "Name %@"),
            "seed.items %lld": Entry(englishPlural: ["one": "%lld item", "other": "%lld items"], germanPlural: ["one": "%lld Objekt", "other": "%lld Objekte"]),
        ]

        /// The `loc` calls of the clean source file.
        static let cleanUsages = ["seed.title", "seed.named \\(name)", "seed.items \\(count)"]

        @Test func aCleanRepositoryPasses() async throws {
            let root = try TemporaryDirectory(prefix: "MacExplorerL10nGate")
            try Self.seed(entries: Self.cleanEntries, usedKeys: Self.cleanUsages, in: root.url)
            let (status, output) = try await Self.runGate(on: root.url)
            #expect(status == 0, "the clean seed passes:\n\(output)")
            #expect(output.contains("Localization OK"))
        }

        @Test func everySeededViolationFailsTheGate() async throws {
            let root = try TemporaryDirectory(prefix: "MacExplorerL10nGate")
            var entries = Self.cleanEntries
            // A missing German value.
            entries["seed.missingGerman"] = Entry(english: "Only English", german: nil)
            // Placeholders that differ.
            entries["seed.placeholders %@"] = Entry(english: "Open %@", german: "Öffnen")
            // An unused key.
            entries["seed.unused"] = Entry(english: "Unused", german: "Unbenutzt")
            // A used key missing from the catalog: `seed.missingFromCatalog` below.
            let usages = Self.cleanUsages + ["seed.missingGerman", "seed.placeholders \\(name)", "seed.missingFromCatalog"]
            try Self.seed(entries: entries, usedKeys: usages, in: root.url)
            let (status, output) = try await Self.runGate(on: root.url)
            #expect(status == 1, "the gate fails:\n\(output)")
            #expect(output.contains("'seed.missingGerman' has no de value"), "missing German value")
            #expect(output.contains("'seed.placeholders %@' placeholders differ"), "placeholder parity")
            #expect(output.contains("key 'seed.unused' is not used in source"), "unused key")
            #expect(output.contains("key 'seed.missingFromCatalog'") && output.contains("is missing from the catalog"), "used key missing from the catalog")
            #expect(!output.contains("seed.title"), "clean keys are not reported")
        }

        @Test func aMissingPluralVariantFailsTheGate() async throws {
            let root = try TemporaryDirectory(prefix: "MacExplorerL10nGate")
            var entries = Self.cleanEntries
            // German has only the "other" form of a pluralized English string.
            entries["seed.files %lld"] = Entry(englishPlural: ["one": "%lld file", "other": "%lld files"], germanPlural: ["other": "%lld Dateien"])
            try Self.seed(entries: entries, usedKeys: Self.cleanUsages + ["seed.files \\(count)"], in: root.url)
            let (status, output) = try await Self.runGate(on: root.url)
            #expect(status == 1, "a missing German plural variant fails the gate:\n\(output)")
            #expect(output.contains("'seed.files %lld' [de plural] lacks the plural form 'one'"), "\(output)")
        }

        /// OPS-G041: `--release` (run by `scripts/build.sh` for Release builds) fails while a
        /// Windows-verbatim glossary concept is unverified; the normal gate ignores the glossary.
        @Test func theReleaseGateFailsOnAnUnverifiedWindowsVerbatimTerm() async throws {
            let root = try TemporaryDirectory(prefix: "MacExplorerL10nGate")
            try Self.seed(entries: Self.cleanEntries, usedKeys: Self.cleanUsages, in: root.url)
            func writeGlossary(status: String) throws {
                let folder = root.url.appending(components: "Packages", "ExplorerCore", "Sources", "ExplorerCore", "Resources", "Localization", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let concepts: [[String: Any]] = [
                    ["id": "seedVerbatim", "english": "New folder", "german": "Neuer Ordner", "forbidden": [String](), "status": status, "isWindowsVerbatim": true],
                    ["id": "seedPlain", "english": "Plain", "german": "Schlicht", "forbidden": [String](), "status": "unverified", "isWindowsVerbatim": false],
                ]
                let data = try JSONSerialization.data(withJSONObject: ["concepts": concepts], options: [.prettyPrinted, .sortedKeys])
                try data.write(to: folder.appending(component: "Glossary.json"))
            }
            try writeGlossary(status: "unverified")
            let (releaseStatus, releaseOutput) = try await Self.runGate(on: root.url, release: true)
            #expect(releaseStatus == 1, "an unverified Windows-verbatim term blocks a release:\n\(releaseOutput)")
            #expect(releaseOutput.contains("'seedVerbatim'"), "\(releaseOutput)")
            #expect(!releaseOutput.contains("seedPlain"), "only Windows-verbatim concepts gate a release")
            let (normalStatus, normalOutput) = try await Self.runGate(on: root.url)
            #expect(normalStatus == 0, "the normal gate does not read the glossary:\n\(normalOutput)")
            try writeGlossary(status: "verified")
            let (verifiedStatus, verifiedOutput) = try await Self.runGate(on: root.url, release: true)
            #expect(verifiedStatus == 0, "a verified glossary passes the release gate:\n\(verifiedOutput)")
            #expect(verifiedOutput.contains("Release gate OK"))
        }
    }
}
