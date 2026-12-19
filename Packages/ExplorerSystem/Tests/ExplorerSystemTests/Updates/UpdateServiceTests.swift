import ExplorerCore
import ExplorerTestSupport
import Foundation
import Synchronization
import Testing
@testable import ExplorerSystem

/// Serves the release feed and files from memory.
final class FakeUpdateTransport: UpdateTransport, @unchecked Sendable {
    // @unchecked: the dictionaries are written before the service runs.
    var responses: [URL: Data] = [:]
    func data(from url: URL) async throws -> Data {
        guard let data = responses[url] else { throw URLError(.fileDoesNotExist) }
        return data
    }
    func download(_ url: URL, to destination: URL) async throws {
        try await data(from: url).write(to: destination)
    }
}

/// Plays hdiutil (attach creates the mounted app) and ditto (copies), and records the calls.
final class FakeUpdateTools: ProcessRunning, @unchecked Sendable {
    // @unchecked: `mountedApp` is set before the service runs; `calls` is locked.
    var mountedVersion = "1.1.0"
    var mountedIdentifier = "de.macexplorer.MacExplorer"
    private let recorded = Mutex<[String]>([])
    var calls: [String] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(([request.executable.lastPathComponent] + request.arguments.prefix(1)).joined(separator: " ")) }
        switch (request.executable.lastPathComponent, request.arguments.first) {
        case ("hdiutil", "attach"):
            guard let index = request.arguments.firstIndex(of: "-mountpoint") else { return ProcessResult(exitStatus: 1) }
            let mount = URL(fileURLWithPath: request.arguments[index + 1])
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            try AppBundleFixture.make(in: mount, name: "MacExplorer", bundleIdentifier: mountedIdentifier, version: mountedVersion)
        case ("ditto", _):
            try FileManager.default.copyItem(at: URL(fileURLWithPath: request.arguments[0]), to: URL(fileURLWithPath: request.arguments[1]))
        default:
            break
        }
        return ProcessResult(exitStatus: 0)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

struct FakeUpdateSignature: UpdateSignatureChecking {
    var canVerify = true
    var accepts = true
    func verify(_ url: URL) -> Bool { accepts }
}

final class RecordingDetachedLauncher: DetachedLaunching, @unchecked Sendable {
    // @unchecked: written by the service, read after it returned.
    var launches: [(executable: URL, arguments: [String], environment: [String: String])] = []
    func launch(_ executable: URL, arguments: [String], environment: [String: String]) throws {
        launches.append((executable, arguments, environment))
    }
}

@Suite(.timeLimit(.minutes(2)))
struct UpdateServiceTests {
    static let feed = URL(string: "https://example.invalid/releases/latest")!
    static let image = URL(string: "https://example.invalid/MacExplorer-1.1.0.dmg")!
    static let checksum = URL(string: "https://example.invalid/MacExplorer-1.1.0.dmg.sha256")!

    static func releaseJSON(tag: String = "v1.1.0", assets: [String] = ["MacExplorer-1.1.0.dmg", "MacExplorer-1.1.0.dmg.sha256"]) -> Data {
        let list = assets.map { #"{"name":"\#($0)","browser_download_url":"https://example.invalid/\#($0)"}"# }.joined(separator: ",")
        return Data(#"{"tag_name":"\#(tag)","html_url":"https://example.invalid/release","body":"Fixes.","assets":[\#(list)]}"#.utf8)
    }

    struct Fixture {
        let directory: TemporaryDirectory
        let applications: URL
        let app: URL
        let transport = FakeUpdateTransport()
        let tools = FakeUpdateTools()
        let launcher = RecordingDetachedLauncher()
        let prefix: URL

        init() throws {
            directory = try TemporaryDirectory(prefix: "MacExplorerUpdate")
            applications = try directory.createFolder("Applications")
            app = try AppBundleFixture.make(in: applications, name: "MacExplorer", bundleIdentifier: "de.macexplorer.MacExplorer", version: "1.0.3")
            prefix = try directory.createFolder("homebrew")
            let imageData = Data("disk image".utf8)
            transport.responses[UpdateServiceTests.feed] = UpdateServiceTests.releaseJSON()
            transport.responses[UpdateServiceTests.image] = imageData
            let digest = try Self.digest(of: imageData, in: directory.url)
            transport.responses[UpdateServiceTests.checksum] = Data("\(digest)  MacExplorer-1.1.0.dmg\n".utf8)
        }

        static func digest(of data: Data, in folder: URL) throws -> String {
            let file = folder.appending(component: "digest-input")
            try data.write(to: file)
            return try UpdateService.sha256(of: file)
        }

        func service(version: String? = "1.0.3", signature: FakeUpdateSignature = FakeUpdateSignature()) -> UpdateService {
            UpdateService(bundleURL: app, bundleIdentifier: "de.macexplorer.MacExplorer", currentVersion: version, feed: UpdateServiceTests.feed,
                          transport: transport, runner: tools, launcher: launcher, signature: signature, homebrewPrefixes: [prefix],
                          temporaryDirectory: directory.url.appending(component: "tmp"), logDirectory: directory.url.appending(component: "Logs"))
        }

        func stagingFolders() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: applications.path).filter { $0.hasPrefix(".MacExplorer-update-") }
        }
    }

