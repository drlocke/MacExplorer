import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// DEV-024: a disk that is locked by its encryption shows the padlock on This Mac and VoiceOver
/// says so; other unmounted disks do not.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct LockedDiskTests {
    @Test func aLockedEncryptedDiskShowsThePadlock() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewHideEmptyDrives.name: .bool(false)])
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [], unmountedDisks: [
            .init(bsdName: "disk5s1", volumeName: "Vault", isMountable: true, isLockedEncryptedVolume: true),
            .init(bsdName: "disk6s1", volumeName: "Card", isMountable: true),
        ])))
        try await eventuallyOnMain("the disks are known") { fixture.app.volumes.unmountedDisks.count == 2 }
        try await fixture.open(location: .thisMac)
        try await eventuallyOnMain("This Mac lists the disks") {
            fixture.fakes.scheduler.advance(by: 0.1)
            let names = Set(fixture.grid?.snapshot.items.map(\.name) ?? [])
            return names.isSuperset(of: ["Vault", "Card"])
        }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        func tile(_ name: String) throws -> GridItemView {
            let id = try #require(grid.snapshot.items.first { $0.name == name }?.id)
            return try #require(grid.position(of: id).flatMap { grid.view(at: $0) })
        }
        let vault = try tile("Vault")
        #expect(vault.iconView.content?.isEncrypted == true)
        #expect(vault.iconView.badgePlan.badges.contains { $0.kind == .icon(.locked) })
        #expect(!(try tile("Card")).iconView.badgePlan.badges.contains { $0.kind == .icon(.locked) })
        let vaultID = try #require(grid.snapshot.items.first { $0.name == "Vault" }?.id)
        let lockedWord = IconBadge.locked.accessibilityDescription
        #expect(grid.accessibilityDescriptor(for: vaultID)?.label.contains(lockedWord) == true)
        let cardID = try #require(grid.snapshot.items.first { $0.name == "Card" }?.id)
        #expect(grid.accessibilityDescriptor(for: cardID)?.label.contains(lockedWord) == false)
    }

    /// A locked volume is not an empty drive: with the default `view.hideEmptyDrives` it is still
    /// listed with its padlock, while the other unmounted disk stays hidden.
    @Test func theDefaultSettingsStillListALockedDisk() async throws {
        let fixture = try await BrowserFixture.make()
        #expect(fixture.app.settings[AppSettings.Keys.viewHideEmptyDrives], "the default hides empty drives")
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [], unmountedDisks: [
            .init(bsdName: "disk5s1", volumeName: "Vault", isMountable: true, isLockedEncryptedVolume: true),
            .init(bsdName: "disk6s1", volumeName: "Card", isMountable: true),
        ])))
        try await eventuallyOnMain("the disks are known") { fixture.app.volumes.unmountedDisks.count == 2 }
        try await fixture.open(location: .thisMac)
        try await eventuallyOnMain("This Mac lists the locked disk") {
            fixture.fakes.scheduler.advance(by: 0.1)
            return fixture.grid?.snapshot.items.contains { $0.name == "Vault" } == true
        }
        await fixture.settleGrid()
        let grid = try #require(fixture.grid)
        #expect(!grid.snapshot.items.contains { $0.name == "Card" }, "an unmounted disk that is not locked stays hidden")
        let vaultID = try #require(grid.snapshot.items.first { $0.name == "Vault" }?.id)
        let tile = try #require(grid.position(of: vaultID).flatMap { grid.view(at: $0) })
        #expect(tile.iconView.badgePlan.badges.contains { $0.kind == .icon(.locked) })
        #expect(grid.accessibilityDescriptor(for: vaultID)?.label.contains(IconBadge.locked.accessibilityDescription) == true)
    }
}
