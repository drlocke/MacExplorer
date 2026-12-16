import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The `mxopen` command (DEV-129): its options, the URL encoding of paths and the app's
    /// handling of the URLs it produces. `open` is replaced by a stub that records its arguments.
    @Suite(.timeLimit(.minutes(2))) struct MxopenScriptTests {
        /// The script in the repository.
        static var script: URL {
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(components: "App", "CommandLine", "mxopen")
        }

        /// The copy inside the app bundle that the Homebrew cask links (D-107).
        static var bundledScript: URL {
            get throws { try #require(Bundle.main.url(forResource: "mxopen", withExtension: nil)) }
        }

        /// Runs mxopen with a recording `open`; returns the exit status, the recorded arguments
        /// and the standard output. `executable` runs another copy of the script (or a link to
        /// it) directly through its `#!` line, as a shell finds it on the `PATH`.
        ///
        /// `Process` passes arguments and the environment in their decomposed file-system form, so
        /// an argument whose exact bytes matter (a precomposed Ü, as a shell passes it) is read
        /// from a file by the shell (`verbatim`).
        static func run(_ arguments: [String], verbatim: String? = nil, executable: URL? = nil, in directory: URL) throws -> (status: Int32, openArguments: [String], output: String) {
            let record = directory.appending(component: "open-arguments.txt")
            try? FileManager.default.removeItem(at: record)
            let stub = directory.appending(component: "stub-open")
            try Data("#!/bin/sh\nfor argument in \"$@\"; do printf '%s\\n' \"$argument\"; done > \"\(record.path)\"\n".utf8).write(to: stub)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            var environment = ["MXOPEN_OPEN": stub.path, "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
            if let executable {
                process.executableURL = executable
                process.arguments = arguments
            } else if let verbatim {
                let file = directory.appending(component: "verbatim-argument.txt")
                try Data(verbatim.utf8).write(to: file)
                environment["MXOPEN_VERBATIM_FILE"] = file.path
                process.arguments = ["-c", "exec /bin/zsh \"$0\" \"$@\" \"$(<$MXOPEN_VERBATIM_FILE)\"", script.path] + arguments
            } else {
                process.arguments = [script.path] + arguments
            }
            process.currentDirectoryURL = directory
            process.environment = environment
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let recorded = (try? String(contentsOf: record, encoding: .utf8)).map { $0.split(separator: "\n").map(String.init) } ?? []
            return (process.terminationStatus, recorded, String(decoding: data, as: UTF8.self))
        }

        @Test func helpListsTheOptionsAndExitsWithZero() throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerMxopen")
            let result = try Self.run(["--help"], in: directory.url)
            #expect(result.status == 0)
            for option in ["[path]", "-R", "--select", "--new-window", "--tab", "--help"] {
                #expect(result.output.contains(option), "the usage lists \(option)")
            }
            #expect(result.openArguments.isEmpty, "--help opens nothing")
            #expect(try Self.run(["--bogus"], in: directory.url).status == 64)
        }

        @Test func pathsBecomeEncodedMacExplorerURLs() throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerMxopen")
            let open = try Self.run([], verbatim: "/Users/Shared/Q&A #1/\u{00DC}bersicht", in: directory.url)
            #expect(open.status == 0)
            #expect(open.openArguments == ["-b", "de.macexplorer.MacExplorer", "macexplorer://open?path=%2FUsers%2FShared%2FQ%26A%20%231%2F%C3%9Cbersicht"])
            let reveal = try Self.run(["-R", "/tmp/a b.txt"], in: directory.url)
            #expect(reveal.openArguments.last == "macexplorer://reveal?path=%2Ftmp%2Fa%20b.txt")
            #expect(try Self.run(["--new-window", "/tmp"], in: directory.url).openArguments.last == "macexplorer://open?path=%2Ftmp&newWindow=1")
            #expect(try Self.run(["--tab", "/tmp"], in: directory.url).openArguments.last == "macexplorer://open?path=%2Ftmp&tab=1")
            let current = try Self.run([], in: directory.url)
            let name = directory.url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? ""
            let url = try #require(current.openArguments.last)
            #expect(url.hasPrefix("macexplorer://open?path=%2F") && url.hasSuffix("%2F" + name), "the default is the current folder: \(url)")
            #expect(try Self.run(["--select"], in: directory.url).status == 64, "--select needs a path")
        }

        /// D-107: the app bundles mxopen as `Contents/Resources/mxopen`, a regular file that is
        /// executable for everyone (Homebrew would otherwise `chmod` it and break the signature's
        /// seal) and identical to the script `make install-cli` installs.
        @Test func theAppBundlesTheExecutableScript() throws {
            let bundled = try Self.bundledScript
            let attributes = try FileManager.default.attributesOfItem(atPath: bundled.path)
            #expect(attributes[.type] as? FileAttributeType == .typeRegular, "a file, not a link")
            let permissions = try #require(attributes[.posixPermissions] as? NSNumber).intValue
            #expect(permissions & 0o755 == 0o755, "mode \(String(permissions, radix: 8)) is not 0755")
            #expect(try Data(contentsOf: bundled) == Data(contentsOf: Self.script), "the bundled copy is App/CommandLine/mxopen")
        }

        /// D-107: Homebrew links the bundled copy into its bin folder. Run through that link, it
        /// still addresses MacExplorer by bundle identifier and produces the same URLs.
        @Test func theBundledScriptWorksThroughASymbolicLink() throws {
            let directory = try TemporaryDirectory(prefix: "MacExplorerMxopen")
            let bin = directory.url.appending(component: "bin", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let link = bin.appending(component: "mxopen")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: try Self.bundledScript)
            let tab = try Self.run(["--tab", "/tmp"], executable: link, in: directory.url)
            #expect(tab.status == 0)
            #expect(tab.openArguments == ["-b", "de.macexplorer.MacExplorer", "macexplorer://open?path=%2Ftmp&tab=1"])
            let reveal = try Self.run(["-R", "/tmp/a b.txt"], executable: link, in: directory.url)
            #expect(reveal.openArguments.last == "macexplorer://reveal?path=%2Ftmp%2Fa%20b.txt")
            #expect(try Self.run(["--help"], executable: link, in: directory.url).output.contains("--new-window"))
        }

        /// The app lands in the folder whose URL mxopen produced (the encodings agree).
        @Test func theAppOpensTheFolderOfTheProducedURL() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Q&A #1/\u{00DC}bersicht")
            let result = try Self.run([folder.path], in: fixture.directory.url)
            let url = try #require(result.openArguments.last)
            let entry = ExternalEntryPoints(app: fixture.app)
            var outcome: URLSchemeHandler.Outcome?
            entry.urls.onHandled = { _, handled in outcome = handled }
            entry.urls.handle(url)
            await entry.requests.waitUntilIdle()
            #expect(outcome == .opened)
            #expect(fixture.app.allTabs.first?.location.folderURL?.lastPathComponent.precomposedStringWithCanonicalMapping == "\u{00DC}bersicht")
        }

        /// RFC 3986 unreserved characters (what mxopen leaves unencoded).
        static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    }
}
