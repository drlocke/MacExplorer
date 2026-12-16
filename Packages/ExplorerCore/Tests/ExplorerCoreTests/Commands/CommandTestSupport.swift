import Foundation
import Testing
@testable import ExplorerCore

/// Builds bindings from the notation of Appendix A: the glyph chord followed by `@scope`
/// suffixes (`L`, `I`, `N`, `G`, `A`, `S`, `R`, `GH`), `@Tr` (Trash only), `@!Tr` (not in the
/// Trash) and `@char` (menu key equivalent in a field scope).
enum TestShortcut {
    static func parse(_ text: String) -> KeyShortcut {
        let parts = text.split(separator: "@").map(String.init)
        guard let chord = KeyChord(notation: parts[0]) else {
            Issue.record("Unparsable chord \(text)")
            return KeyShortcut(KeyChord(.escape))
        }
        var scope: KeyShortcut.Scope = .window
        var location: KeyShortcut.Location = .anywhere
        var kind: KeyShortcut.Kind?
        for suffix in parts.dropFirst() {
            switch suffix {
            case "L": scope = .browser
            case "I": scope = .itemList
            case "N": scope = .navigationTree
            case "G": scope = .global
            case "A": scope = .addressField
            case "S": scope = .searchField
            case "R": scope = .renameField
            case "GH": scope = .groupHeader
            case "Tr": location = .trash
            case "!Tr": location = .outsideTrash
            case "char": kind = .character
            default: Issue.record("Unknown suffix \(suffix) in \(text)")
            }
        }
        return KeyShortcut(chord, scope: scope, kind: kind, location: location)
    }

    static func chord(_ text: String) -> KeyChord {
        guard let chord = KeyChord(notation: text) else {
            Issue.record("Unparsable chord \(text)")
            return KeyChord(.escape)
        }
        return chord
    }
}

/// Compact text forms of menu elements for comparisons with Appendix A: top-level command IDs
/// separated by spaces, `|` for separators, `<source>` for dynamic sources, `[system]` for
/// system content.
enum MenuText {
    static func render(_ elements: [MenuLayout.Element]) -> String {
        elements.map { element -> String in
            switch element {
            case .item(let item): item.command.rawValue
            case .separator: "|"
            case .dynamic(let source): "<\(source.rawValue)>"
            case .system(let content): "[\(content.rawValue)]"
            }
        }.joined(separator: " ")
    }

    static func item(_ command: CommandID, in elements: [MenuLayout.Element]) -> MenuLayout.Item? {
        for element in elements {
            guard case .item(let item) = element else { continue }
            if item.command == command { return item }
            if let found = self.item(command, in: item.children) { return found }
        }
        return nil
    }

    static func topLevelItem(_ command: CommandID, in elements: [MenuLayout.Element]) -> MenuLayout.Item? {
        for element in elements {
            if case .item(let item) = element, item.command == command { return item }
        }
        return nil
    }

    static func commands(_ elements: [MenuLayout.Element]) -> [CommandID] {
        elements.compactMap { if case .item(let item) = $0 { item.command } else { nil } }
    }
}
