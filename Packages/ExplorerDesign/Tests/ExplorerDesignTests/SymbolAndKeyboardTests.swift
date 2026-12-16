import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Testing
@testable import ExplorerDesign

/// §5.3: every SF Symbol the design uses exists (or falls back).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct SymbolCatalogTests {
    @Test func everySymbolNameResolvesOnThisSystem() {
        let missing = SymbolCatalog.allSymbolNames.filter { !SymbolCatalog.isAvailable(SymbolCatalog.resolvedName($0)) }
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    @Test func everyCommandHasASymbol() {
        for descriptor in CommandCatalog.descriptors {
            #expect(SymbolCatalog.isAvailable(SymbolCatalog.resolvedName(SymbolCatalog.symbolName(for: descriptor.id))), "\(descriptor.id)")
        }
    }

    @Test func missingSymbolsFallBackAndImagesAreNeverEmpty() {
        #expect(SymbolCatalog.resolvedName("no.such.symbol.macexplorer") == SymbolCatalog.finalFallback)
        let image = SymbolCatalog.image("no.such.symbol.macexplorer", accessibilityDescription: "x", pointSize: 12)
        #expect(image.size.width > 0)
        for (name, chain) in SymbolCatalog.fallbacks {
            #expect(!chain.isEmpty, "\(name)")
        }
    }

    @Test func locationsItemKindsAndBadgesHaveSymbols() {
        #expect(SymbolCatalog.symbolName(for: .home) == "house")
        #expect(SymbolCatalog.symbolName(for: .folder(URL(fileURLWithPath: "/tmp"))) == "folder")
        #expect(SymbolCatalog.symbolName(for: .archive(archiveURL: URL(fileURLWithPath: "/a.zip"), innerPath: "")) == "doc.zipper")
        for kind in ItemKind.allCases { #expect(!SymbolCatalog.symbolName(for: kind).isEmpty) }
        #expect(SymbolCatalog.symbolName(for: IconBadge.cloud(.cloudOnly)) == "icloud")
        #expect(SymbolCatalog.symbolName(for: .unknownTestCommand) == SymbolCatalog.finalFallback)
    }

    @Test func glyphNamesAreTheSpecifiedSymbols() {
        #expect(SymbolCatalog.Glyph.dropMove.name == "arrow.right")
        #expect(SymbolCatalog.Glyph.dropCopy.name == "plus")
        #expect(SymbolCatalog.Glyph.dropAlias.name == "arrow.turn.up.right")
        #expect(SymbolCatalog.Glyph.dropOpenWith.name == "app")
        #expect(SymbolCatalog.Glyph.dropTrash.name == "trash")
        #expect(SymbolCatalog.Glyph.warning.name == "exclamationmark.triangle.fill")
    }
}

extension CommandID {
    static let unknownTestCommand = CommandID("debug.unknownTestCommand")
}

/// MENUS-G12: F-keys read "fn F2" while the function keys are not standard.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct KeyEquivalentFormatterTests {
    final class FixedReader: FunctionKeyPreferenceReading, @unchecked Sendable {
        var value: Bool
        init(_ value: Bool) { self.value = value }
        func usesStandardFunctionKeys() -> Bool { value }
    }

    @Test func functionKeysGetTheFnPrefixUnlessTheyAreStandard() {
        let rename = KeyChord(.function(2))
        #expect(KeyEquivalentFormatter(usesStandardFunctionKeys: false).string(for: rename) == "fn F2")
        #expect(KeyEquivalentFormatter(usesStandardFunctionKeys: true).string(for: rename) == "F2")
        #expect(KeyEquivalentFormatter(usesStandardFunctionKeys: false).string(for: KeyChord("x", [.command])) == "⌘X")
        #expect(KeyEquivalentFormatter(usesStandardFunctionKeys: false).string(for: KeyChord(.function(6), [.shift])) == "fn ⇧F6")
    }

    @Test func tooltipsCombineTitleAndChord() {
        LocalizationOverride.withLanguage("en") {
            let formatter = KeyEquivalentFormatter(usesStandardFunctionKeys: false)
            #expect(formatter.tooltip(title: "Rename", shortcut: KeyShortcut(KeyChord(.function(2)))) == "Rename (fn F2)")
            #expect(formatter.tooltip(title: "Cut", shortcut: KeyShortcut(KeyChord("x", [.command]))) == "Cut (⌘X)")
            #expect(formatter.tooltip(title: "Share", shortcut: nil) == "Share")
            #expect(formatter.tooltip(for: .editCopy, shortcut: KeyShortcut(KeyChord("c", [.command]))) == "Copy (⌘C)")
        }
    }

    @Test func keyEquivalentsAreAppliedToMenuItems() {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        KeyEquivalentFormatter.apply(KeyShortcut(KeyChord(.delete, [.command])), to: item)
        #expect(item.keyEquivalent == "\u{8}")
        #expect(item.keyEquivalentModifierMask == .command)
        KeyEquivalentFormatter.apply(KeyShortcut(KeyChord("=", [.command])), to: item)
        #expect(!item.allowsAutomaticKeyEquivalentLocalization)
        KeyEquivalentFormatter.apply(KeyShortcut(KeyChord(.function(2))), to: item)
        #expect(item.keyEquivalent == String(Character(Unicode.Scalar(0xF705)!)))
        KeyEquivalentFormatter.apply(nil, to: item)
        #expect(item.keyEquivalent.isEmpty && item.keyEquivalentModifierMask.isEmpty)
    }

    @Test func thePreferenceIsReReadOnActivationAndNeverWritten() async {
        let reader = FixedReader(false)
        let center = NotificationCenter()
        let preference = FunctionKeyPreference(reader: reader, notificationCenter: center)
        #expect(!preference.usesStandardFunctionKeys)
        #expect(preference.formatter.showsFunctionKeyPrefix)
        reader.value = true
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await drainMainQueue()
        #expect(preference.usesStandardFunctionKeys)
        #expect(!preference.formatter.showsFunctionKeyPrefix)
    }

    @Test func theSystemReaderReadsTheGlobalDomain() {
        // Missing key = off; reading must never write.
        let before = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[SystemFunctionKeyPreferenceReader.key] as? Bool
        let value = SystemFunctionKeyPreferenceReader().usesStandardFunctionKeys()
        #expect(value == (before ?? false))
    }

    @Test func everyFKeyCommandHasAMenuItemOrANonFChord() {
        let resolver = EffectiveShortcutResolver(preset: .windows)
        for descriptor in CommandCatalog.descriptors {
            let shortcuts = resolver.shortcuts(for: descriptor.id)
            guard shortcuts.contains(where: { $0.chord.key.isFunctionKey }) else { continue }
            let hasAlternative = shortcuts.contains { !$0.chord.key.isFunctionKey } || MenuLayout.menuBarContains(descriptor.id)
            #expect(hasAlternative, "\(descriptor.id)")
        }
    }
}