    @Test func versionsCompareNumerically() {
        #expect(AppVersion("v1.0.10")! > AppVersion("1.0.9")!)
        #expect(AppVersion("1.1") == AppVersion("1.1.0"))
        #expect(AppVersion("2.0.0")! > AppVersion("1.99.99")!)
        #expect(AppVersion("1.0.3")?.description == "1.0.3")
        for invalid in ["", "1.0-beta", "1..0", "x", "1.0.0.0.0", "-1.0"] { #expect(AppVersion(invalid) == nil, "\(invalid)") }
    }

    @Test func theFeedNamesTheDiskImageAndItsChecksum() throws {
        let update = try UpdateService.parseRelease(Self.releaseJSON())
        #expect(update.version == AppVersion("1.1.0"))
        #expect(update.diskImage == Self.image)
        #expect(update.checksum == Self.checksum)
        #expect(update.releaseNotes == "Fixes.")
        #expect(throws: UpdateFailure.self) { try UpdateService.parseRelease(Self.releaseJSON(assets: ["MacExplorer-1.1.0.dmg"])) }
        #expect(throws: UpdateFailure.self) { try UpdateService.parseRelease(Self.releaseJSON(tag: "nightly")) }
    }

    @Test func onlyANewerReleaseIsAnUpdate() async throws {
        let fixture = try Fixture()
        #expect(try await fixture.service(version: "1.0.3").availableUpdate()?.version == AppVersion("1.1.0"))
        #expect(try await fixture.service(version: "1.1.0").availableUpdate() == nil)
        #expect(try await fixture.service(version: "2.0.0").availableUpdate() == nil)
        fixture.transport.responses[Self.feed] = nil
        let error = await #expect(throws: UpdateFailure.self) { try await fixture.service().availableUpdate() }
        #expect(error?.reason == .network)
    }

    @Test func anAdHocBuildDoesNotUpdate() throws {
        let fixture = try Fixture()
        #expect(fixture.service().supportsUpdates)
        #expect(!fixture.service(signature: FakeUpdateSignature(canVerify: false)).supportsUpdates)
        #expect(!fixture.service(version: nil).supportsUpdates)
    }

    @Test func aHomebrewCaskIsUpdatedWithHomebrew() async throws {
        let fixture = try Fixture()
        #expect(await fixture.service().installation() == .diskImage)
        try FileManager.default.createDirectory(at: fixture.prefix.appending(components: "Caskroom", "macexplorer", "1.0.3"), withIntermediateDirectories: true)
        let brew = fixture.prefix.appending(components: "bin", "brew")
        try FileManager.default.createDirectory(at: brew.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: brew)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)
        let service = fixture.service()
        #expect(await service.installation() == .homebrew(brew: brew))
        let update = try UpdateService.parseRelease(Self.releaseJSON())
        let prepared = try await service.prepare(update)
        #expect(prepared == .homebrew(brew: brew, app: fixture.app))
        #expect(fixture.tools.calls.isEmpty, "Homebrew downloads the update itself")
        try service.launchInstaller(prepared, waitingFor: 4242)
        let launch = try #require(fixture.launcher.launches.first)
        #expect(launch.executable.path == "/bin/sh")
        #expect(Array(launch.arguments.dropFirst(3)) == ["4242", brew.path, fixture.app.path, fixture.directory.url.appending(components: "Logs", "update.log").path])
        #expect(launch.environment["PATH"]?.hasPrefix(brew.deletingLastPathComponent().path) == true)
    }

