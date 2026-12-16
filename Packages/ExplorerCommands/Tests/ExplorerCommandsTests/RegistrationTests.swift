import ExplorerCore
import ExplorerModel
import Foundation
import Testing
@testable import ExplorerCommands

/// The registration entry point (plan §4.5: every command has exactly one implementation).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct RegistrationTests {
    @Test func installRegistersEveryHandlerOnceForProvidedCatalogCommands() async throws {
        let fixture = try await CommandFixture.make()
        var seen: [CommandID: Int] = [:]
        for handler in fixture.handlers.handlers {
            for id in handler.commandIDs { seen[id, default: 0] += 1 }
        }
        #expect(seen.values.allSatisfy { $0 == 1 }, "a command is implemented twice: \(seen.filter { $0.value > 1 }.keys)")
        for id in seen.keys {
            #expect(CommandCatalog.descriptor(for: id)?.isProvided == true, "\(id) is not a provided catalog command")
            #expect(CommandCatalog.canonicalID(for: id) == id, "\(id) is an alias")
            #expect(fixture.app.commands.handler(for: id) != nil, "\(id) is not registered")
        }
        #expect(fixture.handlers.commandIDs == Set(seen.keys))
    }

    /// The catalog-completeness check (plan §4.5): every provided command of Core's
    /// `CommandCatalog` has exactly one handler; `image.eraseObjects` is not provided (D-56).
    @Test func everyProvidedCatalogCommandHasAHandler() async throws {
        let fixture = try await CommandFixture.make()
        #expect(fixture.app.commands.unhandledCatalogCommands.isEmpty, "missing: \(fixture.app.commands.unhandledCatalogCommands.sorted())")
        #expect(!fixture.app.commands.isHandled(.imageEraseObjects))
        #expect(fixture.app.dispatcher.state(of: .imageEraseObjects, in: fixture.context()).isHidden)
        let provided = Set(CommandCatalog.descriptors.filter(\.isProvided).map(\.id))
        #expect(fixture.handlers.commandIDs == provided)
    }

    @Test func everyCategoryHasItsHandler() async throws {
        let fixture = try await CommandFixture.make()
        let expected: [String: String] = [
            "nav": "NavigationPaneCommands", "tag": "TagCommands", "share": "ShareCommands", "image": "ImageCommands", "media": "MediaCommands",
            "drive": "DriveCommands", "network": "NetworkCommands", "trash": "TrashCommands", "cloud": "CloudCommands", "help": "HelpCommands",
            "debug": "DebugCommands",
        ]
        for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
            guard let name = expected[descriptor.id.category], descriptor.id != .trashShowDeleteConfirmation,
                  !["nav.renameTag", "nav.deleteTag", "nav.tagColor", "network.connectToServer"].contains(descriptor.id.rawValue) else { continue }
            let handler = try #require(fixture.app.commands.handler(for: descriptor.id))
            #expect(String(describing: type(of: handler)) == name, "\(descriptor.id)")
        }
    }

    @Test func archiveEntryPointsAreRegistered() async throws {
        let fixture = try await CommandFixture.make()
        for id in [CommandID.archiveCompressToZip, .archiveCompressWithOptions, .archiveExtractAll, .archiveExtractHere, .archiveExtractToMenu] {
            #expect(fixture.app.commands.isHandled(id))
        }
    }

    @Test func aliasesResolveToTheirHandler() async throws {
        let fixture = try await CommandFixture.make()
        #expect(fixture.app.commands.handler(for: .searchCopySearchLink) === fixture.app.commands.handler(for: .searchCopyLink))
    }

    @Test func unregisteredOptionalServicesDisableTheirCommands() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        fixture.environment.textScale = nil
        fixture.environment.templates = nil
        fixture.environment.finder = nil
        #expect(!fixture.state(.viewTextBigger).isEnabled)
        #expect(!fixture.state(.fileOpenTemplatesFolder).isEnabled)
        #expect(!fixture.state(.fileShowInFinder).isEnabled)
        fixture.environment.textScale = fixture.textScale
        #expect(fixture.state(.viewTextBigger).isEnabled)
    }
}
