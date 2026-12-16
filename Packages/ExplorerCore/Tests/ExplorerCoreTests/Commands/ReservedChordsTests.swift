import Foundation
import Testing
@testable import ExplorerCore

/// The static reserved list (Appendix A §1.3, MENUS-G16, MENUS-G21, CMD-354, CMD-442, A11Y-G050).
struct ReservedChordsTests {
    @Test(arguments: [
        "⌘Space", "⌥⌘Space", "⌃Space", "⌃⌥Space", "⌘⇥", "⌘`", "⌥⌘⎋", "⌥⇧⌘⎋", "⌘⎋",
        "⇧⌘3", "⇧⌘4", "⇧⌘5", "⇧⌘6", "⇧⌘7", "⌃⇧⌘3", "⌃⇧⌘4", "⌃⇧⌘5", "⌃⇧⌘6", "⌃⇧⌘7",
        "⇧⌘Space", "⌃⇧⌘Space", "⌃⌘Q", "⇧⌘Q", "⌥⇧⌘Q", "⌥⌘D", "⌃⌘D", "⌃⌘Space", "⇧⌘/",
        "⌃↑", "⌃↓", "⌃←", "⌃→", "⌃⇧↑", "⌃⇧↓", "⌃⇧←", "⌃⇧→", "F11", "⇧F11",
        "⌃F1", "⌃F2", "⌃F3", "⌃F4", "⌃F5", "⌃F6", "⌃F7", "⌃F8", "⌘F5", "⌥⌘F5",
        "⌥⌘8", "⌥⌘=", "⌥⌘−", "⌃⌥⌘8", "⌃⌥⌘,", "⌃⌥⌘.", "⌃⌥⌘P", "⌥⎋", "⌥⌘ Num*", "⌥⌘ Num+", "⌥⌘ Num−",
        "fn⌃F", "fn⌃C", "fn⌃R", "fn⌃←", "fn⌃→",
    ])
    func listContainsTheAppendixChord(notation: String) throws {
        let entry = try #require(ReservedChords.entry(matching: TestShortcut.chord(notation)), "\(notation) is not reserved")
        #expect(entry.severity == .hard)
    }

    @Test(arguments: ["⌃1", "⌃2", "⌃5", "⌃9", "⌃0", "⌃⌥1", "⌃⌥6", "⌃ Num1"])
    func desktopSwitchingChordsAreLatent(notation: String) throws {
        let entry = try #require(ReservedChords.entry(matching: TestShortcut.chord(notation)))
        #expect(entry.severity == .latent)
        #expect(entry.owner == .desktopSwitching)
    }

    @Test func germanLayoutEntries() throws {
        let window = try #require(ReservedChords.entry(matchingTyped: KeyChord("´", [.command]), layout: "de"))
        #expect(window.owner == .windowCycling)
        #expect(ReservedChords.entry(matchingTyped: KeyChord("´", [.option, .command]), layout: "de") != nil)
        #expect(ReservedChords.entry(matchingTyped: KeyChord("<", [.command]), layout: "de")?.owner == .windowCycling)
        #expect(ReservedChords.entry(matchingTyped: KeyChord("ß", [.shift, .command]), layout: "de")?.owner == .helpSearch)
        #expect(ReservedChords.entry(matchingTyped: KeyChord("#", [.option, .command]), layout: "de")?.owner == .zoom)
        // Typed-character entries never match canonical chords.
        #expect(ReservedChords.entry(matching: KeyChord("<", [.command])) == nil)
        #expect(ReservedChords.entry(matchingTyped: KeyChord("q", [.control, .command]), layout: "de")?.owner == .lockScreen)
    }

    @Test func freeChordsAreNotReserved() {
        for notation in ["⌘C", "⌃⇧1", "⌃⌘1", "⌃⌥⌘1", "⌃⌥⌘7", "⇧⌘E", "⌥⌘E", "⌥⇧⌘E", "⌃⇧⌘E", "F2", "F5", "⌃⇥", "⌥⌘1"] {
            #expect(ReservedChords.entry(matching: TestShortcut.chord(notation)) == nil, "\(notation)")
        }
    }

    @Test func exemptionsContainExactlyTheHelpItem() {
        #expect(ReservedChords.exemptions == [ReservedChords.Exemption(command: .helpMacExplorerHelp, chord: KeyChord("?", [.command]))])
        // ⌘? equals ⇧⌘/ physically on US/ABC; only the Help item may use it.
        #expect(ReservedChords.entry(matching: KeyChord("?", [.command]))?.owner == .helpSearch)
        #expect(ReservedChords.violation(for: KeyChord("?", [.command]), command: .helpMacExplorerHelp) == nil)
        #expect(ReservedChords.violation(for: KeyChord("?", [.command]), command: .viewRefresh) != nil)
        #expect(ReservedChords.violation(for: KeyChord("?", [.command]), command: nil) != nil)
    }

    @Test(arguments: KeyBindingPreset.allCases)
    func noDefaultBindingIsReserved(preset: KeyBindingPreset) {
        for avoidVoiceOverKeys in [false, true] {
            let resolver = EffectiveShortcutResolver(preset: preset, avoidVoiceOverKeys: avoidVoiceOverKeys)
            for id in CommandCatalog.ids {
                for shortcut in resolver.shortcuts(for: id) {
                    #expect(ReservedChords.violation(for: shortcut.chord, command: id) == nil, "\(preset) \(id): \(shortcut)")
                }
            }
        }
    }

    /// CMD-354 / CMD-442: no command is bound to the screenshot chords.
    @Test func noCommandUsesScreenshotChords() {
        let screenshots = (3...5).map { KeyChord(Character(String($0)), [.shift, .command]) }
        for preset in KeyBindingPreset.allCases {
            for shortcuts in preset.table.values {
                for shortcut in shortcuts { #expect(!screenshots.contains(shortcut.chord)) }
            }
        }
    }

    @Test func standardItemsKeepTheirSystemChords() {
        for (id, chord) in ReservedChords.standardItems {
            for preset in KeyBindingPreset.allCases {
                #expect(preset.bindings(for: id).first?.chord == chord, "\(preset) \(id)")
            }
        }
        #expect(ReservedChords.standardItems.count == 8)
        #expect(ReservedChords.standardItems[.windowMinimize] == KeyChord("m", [.command]))
        #expect(ReservedChords.entry(matching: KeyChord("m", [.command])) == nil, "⌘M is a standard item, not a reserved entry")
    }

    @Test func ownersAreLocalized() {
        for owner in ReservedChords.Owner.allCases {
            LocalizationOverride.withLanguage("en") { #expect(owner.title != owner.titleKey) }
            LocalizationOverride.withLanguage("de") { #expect(owner.title != owner.titleKey) }
        }
        LocalizationOverride.withLanguage("de") { #expect(ReservedChords.Owner.screenshots.title == "Bildschirmfotos") }
    }

    @Test func entriesAreUnique() {
        var seen: Set<String> = []
        for entry in ReservedChords.entries {
            let key = "\(entry.layout ?? "*")|\(entry.chord.usPhysicalChord.grammar)|\(entry.chord.keyEquivalent)"
            #expect(!seen.contains(key), "duplicate reserved entry \(entry.chord)")
            seen.insert(key)
        }
    }
}
