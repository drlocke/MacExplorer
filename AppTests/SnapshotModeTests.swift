import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The snapshot mode of `make snapshots` (plan §9).
    @Suite(.timeLimit(.minutes(2))) struct SnapshotModeTests {
        @Test func aSessionRendersTheWindowIntoAPNG() async throws {
            let output = try TemporaryDirectory(prefix: "MacExplorerSnapshots")
            let request = LaunchArguments.SnapshotRequest(outputDirectory: output.url, location: "Documents", layout: .details, appearance: nil, name: "session")
            let session = SnapshotSession(request: request, arguments: LaunchArguments(["MacExplorer"]))
            let file = try #require(await session.run())
            defer {
                if let environment = session.environment {
                    let windows = environment.windowFactory.assemblies.values.compactMap(\.window)
                    environment.tearDown()
                    for window in windows { window.close() }
                }
            }
            #expect(file.lastPathComponent == "session.png")
            let image = try #require(NSImage(contentsOf: file))
            #expect(image.size.width >= SnapshotSession.windowSize.width - 1)
            #expect(image.size.height >= SnapshotSession.windowSize.height - 1)
            let environment = try #require(session.environment)
            #expect(environment.configuration.purpose == .snapshot)
            #expect(environment.accessibility.usesOpaqueSurfaces, "glass cannot be rendered, so snapshots use opaque chrome")
            let tab = try #require(environment.app.windows.first?.activeTab)
            #expect(Set(tab.listedNames).isSuperset(of: ["Archive", "Invoices", "Projects", "Meeting notes.md"]))
        }

        /// A snapshot session on one location; the environment is torn down by `body`'s caller.
        static func session(location: String, layout: ViewLayout?) async throws -> (SnapshotSession, AppEnvironment, TemporaryDirectory) {
            let output = try TemporaryDirectory(prefix: "MacExplorerSnapshots")
            let request = LaunchArguments.SnapshotRequest(outputDirectory: output.url, location: location, layout: layout, appearance: nil, name: "check")
            let session = SnapshotSession(request: request, arguments: LaunchArguments(["MacExplorer"]))
            _ = try #require(await session.run())
            return (session, try #require(session.environment), output)
        }

        static func close(_ environment: AppEnvironment) {
            let windows = environment.windowFactory.assemblies.values.compactMap(\.window)
            environment.tearDown()
            for window in windows { window.close() }
        }

        /// The fixture home has the breadcrumb of a real home folder: This Mac › the startup
        /// volume › Users › alex › Documents, not the temporary folder's path.
        @Test func theBreadcrumbStartsLikeARealHomeFolder() async throws {
            let (_, environment, output) = try await Self.session(location: "Documents", layout: nil)
            defer { Self.close(environment); _ = output }
            let tab = try #require(environment.app.windows.first?.activeTab)
            let segments = BreadcrumbModel(location: tab.location, context: environment.app.breadcrumbContext).segments
            #expect(segments.suffix(3).map { $0.location.folderURL?.lastPathComponent } == ["Users", "alex", "Documents"])
            // The `.localized` markers give Users and Documents their localized names, like on a
            // real Mac (the titles follow the test host's language).
            let users = environment.app.homeDirectory.deletingLastPathComponent()
            let documents = environment.app.homeDirectory.appending(component: "Documents", directoryHint: .isDirectory)
            #expect(segments.suffix(3).map(\.title) == [FileManager.default.displayName(atPath: users.path), "alex",
                                                         FileManager.default.displayName(atPath: documents.path)])
            #expect(FileManager.default.fileExists(atPath: users.appending(component: ".localized").path))
            #expect(segments.first?.location == .thisMac)
            #expect(segments.count == 5, "This Mac › startup volume › Users › alex › Documents: \(segments.map(\.title))")
            #expect(!segments.map(\.title).contains("Snapshot"))
        }

        /// A requested layout survives the view resolution of template locations (This Mac).
        @Test func theRequestedLayoutIsAppliedAfterTheViewResolves() async throws {
            let (_, environment, output) = try await Self.session(location: "thismac", layout: .details)
            defer { Self.close(environment); _ = output }
            let tab = try #require(environment.app.windows.first?.activeTab)
            #expect(tab.resolvedView.resolution != nil)
            #expect(tab.viewSettings.layout == .details)
        }

        /// The fixture seeds pictures for the Gallery, a tagged file, a favourite and recents.
        @Test func theFixtureIsSeededForEveryPage() async throws {
            let (_, environment, output) = try await Self.session(location: "Pictures", layout: .largeIcons)
            defer { Self.close(environment); _ = output }
            let tab = try #require(environment.app.windows.first?.activeTab)
            #expect(Set(tab.listedNames) == Set(SnapshotFixture.pictures.map(\.name)))
            let stores = environment.app.stores
            #expect(stores.favorites.favorites.contains { ($0.bookmark.path as NSString).lastPathComponent == SnapshotFixture.favoriteFile })
            for (path, tag) in SnapshotFixture.taggedFiles {
                let tagged = environment.app.homeDirectory.appending(path: "Documents/" + path)
                let tags = try tagged.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
                #expect(tags == [tag.name], "\(path) carries \(tag.name)")
            }
            #expect(stores.tags.entries.map(\.name) == SnapshotFixture.tags.map(\.name), "All Tags and the sidebar list the fixture's tags")
            #expect(stores.tags.entries.map(\.color) == [.green, .blue])
            #expect(environment.app.services.search is SearchEngine)
        }

        @Test func snapshotLocationsResolveInTheFixtureHome() {
            let home = URL(fileURLWithPath: "/tmp/Users/alex", isDirectory: true)
            #expect(SnapshotSession.location(for: "home", home: home) == .home)
            #expect(SnapshotSession.location(for: "ThisMac", home: home) == .thisMac)
            #expect(SnapshotSession.location(for: "Documents", home: home).folderURL?.path == "/tmp/Users/alex/Documents")
            #expect(SnapshotSession.location(for: "~", home: home).folderURL?.path == "/tmp/Users/alex")
            #expect(SnapshotSession.location(for: "/Applications", home: home).folderURL?.path == "/Applications")
            #expect(SnapshotSession.location(for: nil, home: home).folderURL?.lastPathComponent == "Documents")
        }

        @Test func aWindowSnapshotIncludesTheChromeAndTheContent() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let window = try await fixture.openWindow(at: fixture.home)
            await settle(200)
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            let data = try #require(WindowSnapshot.pngData(of: nsWindow))
            let bitmap = try #require(NSBitmapImageRep(data: data))
            #expect(bitmap.pixelsWide == Int(nsWindow.frame.width * nsWindow.backingScaleFactor))
        }

        @Test func theAppBinaryRendersASnapshotAndQuits() async throws {
            let output = try TemporaryDirectory(prefix: "MacExplorerSnapshotProcess")
            let executable = try #require(Bundle.main.executableURL)
            let process = Process()
            process.executableURL = executable
            process.arguments = ["--snapshot", output.url.path, "--snapshot-name", "process", "--snapshot-appearance", "dark",
                                 "-MacExplorerLanguage", "de", "-ApplePersistenceIgnoreState", "YES"]
            // A clean environment: without the test host's variables the child runs the snapshot mode.
            let inherited = ProcessInfo.processInfo.environment
            process.environment = ["HOME": inherited["HOME"] ?? NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let status = await awaitChildExit(process)
            #expect(status == 0)
            #expect(FileManager.default.fileExists(atPath: output.url.appending(component: "process.png").path))
        }
    }
}
