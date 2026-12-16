import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// Colon names across the file-system surfaces (NAV-G007): the fixture, display names in the
/// name column, POSIX paths for full-path surfaces and typed paths, NFC/NFD names, an exFAT
/// image and the source lint for path construction.
@Suite(.timeLimit(.minutes(3)))
struct ColonNameFixtureTests {
    @Test func theBuilderCreatesEveryItemAndRemovesItAfterwards() throws {
        var rootPath = ""
        do {
            let fixture = try ColonNameFixture()
            rootPath = fixture.root.path
            for file in ColonNameFixture.files {
                var info = stat()
                #expect(lstat(fixture.path(file), &info) == 0 && info.st_mode & S_IFMT == S_IFREG, "\(file)")
            }
            for folder in ColonNameFixture.folders {
                var info = stat()
                #expect(lstat(fixture.path(folder), &info) == 0 && info.st_mode & S_IFMT == S_IFDIR, "\(folder)")
            }
            let nfc = try POSIX.directoryEntries(fixture.path("nfc")).map(\.name)
            let nfd = try POSIX.directoryEntries(fixture.path("nfd")).map(\.name)
            #expect(nfc.map { Array($0.unicodeScalars) } == [Array(ColonNameFixture.precomposedName.unicodeScalars)])
            #expect(nfd.map { Array($0.unicodeScalars) } == [Array(ColonNameFixture.decomposedName.unicodeScalars)])
        }
        #expect(!rootPath.isEmpty)
        #expect(!POSIX.exists(rootPath))
    }

    @Test func theNameColumnShowsSlashesAndFullPathsKeepColons() async throws {
        let fixture = try ColonNameFixture()
        let items = try await DirectoryLister().items(in: fixture.root)
        var displayNames: [String: String] = [:]
        for item in items { displayNames[item.name] = item.displayName }
        #expect(displayNames["AC:DC.txt"] == "AC/DC.txt")
        #expect(displayNames["Q1:Q2 Folder"] == "Q1/Q2 Folder")
        #expect(displayNames[":"] == "/")
        #expect(displayNames[":leading.txt"] == "/leading.txt")
        #expect(displayNames["trailing:"] == "trailing/")
        #expect(displayNames["a::b.txt"] == "a//b.txt")
        #expect(displayNames["12:30 Meeting.md"] == "12/30 Meeting.md")
        #expect(displayNames["Ratio 16:9.png"] == "Ratio 16/9.png")
        #expect(displayNames["Reports: 2025"] == "Reports/ 2025")
        let folder = try #require(items.first { $0.name == "Q1:Q2 Folder" })
        #expect(Location.normalizedPath(folder.url.path(percentEncoded: false)) == fixture.path("Q1:Q2 Folder"))
        #expect(folder.kind == .folder)
        let inside = try await DirectoryLister().items(in: folder.url)
        let insideNames = Set(inside.map { $0.displayName })
        #expect(insideNames == ["in/side.md", "deeper/x"])
        #expect(inside.first { $0.name == "in:side.md" }?.url.path(percentEncoded: false) == fixture.path("Q1:Q2 Folder/in:side.md"))
        // Finder's hide-extension bit is reported but never hides the extension (NAV-003).
        let notes = try #require(items.first { $0.name == "Notes: v2.rtf" })
        #expect(notes.flags.contains(.extensionHidden))
        #expect(notes.displayName == "Notes/ v2.rtf")
    }

    @Test func typedColonPathsResolveAndTypedSlashPathsDoNot() throws {
        let fixture = try ColonNameFixture()
        let info = PathInfo()
        #expect(try info.canonicalCasePath(fixture.path("Q1:Q2 Folder")) == fixture.path("Q1:Q2 Folder"))
        #expect(try info.canonicalCasePath(fixture.path("q1:q2 folder/IN:SIDE.MD")) == fixture.path("Q1:Q2 Folder/in:side.md"))
        #expect(try info.canonicalCasePath(fixture.path("Reports: 2025/Summary: Final.pdf")) == fixture.path("Reports: 2025/Summary: Final.pdf"))
        do {
            _ = try info.canonicalCasePath(fixture.root.path + "/Q1/Q2 Folder")
            Issue.record("The display form is not a path")
        } catch {
            #expect(error.kind == .notFound)
        }
        // The item named ":" resolves by its POSIX name.
        #expect(try info.canonicalCasePath(fixture.path(":")) == fixture.path(":"))
    }

