import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-012: a read-only volume's tile has a lock badge (spoken "read-only"), drops into it are
/// refused and dragging out of it always copies.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ReadOnlyVolumeTests {
    /// Mounts a read-only "ISO" and a writable "USB"; returns the ISO's mount point.
    @discardableResult
    private func mount(_ fixture: BrowserFixture) async throws -> URL {
        let iso = FakeVolumeEvents.volume(name: "ISO", mountPoint: fixture.root + "/Volumes/ISO", uuid: "ISO", isReadOnly: true)
        let usb = FakeVolumeEvents.volume(name: "USB", mountPoint: fixture.root + "/Volumes/USB", uuid: "USB")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [iso, usb])))
        try await eventuallyOnMain("the volumes are listed") { fixture.app.volumes.volumes.count == 2 }
        return iso.mountPoint
    }

    @Test func theTileOfAReadOnlyVolumeHasALockBadge() async throws {
        let fixture = try await BrowserFixture.make()
        try await mount(fixture)
        try await fixture.open(location: .thisMac)
        try await eventuallyOnMain("This Mac lists the drives") {
            let names = Set(fixture.grid?.snapshot.items.map(\.name) ?? [])
            return names.isSuperset(of: ["ISO", "USB"]) && fixture.tab.resolvedView.resolution != nil
        }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        func tile(_ name: String) throws -> GridItemView {
            let id = try #require(grid.snapshot.items.first { $0.name == name }?.id)
            return try #require(grid.position(of: id).flatMap { grid.view(at: $0) })
        }
        let iso = try tile("ISO")
        let usb = try tile("USB")
        #expect(iso.configuration?.item.flags.contains(.readOnly) == true)
        #expect(iso.iconView.badgePlan.badges.contains { $0.kind == .readOnlyVolume })
        #expect(iso.iconView.accessibilityBadgeStates.contains(ItemBadgeKind.readOnlyVolumeDescription))
        #expect(!usb.iconView.badgePlan.badges.contains { $0.kind == .readOnlyVolume })
        // The lock sits in the top-right corner of the icon.
        let lock = try #require(iso.iconView.badgePlan.badges.first { $0.kind == .readOnlyVolume })
        #expect(lock.frame.midX > iso.iconView.iconRect.midX && lock.frame.midY > iso.iconView.iconRect.midY)
        // VoiceOver hears the state with the drive's name.
        let isoID = try #require(grid.snapshot.items.first { $0.name == "ISO" }?.id)
        let label = try #require(grid.accessibilityDescriptor(for: isoID)?.label)
        #expect(label.contains(ItemBadgeKind.readOnlyVolumeDescription))
        LocalizationOverride.$language.withValue("en") { #expect(ItemBadgeKind.readOnlyVolumeDescription == "read-only") }
        LocalizationOverride.$language.withValue("de") { #expect(ItemBadgeKind.readOnlyVolumeDescription == "schreibgeschützt") }
    }

    @Test func dropsIntoAReadOnlyVolumeAreRefusedAndItsItemsAreCopiedOut() async throws {
        let fixture = try await BrowserFixture.make()
        let isoMount = try await mount(fixture)
        let isoPath = isoMount.browserPath
        fixture.fileSystem.addFolder(isoPath)
        fixture.fileSystem.addFile(isoPath + "/readme.txt")
        fixture.folders(["Target"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")

        // Inside the read-only volume, nothing can be dropped.
        try await fixture.open(location: .folder(isoMount))
        let into = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], window: fixture.hostWindow)
        defer { into.release() }
        let refused = fixture.context.dropTarget.proposal(for: into, over: nil, modifierFlags: [])
        #expect(refused.operation.isEmpty)
        #expect(refused.description == nil)

        // Dragging its file onto a folder elsewhere copies, also with ⌘ (move is impossible).
        let window = await fixture.app.openWindow(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(try #require(window.activeTab))
        try await fixture.present(window)
        let target = try #require(fixture.tab.contents.item(withID: fixture.rowID("Target")))
        let out = FakeDraggingInfo(urls: [URL(filePath: isoPath + "/readme.txt")], window: fixture.hostWindow)
        defer { out.release() }
        let plain = fixture.context.dropTarget.proposal(for: out, over: target, modifierFlags: [])
        #expect(plain.operation == .copy)
        #expect(plain.description?.operation == .copy)
        let forced = fixture.context.dropTarget.proposal(for: out, over: target, modifierFlags: .command)
        #expect(forced.operation == .copy)
        guard case .transfer(_, let destination, _) = forced.action else { Issue.record("no transfer"); return }
        #expect(destination.browserPath == fixture.home + "/Documents/Target")
    }
}
