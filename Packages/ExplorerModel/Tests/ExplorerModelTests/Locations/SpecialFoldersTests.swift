import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// DEV-113, DEV-114, DEV-116: standard folders, the union folders and screenshots.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct SpecialFoldersTests {
    @Test func standardFoldersComeFromTheKnownFolders() async throws {
        let fixture = try await ModelFixture.make()
        let folders = fixture.app.specialFolders
        #expect(folders.url(for: .desktop)?.modelPath == fixture.home + "/Desktop")
        #expect(folders.url(for: .documents)?.modelPath == fixture.home + "/Documents")
        #expect(folders.url(for: .downloads)?.modelPath == fixture.home + "/Downloads")
        #expect(folders.url(for: .movies)?.modelPath == fixture.home + "/Movies")
        #expect(folders.url(for: .home)?.modelPath == fixture.home)
        #expect(folders.url(for: .library)?.modelPath == fixture.home + "/Library")
        #expect(folders.url(for: .publicFolder)?.modelPath == fixture.home + "/Public")
        #expect(folders.url(for: .applications) == nil)
        #expect(folders.location(for: .applications) == .special(.applications))
        #expect(folders.location(for: .utilities) == .special(.utilities))
        #expect(folders.location(for: .downloads) == .folderLocation(URL(filePath: fixture.home + "/Downloads")))
    }

    @Test func ordersAndSymbolsFollowTheSpecification() {
        #expect(SpecialFolders.thisMacFolders == [.desktop, .documents, .downloads, .music, .pictures, .movies])
        #expect(SpecialFolders.defaultPins == [.home, .desktop, .downloads, .documents, .pictures, .music, .movies])
        #expect(SpecialFolders.symbolName(for: .desktop) == "menubar.dock.rectangle")
        #expect(SpecialFolders.symbolName(for: .documents) == "doc")
        #expect(SpecialFolders.symbolName(for: .downloads) == "arrow.down.circle")
        #expect(SpecialFolders.symbolName(for: .pictures) == "photo")
        #expect(SpecialFolders.symbolName(for: .music) == "music.note")
        #expect(SpecialFolders.symbolName(for: .movies) == "film")
        #expect(SpecialFolders.symbolName(for: .home) == "house")
    }

    @Test func freshProfilesPinTheDefaultFoldersInOrder() async throws {
        let fixture = try await ModelFixture.make()
        let names = fixture.app.stores.quickAccess.pins.compactMap { $0.target.bookmark?.path }.map { ($0 as NSString).lastPathComponent }
        #expect(names == [(fixture.home as NSString).lastPathComponent, "Desktop", "Downloads", "Documents", "Pictures", "Music", "Movies"])
        let symbols = fixture.app.stores.quickAccess.pins.compactMap { pin -> String? in
            guard let bookmark = pin.target.bookmark else { return nil }
            return fixture.app.specialFolders.symbolName(forFolderAt: LibraryLocationProvider.url(of: bookmark, home: fixture.app.homeDirectory))
        }
        #expect(symbols == ["house", "menubar.dock.rectangle", "arrow.down.circle", "doc", "photo", "music.note", "film"])
    }

    @Test func finderUnionRootsAreTheDefaults() {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        #expect(SpecialFolders.defaultRoots(for: .applications, homeDirectory: home).map(\.modelPath)
            == ["/Applications", "/Users/alex/Applications", "/System/Applications"])
        #expect(SpecialFolders.defaultRoots(for: .utilities, homeDirectory: home).map(\.modelPath)
            == ["/Applications/Utilities", "/System/Applications/Utilities"])
        let folders = SpecialFolders(homeDirectory: home, knownFolders: .init())
        #expect(folders.pasteDestination(for: .applications).modelPath == "/Applications")
        #expect(folders.pasteDestination(for: .utilities).modelPath == "/Applications/Utilities")
    }

    @Test func applicationsShowsTheUnionAndPastesIntoTheFirstRoot() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.specialFolderRoots = [.applications: [URL(filePath: root + "/Applications"), URL(filePath: root + "/Missing"),
                                                        URL(filePath: root + "/System/Applications")]]
            fakes.applicationsDestination = URL(filePath: root + "/Applications", directoryHint: .isDirectory)
            fakes.fileSystem.addFolder(root + "/Applications")
            fakes.fileSystem.addFolder(root + "/System/Applications")
            fakes.fileSystem.addFile(root + "/Applications/Safari.app", kind: .package)
            fakes.fileSystem.addFile(root + "/System/Applications/Calculator.app", kind: .package)
        }
        let tab = try await fixture.open(.special(.applications))
        try await fixture.waitForItems(of: tab) { $0.count == 2 }
        #expect(fixture.names(of: tab) == ["Calculator.app", "Safari.app"])
        #expect(fixture.items(of: tab).first { $0.name == "Calculator.app" }?.url.modelPath == fixture.root + "/System/Applications/Calculator.app")
        #expect(tab.capabilities.pasteDestination?.modelPath == fixture.root + "/Applications")
        #expect(tab.capabilities.canPaste && tab.capabilities.itemsComeFromSeveralFolders)
        #expect(tab.capabilities.dropBehavior == .transfer)
        #expect(LocalizationOverride.withLanguage("de") { Location.special(.applications).virtualDisplayName } == "Programme")
    }

    @Test func unionFoldersFollowChangesInEveryRoot() async throws {
        let fixture = try await ModelFixture.make { fakes, root in
            fakes.specialFolderRoots = [.utilities: [URL(filePath: root + "/U1"), URL(filePath: root + "/U2")]]
            fakes.fileSystem.addFolder(root + "/U1")
            fakes.fileSystem.addFolder(root + "/U2")
            fakes.fileSystem.addFile(root + "/U1/Terminal.app", kind: .package)
        }
        let tab = try await fixture.open(.special(.utilities))
        try await fixture.waitForItems(of: tab) { $0.count == 1 }
        try await eventuallyOnMain("the second root is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.root + "/U2") > 0 }
        fixture.fileSystem.addFile(fixture.root + "/U2/Disk Utility.app", kind: .package)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: fixture.root + "/U2/Disk Utility.app")]), in: fixture.root + "/U2")
        try await fixture.waitForItems(of: tab, "the added app appears") { $0.count == 2 }
    }

    @Test func screenshotsFollowThePreferenceWithTheDesktopAsFallback() async throws {
        let fixture = try await ModelFixture.make()
        let folders = fixture.app.specialFolders
        #expect(folders.screenshotFolder().modelPath == fixture.home + "/Desktop")
        fixture.fakes.screenshots.set(URL(filePath: fixture.home + "/Pictures/Screenshots", directoryHint: .isDirectory))
        #expect(folders.screenshotFolder().modelPath == fixture.home + "/Pictures/Screenshots")
        #expect(folders.url(for: .screenshots)?.modelPath == fixture.home + "/Pictures/Screenshots")
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        #expect(SpecialFolders.screenshotFolder(fromPreference: "~/Pictures/Shots/", homeDirectory: home)?.modelPath == "/Users/alex/Pictures/Shots")
        #expect(SpecialFolders.screenshotFolder(fromPreference: "/Volumes/Data/Shots", homeDirectory: home)?.modelPath == "/Volumes/Data/Shots")
        #expect(SpecialFolders.screenshotFolder(fromPreference: "relative", homeDirectory: home) == nil)
    }

    @Test func thePhotosLibraryOpensInPhotosAndIsNeverBrowsed() async throws {
        let fixture = try await ModelFixture.make()
        let library = FileItem(url: URL(filePath: fixture.home + "/Pictures/Photos Library.photoslibrary"), kind: .package, flags: .package)
        #expect(SpecialFolders.isPhotosLibrary(library.url))
        #expect(fixture.app.openIntents.intent(for: library, gesture: .primary) == .openFiles([library.url]))
        #expect(fixture.app.openIntents.intent(for: library, gesture: .middleClick) == .ignore)
    }
}
