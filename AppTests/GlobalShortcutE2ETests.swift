import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// A hot-key registrar that records registrations (no system-wide registration in tests).
final class RecordingHotKeyRegistrar: HotKeyRegistering {
    struct Registration: Hashable {
        var keyCode: UInt32
        var modifiers: UInt32
    }

    private(set) var registrations: [UInt32: Registration] = [:]
    /// Chords another app owns.
    var taken: Set<Registration> = []
    var onPress: ((UInt32) -> Void)?

    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> HotKeyRegistrationResult {
        let registration = Registration(keyCode: keyCode, modifiers: modifiers)
        if taken.contains(registration) { return .takenByAnotherApp }
        registrations[id] = registration
        return .registered
    }

    func unregister(id: UInt32) {
        registrations[id] = nil
    }

    func press(_ id: UInt32) { onPress?(id) }
}

extension AppE2E {
    /// The global shortcuts (TAB-031, MENUS-G18, SRCH-093).
    @Suite(.timeLimit(.minutes(2))) struct GlobalShortcutE2ETests {
        static let controlShiftCommand = UInt32(cmdKey | shiftKey | controlKey)
        /// ⌥⌘, the modifiers of the default ⌥⌘E (D-05).
        static let optionCommand = UInt32(cmdKey | optionKey)

        @Test func registersTheDefaultOpenWindowShortcutOnly() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            #expect(registrar.registrations[GlobalHotKeyController.Purpose.openWindow.rawValue] == .init(keyCode: UInt32(kVK_ANSI_E), modifiers: Self.optionCommand))
            #expect(registrar.registrations[GlobalHotKeyController.Purpose.search.rawValue] == nil)
            #expect(controller.status[.search] == .unassigned)
            #expect(controller.status[.openWindow] == .active(.defaultOpenWindow))
        }

        @Test func pressingTheShortcutOpensAWindowAtTheStartLocation() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            var performed: [CommandID] = []
            controller.onPerform = { performed.append($0) }
            registrar.press(GlobalHotKeyController.Purpose.openWindow.rawValue)
            try await eventuallyOnMain(timeout: .seconds(5), "a window opens") { fixture.app.windows.count == 1 }
            try await eventuallyOnMain(timeout: .seconds(5), "the command was performed") { performed == [.appGlobalNewWindow] }
            #expect(fixture.app.windows.first?.activeTab?.location == .home)
        }

        @Test func aChangedShortcutIsReRegisteredAndClearingUnregisters() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            try await fixture.set(AppSettings.Keys.generalGlobalShortcutSearch, AppSettings.GlobalShortcut.suggestedSearch)
            try await eventuallyOnMain(timeout: .seconds(5), "search registered") { registrar.registrations[2] != nil }
            #expect(registrar.registrations[2] == .init(keyCode: 3, modifiers: Self.controlShiftCommand))
            try await fixture.set(AppSettings.Keys.generalGlobalShortcutOpenWindow, nil)
            try await eventuallyOnMain(timeout: .seconds(5), "open window unregistered") { registrar.registrations[1] == nil }
            #expect(controller.status[.openWindow] == .unassigned)
        }

        @Test func aChordOwnedByAnotherAppKeepsThePreviousShortcut() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            let taken = AppSettings.GlobalShortcut(keyCode: 2, modifiers: [.control, .shift, .command], key: "d")
            registrar.taken = [.init(keyCode: 2, modifiers: Self.controlShiftCommand)]
            #expect(!controller.canRegister(taken))
            #expect(controller.canRegister(.defaultOpenWindow))
            try await fixture.set(AppSettings.Keys.generalGlobalShortcutOpenWindow, taken)
            try await eventuallyOnMain(timeout: .seconds(5), "conflict reported") {
                controller.status[.openWindow] == .conflict(requested: taken, previous: .defaultOpenWindow)
            }
            #expect(registrar.registrations[1] == .init(keyCode: 14, modifiers: Self.optionCommand))
        }

        /// D-05 changed only the built-in default: a chord the user stored (here the former
        /// default ⌃⇧⌘E) is registered instead of ⌥⌘E.
        @Test func aStoredChordIsRegisteredInsteadOfTheDefault() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let former = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.control, .shift, .command], key: "e")
            try await fixture.set(AppSettings.Keys.generalGlobalShortcutOpenWindow, former)
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            #expect(registrar.registrations[GlobalHotKeyController.Purpose.openWindow.rawValue] == .init(keyCode: 14, modifiers: Self.controlShiftCommand))
            #expect(controller.status[.openWindow] == .active(former))
        }

        /// The system takes a registered hot key before MacExplorer sees it, so no menu item may
        /// carry the default ⌥⌘E; Eject All is a normal File menu item with ⌥⇧⌘E (D-05).
        @Test func noMenuItemUsesTheDefaultGlobalChord() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = MainMenuBuilder(app: fixture.app, target: fixture.environment.menuTarget, dynamic: fixture.environment.dynamicMenus, showsDebugMenu: false)
            builder.build()
            let relevant: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
            let clashing = builder.allItems.filter {
                $0.keyEquivalent.lowercased() == "e" && $0.keyEquivalentModifierMask.intersection(relevant) == [.option, .command]
            }
            #expect(clashing.isEmpty, "⌥⌘E in the menu bar: \(clashing.map { $0.identifier?.rawValue ?? $0.title })")
            let ejectAll = try #require(builder.items(for: .driveEjectAll).first)
            #expect(!ejectAll.isAlternate)
            #expect(ejectAll.keyEquivalent == "E")
            #expect(ejectAll.keyEquivalentModifierMask.intersection(relevant) == [.option, .shift, .command])
            let eject = try #require(builder.items(for: .driveEject).first)
            #expect(eject.keyEquivalent == "e")
            #expect(eject.keyEquivalentModifierMask.intersection(relevant) == .command)
        }

        @Test func invalidChordsAreNotRegistered() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registrar = RecordingHotKeyRegistrar()
            let controller = GlobalHotKeyController(app: fixture.app, registrar: registrar)
            controller.start()
            defer { controller.stop() }
            let shiftOnly = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.shift], key: "e")
            #expect(!controller.canRegister(shiftOnly))
            #expect(!controller.canRegister(AppSettings.GlobalShortcut(keyCode: 200, modifiers: [.command], key: "e")))
            #expect(registrar.registrations[2] == nil)
        }

        @Test func carbonRegistersAndUnregistersWithoutPermission() {
            let registrar = CarbonHotKeyRegistrar()
            let result = registrar.register(keyCode: UInt32(kVK_F19), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey), id: 42)
            #expect(result == .registered)
            registrar.unregister(id: 42)
        }
    }
}