    @Test func precomposedAndDecomposedNamesResolveToTheStoredForm() async throws {
        let fixture = try ColonNameFixture()
        let info = PathInfo()
        // APFS is normalization-insensitive: typing either form finds the stored one.
        let fromPrecomposed = try info.canonicalCasePath(fixture.path("nfd/" + ColonNameFixture.precomposedName))
        #expect(Array(fromPrecomposed.unicodeScalars) == Array(fixture.path("nfd/" + ColonNameFixture.decomposedName).unicodeScalars))
        let fromDecomposed = try info.canonicalCasePath(fixture.path("nfc/" + ColonNameFixture.decomposedName))
        #expect(Array(fromDecomposed.unicodeScalars) == Array(fixture.path("nfc/" + ColonNameFixture.precomposedName).unicodeScalars))
        // Both display as "Café/Menü.txt" and the listing keeps the stored bytes.
        let nfd = try #require(try await DirectoryLister().items(in: URL(filePath: fixture.path("nfd"))).first)
        let nfc = try #require(try await DirectoryLister().items(in: URL(filePath: fixture.path("nfc"))).first)
        #expect(nfd.displayName == "Café/Menü.txt")
        #expect(nfc.displayName == "Café/Menü.txt")
        #expect(Array(nfd.name.unicodeScalars) == Array(ColonNameFixture.decomposedName.unicodeScalars))
        #expect(Array(nfc.name.unicodeScalars) == Array(ColonNameFixture.precomposedName.unicodeScalars))
    }

    @Test func theCodecRoundTripsRandomNames() {
        var generator = SeededGenerator(seed: 0x4E41_5647)
        let alphabet = Array("ab:/ .é😀1").map(String.init)
        for _ in 0..<1_000 {
            let length = Int.random(in: 1...12, using: &generator)
            let name = (0..<length).map { _ in alphabet.randomElement(using: &generator) ?? "a" }.joined()
            let posix = name.replacingOccurrences(of: "/", with: ":")
            let display = name.replacingOccurrences(of: ":", with: "/")
            #expect(FileNameCodec.posix(fromDisplay: FileNameCodec.display(fromPOSIX: posix)) == posix)
            #expect(FileNameCodec.display(fromPOSIX: FileNameCodec.posix(fromDisplay: display)) == display)
        }
    }

    static let canAttachImages = TestFiles.toolExists("/usr/bin/hdiutil")

    @Test(.enabled(if: ColonNameFixtureTests.canAttachImages))
    func anExFATImageListsTheColonNames() async throws {
        guard let image = DiskImage.make(fileSystem: "ExFAT", sizeMB: 8, volumeName: "COLONS") else { return }
        let volume = try PathInfo().volumeInfo(for: image.mountPoint)
        #expect(volume.fileSystemType == "exfat")
        #expect(volume.volumeClass == .localSlow)
        #expect(!volume.isCaseSensitive)
        do {
            let fixture = try ColonNameFixture(in: image.mountPoint)
            var batches: [ListingBatch] = []
            for try await batch in DirectoryLister().list(fixture.root, options: ListingOptions(includesHiddenItems: false)) { batches.append(batch) }
            let items = batches.flatMap(\.items)
            let networkPolicy = batches.allSatisfy { $0.usesNetworkPolicy }
            #expect(networkPolicy)
            // AppleDouble companions ("._AC:DC.txt") that exFAT needs for metadata stay hidden.
            #expect(!items.contains { $0.name.hasPrefix("._") })
            #expect(items.first { $0.name == "AC:DC.txt" }?.displayName == "AC/DC.txt")
            #expect(items.first { $0.name == "Q1:Q2 Folder" }?.displayName == "Q1/Q2 Folder")
        }
        #expect(image.detach())
    }

    // MARK: Lint (NAV-G001, NAV-G007): path construction goes through the codec

    /// Every production source folder of the repository: `Packages/<Package>/Sources` and
    /// `App/Sources`, keyed by package name ("App" for the app target).
    static func sourceFolders() throws -> [(name: String, url: URL)] {
        let packages = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let root = packages.deletingLastPathComponent()
        var folders: [(String, URL)] = []
        for name in try FileManager.default.contentsOfDirectory(atPath: packages.path).sorted() {
            let sources = packages.appending(components: name, "Sources", directoryHint: .isDirectory) // posix-name: readdir name
            if FileManager.default.fileExists(atPath: sources.path) { folders.append((name, sources)) }
        }
        let app = root.appending(components: "App", "Sources", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: app.path) { folders.append(("App", app)) }
        return folders
    }

