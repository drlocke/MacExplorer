import CoreServices
import Foundation
import Testing
@testable import ExplorerTestSupport

/// Fixture application bundles do not outlive their test in the user's Launch Services
/// database. Every fixture here has its own unique bundle identifier and path; the tests
/// register and unregister only those and otherwise just read the database.
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LaunchServicesCleanupTests {
    /// A minimal application bundle with a unique identifier.
    private static func makeApplication(_ relativePath: String, in directory: TemporaryDirectory) throws -> (url: URL, identifier: String) {
        let identifier = "de.macexplorer.tests.fixture-" + UUID().uuidString.lowercased()
        let app = directory.url(relativePath)
        let name = app.deletingPathExtension().lastPathComponent
        let info: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleName": name, "CFBundleExecutable": name,
            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try directory.createFile(relativePath + "/Contents/Info.plist", data: plist)
        try directory.createFile(relativePath + "/Contents/MacOS/" + name, contents: "#!/bin/sh\nexit 0\n")
        try directory.setPermissions(relativePath + "/Contents/MacOS/" + name, 0o755)
        return (app, identifier)
    }

    /// Whether the user's Launch Services database has a record for the bundle at `url`. The
    /// lookup APIs hide bundles in temporary folders, so this reads the database dump (read
    /// only, about 2 s) and looks for the bundle's own unique path.
    private static func isRegistered(_ url: URL) throws -> Bool {
        let dump = try Fixtures.run(LaunchServicesCleanup.lsregister.path, ["-dump"])
        return dump.contains("path: ") && dump.contains(url.resolvingSymlinksInPath().path + " (")
    }

    @Test func applicationBundlesAreFoundAtEveryDepth() throws {
        let directory = try TemporaryDirectory()
        let top = try Self.makeApplication("Tool.app", in: directory)
        let nested = try Self.makeApplication("Downloads/Deep/Viewer.app", in: directory)
        let helper = try Self.makeApplication("Tool.app/Contents/Library/LoginItems/Helper.app", in: directory)
        try directory.createFile("Notes.app", contents: "a file named like an app")
        try directory.createSymlink("Link.app", to: "Tool.app")
        let found = Set(LaunchServicesCleanup.applicationBundles(in: directory.url).map(\.standardizedFileURL.path))
        #expect(found == Set([top.url, nested.url, helper.url].map(\.standardizedFileURL.path)))
        #expect(LaunchServicesCleanup.applicationBundles(in: top.url).map(\.standardizedFileURL.path).contains(top.url.standardizedFileURL.path))
    }

    /// The registration that reading a fixture app creates is removed again, while the bundle
    /// still exists (so no lookup can hide a stale entry behind a missing file).
    @Test func unregisteringRemovesTheFixturesRegistration() async throws {
        let directory = try TemporaryDirectory()
        let app = try Self.makeApplication("Fixture.app", in: directory)
        #expect(LSRegisterURL(app.url as CFURL, true) == noErr)
        try await eventually(timeout: .seconds(20), interval: .milliseconds(500), "the fixture is registered") { try Self.isRegistered(app.url) }
        LaunchServicesCleanup.unregisterApplications(in: directory.url)
        try await eventually(timeout: .seconds(20), interval: .milliseconds(500), "the fixture is unregistered") { try !Self.isRegistered(app.url) }
        #expect(FileManager.default.fileExists(atPath: app.url.path), "only the registration goes")
    }

    @Test func temporaryDirectoriesUnregisterTheirApplicationsBeforeDeletingThem() async throws {
        var bundle: URL?
        do {
            let directory = try TemporaryDirectory()
            let app = try Self.makeApplication("Downloads/MacExplorer.app", in: directory)
            bundle = app.url.resolvingSymlinksInPath()
            #expect(LSRegisterURL(app.url as CFURL, true) == noErr)
            try await eventually(timeout: .seconds(20), interval: .milliseconds(500), "the fixture is registered") { try Self.isRegistered(app.url) }
            #expect(directory.exists("Downloads/MacExplorer.app"), "the directory lives until here")
        }
        let deleted = try #require(bundle)
        #expect(!FileManager.default.fileExists(atPath: deleted.path))
        // A deleted bundle's record would stay in the database: none may be left.
        try await eventually(timeout: .seconds(20), interval: .milliseconds(500), "nothing stays registered") { try !Self.isRegistered(deleted) }
    }

    @Test func nothingToUnregisterRunsNoTool() throws {
        let directory = try TemporaryDirectory()
        try directory.createTree(["Docs/": "", "Docs/a.txt": "A"])
        #expect(LaunchServicesCleanup.applicationBundles(in: directory.url).isEmpty)
        LaunchServicesCleanup.unregister([])
    }
}
