import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Settings ▸ General ▸ Global shortcuts (MENUS-G18, D-05): "Open MacExplorer from anywhere"
/// defaults to ⌥⌘E, its recorder's [Use Suggestion] and Restore Defaults bring ⌥⌘E back, a chord
/// the user stored is kept, and chords of in-app bindings are refused.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct SettingsGeneralTabTests {
    static let openWindow = AppSettings.Keys.generalGlobalShortcutOpenWindow.name
    static let search = AppSettings.Keys.generalGlobalShortcutSearch.name
    static let optionCommandE = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.option, .command], key: "e")
    static let formerDefault = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.control, .shift, .command], key: "e")

    @Test func theDefaultIsOptionCommandEAndIsNotWritten() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.optionCommandE)
        #expect(AppSettings.GlobalShortcut.defaultOpenWindow == Self.optionCommandE)
        #expect(fixture.stored(Self.openWindow) == nil, "only the built-in default applies")
        #expect(model.globalShortcut(forKey: Self.search) == nil, "the search shortcut stays unassigned")
        #expect(model.suggestedGlobalShortcut(forKey: Self.search) == .suggestedSearch)
        #expect(AppSettings.GlobalShortcut.suggestedSearch.displayString == "⌃⇧⌘F")
    }

    @Test func useSuggestionAfterTurnOffRestoresOptionCommandE() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(model.setGlobalShortcut(nil, forKey: Self.openWindow) == .stored)
        #expect(model.globalShortcut(forKey: Self.openWindow) == nil)
        let suggestion = try #require(model.suggestedGlobalShortcut(forKey: Self.openWindow))
        #expect(suggestion == Self.optionCommandE)
        #expect(inLanguageSync("en") { loc("settings.globalShortcut.suggestion \(suggestion.displayString)") } == "Suggested: ⌥⌘E")
        #expect(model.setGlobalShortcut(suggestion, forKey: Self.openWindow) == .stored)
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.optionCommandE)
    }

    @Test func restoreDefaultsReturnsToOptionCommandE() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        #expect(model.setGlobalShortcut(Self.formerDefault, forKey: Self.openWindow) == .stored, "the former default stays a valid choice")
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.formerDefault)
        fixture.alertAnswers = ["restore"]
        #expect(await model.requestRestoreDefaults(.general))
        #expect(fixture.stored(Self.openWindow) == nil)
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.optionCommandE)
    }

    @Test func aStoredChoiceIsKept() async throws {
        let fixture = try await SettingsFixture.make(settings: [Self.openWindow: Self.formerDefault.settingValue, Self.search: .null])
        let model = fixture.model
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.formerDefault, "no migration rewrites a stored chord")
        let off = try await SettingsFixture.make(settings: [Self.openWindow: .null])
        #expect(off.model.globalShortcut(forKey: Self.openWindow) == nil, "a shortcut switched off stays off")
    }

    @Test func chordsOfInAppBindingsAreRefused() async throws {
        let fixture = try await SettingsFixture.make()
        let model = fixture.model
        let ejectAll = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.option, .shift, .command], key: "e")
        guard case .refused(let message) = inLanguageSync("en", { model.setGlobalShortcut(ejectAll, forKey: Self.openWindow) }) else {
            Issue.record("⌥⇧⌘E (Eject All) was accepted")
            return
        }
        #expect(message == "Already used inside MacExplorer by “Eject All”.")
        let eject = AppSettings.GlobalShortcut(keyCode: 14, modifiers: [.command], key: "e")
        if case .refused = model.setGlobalShortcut(eject, forKey: Self.openWindow) {} else { Issue.record("⌘E (Eject) was accepted") }
        if case .refused = model.setGlobalShortcut(Self.optionCommandE, forKey: Self.search) {} else {
            Issue.record("the search shortcut took the chord of Open MacExplorer from anywhere")
        }
        #expect(model.globalShortcut(forKey: Self.openWindow) == Self.optionCommandE)
    }
}