    /// The findings of one source folder ("File.swift:12: appending(component: name)").
    static func findings(in sources: URL, checkedCalls: inout Int) throws -> [String] {
        var findings: [String] = []
        let enumerator = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
            for (number, line) in lines.enumerated() {
                for call in Self.pathAppendCalls(in: String(line)) {
                    checkedCalls += 1
                    if !Self.isAllowed(call: call, line: String(line)) {
                        findings.append("\(url.lastPathComponent):\(number + 1): \(call)")
                    }
                }
            }
        }
        return findings
    }

    /// NAV-G001: every path component appended in production code comes from the codec, is a
    /// string literal or carries a `// posix-name: <why>` note, in every package and the app
    /// (the shared test-support module included). There is no baseline: any finding fails.
    @Test func pathComponentsAreAppendedOnlyFromPOSIXNames() throws {
        let folders = try Self.sourceFolders()
        let names = Set(folders.map(\.name))
        #expect(names.isSuperset(of: ["ExplorerCore", "ExplorerFileSystem", "ExplorerOperations", "ExplorerModel", "ExplorerTestSupport", "App"]),
                "the whole source tree is scanned")
        var checkedCalls = 0
        for folder in folders {
            let findings = try Self.findings(in: folder.url, checkedCalls: &checkedCalls)
            #expect(findings.isEmpty, Comment(rawValue: "\(folder.name): path components must come from the codec or carry a posix-name note: \(findings.joined(separator: "; "))"))
        }
        #expect(checkedCalls > 0)
        // The rule itself.
        #expect(!Self.isAllowed(call: "appending(component: displayName)", line: "url.appending(component: displayName)"))
        #expect(Self.isAllowed(call: "appending(component: \"Info.plist\")", line: "url.appending(component: \"Info.plist\")"))
        #expect(Self.isAllowed(call: "appending(component: name)", line: "url.appending(component: name) // posix-name: readdir name"))
        #expect(Self.isAllowed(call: "appendingPathComponent(FileNameCodec.posix(fromDisplay: typed))",
                               line: "url.appendingPathComponent(FileNameCodec.posix(fromDisplay: typed))"))
        #expect(!Self.isAllowed(call: "appendingPathComponent(\"\\(name).txt\")", line: "url.appendingPathComponent(\"\\(name).txt\")"))
        #expect(Self.pathAppendCalls(in: "a.appending(components: \"x\", \"y\", directoryHint: .isDirectory)") == ["appending(components: \"x\", \"y\", directoryHint: .isDirectory)"])
        // A finding names the file and the line.
        let directory = try TemporaryDirectory()
        try directory.createFile("Sources/Sample.swift", contents: "let a = base.appending(component: \"ok\")\nlet b = base.appending(component: typed)\n")
        var sampleCalls = 0
        #expect(try Self.findings(in: directory.url("Sources"), checkedCalls: &sampleCalls) == ["Sample.swift:2: appending(component: typed)"])
        #expect(sampleCalls == 2)
    }

    /// The `appending(component:)`, `appending(components:)` and `appendingPathComponent(_:)`
    /// calls of a line, with their argument text.
    static func pathAppendCalls(in line: String) -> [String] {
        var calls: [String] = []
        for marker in ["appending(component:", "appending(components:", "appendingPathComponent("] {
            var searchStart = line.startIndex
            while let range = line.range(of: marker, range: searchStart..<line.endIndex) {
                let open = line.index(before: range.upperBound)
                var depth = 0
                var end = line.endIndex
                var index = marker.hasSuffix("(") ? open : line[..<range.upperBound].lastIndex(of: "(") ?? open
                while index < line.endIndex {
                    if line[index] == "(" { depth += 1 }
                    if line[index] == ")" {
                        depth -= 1
                        if depth == 0 {
                            end = line.index(after: index)
                            break
                        }
                    }
                    index = line.index(after: index)
                }
                calls.append(String(line[range.lowerBound..<end]))
                searchStart = range.upperBound
            }
        }
        return calls
    }

    /// A call is allowed when its line documents a POSIX name, the name comes from the codec, or
    /// every component is a string literal.
    static func isAllowed(call: String, line: String) -> Bool {
        if line.contains("posix-name:") || call.contains("FileNameCodec.") { return true }
        guard let open = call.firstIndex(of: "("), call.hasSuffix(")") else { return false }
        let arguments = call[call.index(after: open)..<call.index(before: call.endIndex)]
        let parts = arguments.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let components = parts.filter { !$0.hasPrefix("directoryHint:") && !$0.hasPrefix("isDirectory:") }.map { part -> String in
            for label in ["component:", "components:"] where part.hasPrefix(label) {
                return part.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
            }
            return part
        }
        return !components.isEmpty && components.allSatisfy { $0.hasPrefix("\"") && $0.hasSuffix("\"") && !$0.contains("\\(") }
    }
}
