import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The facts behind the context menus that only the app can tell (CMD-282): Burn Disc Image…
    /// and Burn to Disc… appear only while a disc burner is connected. The app merges the
    /// command services' `burnerPresent` into the dispatcher's environment facts at launch, when
    /// the volumes change, when it becomes active and after wake.
    @Suite(.timeLimit(.minutes(2))) struct ContextMenuE2ETests {
        /// The fixture with drive services whose burner the test switches (nothing is ever
        /// burned or ejected).
        func fixture(drives: RecordingDriveServices) async throws -> AppTestFixture {
            let fixture = try await AppTestFixture.make()
            fixture.environment.commandEnvironment.drives = drives
            return fixture
        }

        /// Refreshes the environment facts and waits for the refresh to finish.
        func refreshFacts(_ fixture: AppTestFixture) async throws {
            let generation = fixture.environment.environmentFactsGeneration
            fixture.environment.refreshEnvironmentFacts()
            try await eventuallyOnMain(timeout: .seconds(10), "the facts are refreshed") { fixture.environment.environmentFactsGeneration > generation }
        }

        @Test func burnDiscImageAppearsOnlyWithABurner() async throws {
            let drives = RecordingDriveServices(hasBurner: false)
            let fixture = try await fixture(drives: drives)
            defer { fixture.tearDown() }
            let image = try fixture.file("Downloads/Installer.iso", contents: "CD001")
            let (window, tab) = try await fixture.openKeyWindow(at: image.deletingLastPathComponent())
            try await fixture.select([image], in: tab)
            try await refreshFacts(fixture)
            func burnState() -> CommandState {
                fixture.app.dispatcher.state(of: .driveBurnImage, in: fixture.app.dispatcher.context(for: window, surface: .contextMenu))
            }
            #expect(!fixture.app.dispatcher.environmentFacts().contains(.burnerPresent))
            #expect(burnState().isHidden, "no burner: Burn Disc Image… is not in the menu")

            drives.setHasBurner(true)
            try await refreshFacts(fixture)
            #expect(fixture.app.dispatcher.environmentFacts().contains(.burnerPresent), "the command services' fact reaches the dispatcher")
            #expect(fixture.app.dispatcher.environmentFacts().contains(.continuityCameraAvailable), "the app's own facts stay")
            #expect(!burnState().isHidden)
            #expect(burnState().isEnabled, "Burn Disc Image… is offered on the image")
            let burnToDisc = fixture.app.dispatcher.state(of: .driveBurnToDisc, in: fixture.app.dispatcher.context(for: window, surface: .contextMenu))
            #expect(burnToDisc.isEnabled, "Burn to Disc… is offered on the items")
        }

        /// CMD-282, DEV-034: a `.vhdx` gets the disk-image menu, whose Mount is shown disabled
        /// with the reason (macOS cannot mount VHDX) instead of the plain file menu.
        @Test func aVirtualDiskGetsTheDiskImageMenuWithMountExplained() async throws {
            let drives = RecordingDriveServices(hasBurner: false)
            let fixture = try await fixture(drives: drives)
            defer { fixture.tearDown() }
            let disk = try fixture.file("Downloads/Windows.vhdx", contents: "vhdxfile")
            let (window, tab) = try await fixture.openKeyWindow(at: disk.deletingLastPathComponent())
            try await fixture.select([disk], in: tab)
            let item = try #require(tab.selection.selectedItems.first)
            #expect(MenuTargets.kind(for: [item], in: tab.location) == .diskImage, "the disk-image menu, not the plain file menu")
            let mountItem = ContextMenuLayout.elements(for: .diskImage).first { element in
                if case .item(let menuItem) = element { return menuItem.command == .driveMount }
                return false
            }
            #expect(mountItem != nil, "the disk-image menu has Mount")
            let context = fixture.app.dispatcher.context(for: window, surface: .contextMenu)
            let mount = fixture.app.dispatcher.state(of: .driveMount, in: context)
            #expect(!mount.isHidden, "Mount is in the menu")
            #expect(!mount.isEnabled, "macOS cannot mount VHDX")
            #expect(mount.toolTip == DiskImageSupport.unsupportedTooltip, "Mount explains why: \(mount.toolTip ?? "no tooltip")")
        }

        /// A change of the volumes (a burner with a disc, an unplugged drive) refreshes the facts
        /// without any other trigger (activation and wake run the same refresh).
        @Test func aVolumeChangeRefreshesTheBurnerFact() async throws {
            let drives = RecordingDriveServices(hasBurner: false)
            let fixture = try await fixture(drives: drives)
            defer { fixture.tearDown() }
            try await refreshFacts(fixture)
            #expect(!fixture.app.dispatcher.environmentFacts().contains(.burnerPresent))
            drives.setHasBurner(true)
            let generation = fixture.environment.environmentFactsGeneration
            fixture.app.handle(.volumesChanged(fixture.app.volumes))
            try await eventuallyOnMain(timeout: .seconds(10), "the volume change refreshes the facts") {
                fixture.environment.environmentFactsGeneration > generation && fixture.app.dispatcher.environmentFacts().contains(.burnerPresent)
            }
            drives.setHasBurner(false)
            fixture.app.handle(.volumesChanged(fixture.app.volumes))
            try await eventuallyOnMain(timeout: .seconds(10), "an unplugged burner takes the fact away") {
                !fixture.app.dispatcher.environmentFacts().contains(.burnerPresent)
            }
        }
    }
}
