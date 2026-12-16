import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// A key-equivalent matcher that behaves like French AZERTY for ⌃⇧ + number row: those digit
/// bindings fire for no physical key (the row types `&`, `é`, `"` … first).
final class AZERTYDigitMatcher: KeyEquivalentMatching {
    let base: any KeyEquivalentMatching

    init(base: any KeyEquivalentMatching) {
        self.base = base
    }

    func match(_ bindings: [KeyShortcut], chords: [PhysicalChord]) -> [PhysicalChord: Int] {
        base.match(bindings, chords: chords).filter { _, index in
            let chord = bindings[index].chord
            guard case .character(let character) = chord.key, DigitRowFallback.keyCodes[character] != nil else { return true }
            return chord.modifiers != [.control, .shift]
        }
    }
}

extension AppE2E {
    /// The keyboard-layout matrix on the machine's layout (MENUS-G14) and the digit-row
    /// positional fallback (MENUS-G7, VIEW-010).
    @Suite(.timeLimit(.minutes(2))) struct KeymapLayoutE2ETests {
        /// The commands of the Sort By set, the only ⌃⌥ bindings (Appendix A §1.3 rule 5).
        static let sortBy: Set<CommandID> = [.sortByName, .sortByDateModified, .sortByType, .sortBySize, .sortByDateCreated, .sortByTags, .sortByDateAdded]

        /// MENUS-G14, automated part: on the machine's layout no binding is unreachable except
        /// the documented ⌘? on German, no two commands share a physical chord, no binding is an
        /// enabled system hot key, and no ⌃⌥ binding exists except Sort By.
        @Test func theMachinesLayoutReachesEveryBinding() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let registry = fixture.app.keyBindings
            let report = try #require(registry.reachability)
            #expect(report.entries.count > 100)
            let documented: Set<String> = report.layout.languageCode == "de" ? ["help.macExplorerHelp"] : []
            // The probe covers character bindings (MENUS-G3); F-keys, arrows, ⌫ and keypad keys
            // are matched by key, not by character, and work on every layout.
            func isCharacter(_ entry: ShortcutReachabilityReport.Entry) -> Bool {
                if case .character = entry.shortcut.chord.key { true } else { false }
            }
            let unreachable = report.unreachable.filter { isCharacter($0) && !documented.contains($0.command.rawValue) }
            #expect(unreachable.isEmpty, "unreachable on \(report.layout.identifier): \(unreachable.map { "\($0.command.rawValue) \($0.shortcut.displayString())" })")
            // No physical chord fires two commands. On German the hidden `=` alternates of Zoom In
            // (⌘=) and Bigger (⌃⌘=) would both lie on ⇧ plus the 0 key; the registry drops them
            // there (`layoutRedundantAlternates`, MENUS-G14), so they are not in the report.
            let ambiguous = report.entries.filter { if case .ambiguous = $0.reachability { true } else { false } }
            #expect(ambiguous.isEmpty, "two commands on one chord: \(ambiguous.map { "\($0.command.rawValue) \($0.shortcut.displayString())" })")
            for (command, dropped) in registry.layoutRedundantAlternates {
                for shortcut in dropped {
                    #expect(!registry.hiddenMenuAlternates(for: command).contains { $0.chord == shortcut.chord },
                            "\(command.rawValue): the redundant alternate \(shortcut.displayString()) gets no menu item")
                }
            }
            var systemCollisions: [String] = []
            for entry in report.entries {
                for chord in entry.reachability.physicalChords {
                    if case .hard(_, let name)? = registry.systemShortcuts.conflict(for: chord) {
                        systemCollisions.append("\(entry.command.rawValue) = \(name)")
                    }
                }
            }
            #expect(systemCollisions.isEmpty, "bindings taken by enabled system hot keys: \(systemCollisions)")
            for descriptor in CommandCatalog.descriptors where descriptor.isProvided {
                for shortcut in registry.shortcuts(for: descriptor.id) where shortcut.chord.modifiers.isSuperset(of: [.control, .option]) {
                    #expect(Self.sortBy.contains(descriptor.id), "\(descriptor.id.rawValue) uses ⌃⌥ \(shortcut.displayString())")
                }
            }
            // MENUS-G7: U.S. and German reach every digit binding without the fallback.
            if ["en", "de"].contains(report.layout.languageCode ?? "") {
                #expect(DigitRowFallback.positionalBindings(in: report).isEmpty)
            }
        }

        /// The real main menu carries the registry's chords: every bound command's menu item has
        /// the canonical key equivalent and modifiers.
        @Test func theMainMenuCarriesTheEffectiveBindings() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let builder = fixture.installMainMenu()
            var checked = 0
            for command in [CommandID.editCopy, .tabNew, .tabClose, .fileNewFolder, .goBack, .viewLayoutDetails, .viewHiddenItems, .addressEdit] {
                let shortcut = try #require(fixture.app.keyBindings.shortcuts(for: command).first { $0.isMenuKeyEquivalent })
                let items = builder.items(for: command).filter { !$0.isHidden }
                #expect(items.contains { $0.keyEquivalentModifierMask.intersection([.control, .option, .shift, .command]) == Self.flags(shortcut.chord.modifiers) && !$0.keyEquivalent.isEmpty },
                        "\(command.rawValue) has \(shortcut.displayString()) in the menu")
                checked += 1
            }
            #expect(checked == 8)
        }

        static func flags(_ modifiers: KeyChord.Modifiers) -> NSEvent.ModifierFlags {
            var flags: NSEvent.ModifierFlags = []
            if modifiers.contains(.control) { flags.insert(.control) }
            if modifiers.contains(.option) { flags.insert(.option) }
            if modifiers.contains(.shift) { flags.insert(.shift) }
            if modifiers.contains(.command) { flags.insert(.command) }
            return flags
        }

        /// A fixture whose probe behaves like French AZERTY for ⌃⇧ + number row.
        func azertyFixture() async throws -> AppTestFixture {
            try await AppTestFixture.make { configuration in
                let base = configuration.customizeServices
                configuration.customizeServices = { services in
                    base(&services)
                    services.keyEquivalents = AZERTYDigitMatcher(base: services.keyEquivalents)
                }
            }
        }

        @Test func unreachableDigitBindingsFireByKeyPosition() async throws {
            let fixture = try await azertyFixture()
            defer { fixture.tearDown() }
            let report = try #require(fixture.app.keyBindings.reachability)
            #expect(report.reachability(of: KeyShortcut(KeyChord("1", [.control, .shift])), for: .viewLayoutExtraLargeIcons) == .unreachable)
            #expect(DigitRowFallback.command(forKeyCode: 0x12, modifiers: [.control, .shift], report: report) == .viewLayoutExtraLargeIcons)
            #expect(DigitRowFallback.command(forKeyCode: 0x13, modifiers: [.control, .shift], report: report) == .viewLayoutLargeIcons)
            #expect(DigitRowFallback.command(forKeyCode: 0x12, modifiers: [.command], report: report) == nil, "⌘1 is reachable and stays AppKit's")
            #expect(DigitRowFallback.command(forKeyCode: 0x00, modifiers: [.control, .shift], report: report) == nil, "only the number row")
            #expect(Set(DigitRowFallback.positionalBindings(in: report).map(\.command)).isSuperset(of: [.viewLayoutExtraLargeIcons, .viewLayoutContent]))
        }

        /// VIEW-010: on AZERTY ⌃⇧ + the “& 1” key still selects Extra Large Icons.
        @Test func controlShiftOneSelectsExtraLargeIconsOnAZERTY() async throws {
            let fixture = try await azertyFixture()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let (window, tab) = try await fixture.openKeyWindow(at: fixture.home)
            try await eventuallyOnMain(timeout: .seconds(5), "the view resolved") { tab.resolvedView.resolution != nil }
            let application = try #require(NSApp as? ExplorerApplication)
            let before = application.fallbackDispatches.count
            // AZERTY types "&" on the 1 key.
            try fixture.sendKey("&", keyCode: 0x12, modifiers: [.control, .shift], to: window)
            await fixture.waitForDispatch()
            #expect(application.fallbackDispatches.count == before + 1)
            #expect(application.fallbackDispatches.last == .viewLayoutExtraLargeIcons)
            try await eventuallyOnMain(timeout: .seconds(5), "the layout changed") { tab.viewSettings.layout == .extraLargeIcons }
        }

        /// The fallback never acts while the first responder composes text.
        @Test func theFallbackWaitsWhileTextIsComposed() throws {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
            window.contentView?.addSubview(text)
            window.makeFirstResponder(text)
            #expect(!DigitRowFallback.isComposingText(in: window))
            text.setMarkedText("^", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(DigitRowFallback.isComposingText(in: window))
        }
    }
}
