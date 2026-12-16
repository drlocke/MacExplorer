import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The production key-equivalent matcher (MENUS-G3): synthetic key presses through AppKit's
/// own menu matching on the keyboard layout of the machine. The layout is only read, never
/// changed (the test adapts its expectations to it).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct KeyEquivalentMatcherTests {
    /// The keyboard layout AppKit uses for the synthetic events.
    private static var currentLayoutID: String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    /// The character a key types on the current layout without modifiers (`nil` for dead keys
    /// and keys without text).
    private static func character(ofKeyCode keyCode: UInt16) -> Character? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> Character? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeyState: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters)
            guard status == noErr, length == 1, deadKeyState == 0 else { return nil }
            return String(utf16CodeUnits: characters, count: length).first
        }
    }

    @Test func lettersAreReachedOnTheKeysThatTypeThemOnThisLayout() {
        // The ANSI letter positions; on every layout each of them types some character.
        let letterKeys: [UInt16] = [0x00, 0x01, 0x02, 0x03, 0x05, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x1F, 0x20, 0x22, 0x23, 0x25, 0x26, 0x28, 0x2D, 0x2E]
        var bindings: [(command: CommandID, shortcut: KeyShortcut)] = []
        var expected: [(KeyShortcut, UInt16)] = []
        let commands = CommandCatalog.descriptors.map(\.id)
        for (index, keyCode) in letterKeys.enumerated() {
            guard let character = Self.character(ofKeyCode: keyCode), character.isLetter, character.isLowercase,
                  !expected.contains(where: { $0.0.chord.key == .character(character) }) else { continue }
            let shortcut = KeyShortcut(KeyChord(character, [.command, .option]))
            bindings.append((commands[index], shortcut))
            expected.append((shortcut, keyCode))
        }
        #expect(expected.count >= 10, "the layout types letters on the letter keys")
        let report = ShortcutReachabilityProbe(matcher: AppKitKeyEquivalentMatcher()).run(bindings: bindings, layout: .us)
        for (shortcut, keyCode) in expected {
            let chords = bindings.first { $0.shortcut == shortcut }.flatMap { report.reachability(of: shortcut, for: $0.command)?.physicalChords } ?? []
            #expect(chords.contains(PhysicalChord(keyCode: keyCode, modifiers: [.command, .option])), "⌥⌘\(shortcut.chord) on key \(keyCode)")
        }
    }

    @Test func escapeIsNeverPressed() {
        let escape = KeyShortcut(KeyChord(.escape, [.command]))
        let escapeChords = ShortcutReachabilityProbe.modifierCombinations.map { PhysicalChord(keyCode: UInt16(kVK_Escape), modifiers: $0) }
        let matched = AppKitKeyEquivalentMatcher().match([escape], chords: escapeChords)
        #expect(matched.isEmpty, "Escape combinations are skipped even when asked for (⌥⇧⌘⎋ force-quits, MENUS-G16)")
        #expect(!ShortcutReachabilityProbe.probedChords.contains { $0.keyCode == UInt16(kVK_Escape) })
    }

    /// Whether the machine types with the German layout (read on the main thread).
    static func isGermanLayout() async -> Bool {
        await MainActor.run { currentLayoutID == "com.apple.keylayout.German" }
    }

    @Test(.enabled { await KeyEquivalentMatcherTests.isGermanLayout() })
    func onTheGermanLayoutHelpIsUnreachableAndBackIsOnÖ() async throws {
        let fixture = try await ModelFixture.make()
        let resolver = fixture.app.keyBindings.resolver
        let report = ShortcutReachabilityProbe(matcher: AppKitKeyEquivalentMatcher()).run(resolver: resolver, layout: fixture.app.keyBindings.layout)
        let help = try #require(resolver.shortcuts(for: .helpMacExplorerHelp).first { $0.chord == KeyChord("?", [.command]) })
        #expect(report.reachability(of: help, for: .helpMacExplorerHelp) == .unreachable)
        let back = try #require(resolver.shortcuts(for: .goBack).first { $0.chord == KeyChord("[", [.command]) })
        let backChords = report.reachability(of: back, for: .goBack)?.physicalChords ?? []
        #expect(backChords.contains(PhysicalChord(keyCode: UInt16(kVK_ANSI_Semicolon), modifiers: [.command])), "the physical Ö key: \(backChords)")
        #expect(report.unreachable.contains { $0.command == .helpMacExplorerHelp })
    }
}

/// The probe's time budget with the real matcher; runs alone among the gated tests.
@MainActor
@Suite(.timeLimit(.minutes(3)), .exclusive) struct KeyEquivalentProbeBudgetTests {
    @Test func aFullProbeOfEveryBindingTakesAtMostOneHundredMilliseconds() async throws {
        let fixture = try await ModelFixture.make()
        let probe = ShortcutReachabilityProbe(matcher: AppKitKeyEquivalentMatcher())
        // The first run loads the layout and the menu machinery; the budget applies to the
        // probe that runs at launch and on every input-source change after that.
        _ = probe.run(resolver: fixture.app.keyBindings.resolver, layout: fixture.app.keyBindings.layout)
        let report = probe.run(resolver: fixture.app.keyBindings.resolver, layout: fixture.app.keyBindings.layout)
        #expect(report.eventCount >= ShortcutReachabilityProbe.probedChords.count, "all key codes × 16 modifier combinations")
        #expect(report.entries.count > 100, "every menu binding of the catalog")
        // × MACEXPLORER_PERF_TOLERANCE (VIEWS-G286): 1 on the reference machine, more on CI runners.
        #expect(report.duration <= .milliseconds(100) * PerformanceSignposts.tolerance(), "the probe took \(report.duration)")
    }
}