    @Test func theDiskImageIsCheckedAndStagedNextToTheApp() async throws {
        let fixture = try Fixture()
        let service = fixture.service()
        let update = try #require(try await service.availableUpdate())
        let prepared = try await service.prepare(update)
        guard case .replace(let newApp, let target, let staging) = prepared else {
            Issue.record("expected a replacement, got \(prepared)")
            return
        }
        #expect(target == fixture.app)
        #expect(staging.deletingLastPathComponent().standardizedFileURL == fixture.applications.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: newApp.appending(components: "Contents", "Info.plist").path))
        let calls = fixture.tools.calls
        #expect(calls.count == 3 && calls.first == "hdiutil attach" && calls[1].hasPrefix("ditto ") && calls.last == "hdiutil detach", "\(calls)")
        let downloads = fixture.directory.url.appending(components: "tmp", "MacExplorer", "Update").path
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: downloads)) ?? []
        #expect(leftovers.isEmpty, "the download is removed")
        try service.launchInstaller(prepared, waitingFor: 4242)
        let launch = try #require(fixture.launcher.launches.first)
        #expect(Array(launch.arguments.dropFirst(3).prefix(4)) == ["4242", newApp.path, fixture.app.path, staging.path])
    }

    @Test func aWrongChecksumStagesNothing() async throws {
        let fixture = try Fixture()
        fixture.transport.responses[Self.checksum] = Data(String(repeating: "0", count: 64).utf8)
        let update = try UpdateService.parseRelease(Self.releaseJSON())
        let error = await #expect(throws: UpdateFailure.self) { try await fixture.service().prepare(update) }
        #expect(error?.reason == .checksumMismatch)
        #expect(fixture.tools.calls.isEmpty, "nothing is mounted")
        #expect(try fixture.stagingFolders().isEmpty)
    }

    @Test func aForeignSignatureOrVersionStagesNothing() async throws {
        let update = try UpdateService.parseRelease(Self.releaseJSON())
        let foreign = try Fixture()
        let error = await #expect(throws: UpdateFailure.self) { try await foreign.service(signature: FakeUpdateSignature(accepts: false)).prepare(update) }
        #expect(error?.reason == .signatureMismatch)
        #expect(try foreign.stagingFolders().isEmpty)
        #expect(foreign.tools.calls.last == "hdiutil detach", "the disk image is ejected again")

        let wrongVersion = try Fixture()
        wrongVersion.tools.mountedVersion = "1.0.9"
        let versionError = await #expect(throws: UpdateFailure.self) { try await wrongVersion.service().prepare(update) }
        #expect(versionError?.reason == .installerFailed)
        #expect(try wrongVersion.stagingFolders().isEmpty)
    }

    @Test func aReadOnlyFolderIsReported() async throws {
        let fixture = try Fixture()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: fixture.applications.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.applications.path) }
        let update = try UpdateService.parseRelease(Self.releaseJSON())
        let error = await #expect(throws: UpdateFailure.self) { try await fixture.service().prepare(update) }
        guard case .notWritable(let folder)? = error?.reason else {
            Issue.record("expected notWritable, got \(String(describing: error))")
            return
        }
        #expect(folder.standardizedFileURL.path == fixture.applications.standardizedFileURL.path)
    }

    /// The real replace script with a process that has already quit and a fake `open`.
    @Test func theReplaceScriptSwapsTheBundlesAndOpensTheApp() async throws {
        let fixture = try Fixture()
        let staging = try fixture.directory.createFolder("Applications/.MacExplorer-update-test")
        let newApp = try AppBundleFixture.make(in: staging, name: "MacExplorer", bundleIdentifier: "de.macexplorer.MacExplorer", version: "1.1.0")
        let bin = try fixture.directory.createFolder("bin")
        let opened = fixture.directory.url.appending(component: "opened")
        try Data("#!/bin/sh\necho \"$1\" > '\(opened.path)'\n".utf8).write(to: bin.appending(component: "open"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(component: "open").path)
        let log = fixture.directory.url.appending(component: "update.log")
        var environment = ProcessRunner.minimalEnvironment
        environment["PATH"] = bin.path + ":/usr/bin:/bin"
        let result = try await ProcessRunner().run(ProcessRequest(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", UpdateService.replaceScript, "macexplorer-update", "999999", newApp.path, fixture.app.path, staging.path, log.path],
            environment: environment, timeout: .seconds(30)))
        #expect(result.exitStatus == 0)
        let info = try #require(NSDictionary(contentsOf: fixture.app.appending(components: "Contents", "Info.plist")))
        #expect(info["CFBundleShortVersionString"] as? String == "1.1.0")
        #expect(!FileManager.default.fileExists(atPath: staging.path), "the staging folder and the previous copy are removed")
        #expect(try String(contentsOf: opened, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == fixture.app.path)
        #expect(try String(contentsOf: log, encoding: .utf8).contains("updated"))
    }
}
