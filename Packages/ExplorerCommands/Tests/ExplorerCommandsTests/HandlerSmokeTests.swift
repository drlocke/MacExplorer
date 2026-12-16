import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Every handler validated and performed against the Model's recording fakes in the typical
/// contexts of every surface: no command traps, validation is side-effect free and a disabled
/// command never runs.
@MainActor
@Suite(.timeLimit(.minutes(3))) struct HandlerSmokeTests {
    private static let surfaces: [CommandSurface] = [.menuBar, .contextMenu, .commandBar, .keyboard, .tabStrip, .dockMenu]

    @Test func everyCommandValidatesInEveryContextWithoutSideEffects() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.png", "Photos.zip"], in: "Documents")
        fixture.folder("Documents/Folder")
        let commands = fixture.handlers.commandIDs.sorted()
        // Without any window (Dock menu, external requests).
        for command in commands {
            for surface in Self.surfaces { _ = fixture.app.dispatcher.state(of: command, in: fixture.context(surface: surface)) }
        }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let selections: [[String]] = [[], ["Documents/a.txt"], ["Documents/Folder"], ["Documents/a.txt", "Documents/b.png", "Documents/Photos.zip"]]
        for selection in selections {
            try await fixture.select(selection, in: tab)
            let intents = fixture.jobs.intents.count
            let dialogCalls = fixture.dialogs.calls.count
            for command in commands {
                for surface in Self.surfaces {
                    _ = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: surface))
                    _ = fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: surface, modifiers: [.option]))
                }
            }
            #expect(fixture.jobs.intents.count == intents, "validation starts no job")
            #expect(fixture.dialogs.calls.count == dialogCalls, "validation shows no dialog")
            #expect(fixture.actions.calls.isEmpty, "validation performs no app action")
        }
        try await fixture.openWindow(at: .home)
        for command in commands {
            for surface in Self.surfaces { _ = fixture.app.dispatcher.state(of: command, in: fixture.context(surface: surface)) }
        }
    }

    @Test(.timeLimit(.minutes(2)))
    func everyCommandPerformsAgainstTheFakes() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.png", "Photos.zip"], in: "Documents")
        fixture.folder("Documents/Folder")
        // The safe answers of the recording dialogs cancel every question.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        fixture.dialogs.openManyConfirmed = false
        let commands = fixture.handlers.commandIDs.sorted().filter { $0 != .windowCloseAll && $0 != .windowCloseWindow && $0 != .fileOpenAndCloseWindow }
        for command in commands {
            if fixture.app.windows.isEmpty { try await fixture.openWindow(at: "Documents") }
            guard let window = fixture.app.keyWindow ?? fixture.app.windows.first, let tab = window.activeTab else { continue }
            fixture.app.keyWindowID = window.id
            fixture.attach(window)
            if tab.location.folderURL?.lastPathComponent == "Documents", tab.contents.item(withID: fixture.id("Documents/a.txt")) != nil {
                tab.selection.setSelection([fixture.id("Documents/a.txt")])
            }
            let context = fixture.context(window, surface: .menuBar)
            let state = fixture.app.dispatcher.state(of: command, in: context)
            let result = await fixture.app.dispatcher.perform(command, in: context)
            if !state.isEnabled {
                #expect(result == .unavailable, "\(command) is disabled and must not run")
            } else {
                #expect(result != .unhandled, "\(command)")
            }
        }
    }
}
