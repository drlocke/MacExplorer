import Foundation
import Testing

/// VIEW-146: the item views draw with the dynamic tokens of ``Theme`` and ``ItemStyle`` only.
/// The rule finds colour constructors (`NSColor(red:…)`, `CGColor(…)`) and fixed named colours
/// (`NSColor.white`, `.systemBlue`); the tag palette (TagDotsView) is the one exception, and a
/// line may opt out with `// lint:allow <reason>`.
@Suite("Item view colour lint", .limitedConcurrency)
struct ItemViewColorLintTests {
    /// The rule (shared with ExplorerBrowserUITests' copy).
    static let hardCodedColor = /\b(?:NSColor|CGColor)\s*\(|\bNSColor\.(?:white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system[A-Z]\w*)\b|[:(,=?]\s*\.(?:white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system(?:Red|Green|Blue|Orange|Yellow|Pink|Purple|Teal|Indigo|Brown|Mint|Cyan|Gray))\b/

    /// The lines of `source` that break the rule ("<line>: <text>").
    static func violations(in source: String) -> [String] {
        source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard !text.hasPrefix("//"), !text.contains("lint:allow"), text.contains(hardCodedColor) else { return nil }
            return "\(index + 1): \(text)"
        }
    }

    private var itemsFolder: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ExplorerDesign/Items", directoryHint: .isDirectory)
    }

    @Test func theRuleFindsConstructorsAndNamedColoursButNotTokens() {
        #expect(!Self.violations(in: "let c = NSColor(red: 1, green: 0, blue: 0, alpha: 1)").isEmpty)
        #expect(!Self.violations(in: "layer.backgroundColor = CGColor(gray: 0, alpha: 1)").isEmpty)
        #expect(!Self.violations(in: "label.textColor = NSColor.systemBlue").isEmpty)
        #expect(!Self.violations(in: "tint(image, color: .white)").isEmpty)
        #expect(Self.violations(in: "label.textColor = Theme.itemInfoText").isEmpty)
        #expect(Self.violations(in: "label.textColor = .labelColor").isEmpty)
        #expect(Self.violations(in: "fill(.white) // lint:allow a reason").isEmpty)
        #expect(Self.violations(in: "// NSColor.white in a comment").isEmpty)
    }

    @Test func theItemViewsUseNoHardCodedColoursExceptTheTagPalette() throws {
        let files = try FileManager.default.contentsOfDirectory(at: itemsFolder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "TagDotsView.swift" }
        #expect(files.count >= 4)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(Self.violations(in: source).isEmpty, "\(file.lastPathComponent): \(Self.violations(in: source))")
        }
    }

    // MARK: A11Y-G083

    /// A literal font size (`ofSize: 13`); sizes come from ``Typography`` so text scales.
    static let literalFontSize = /ofSize:\s*[0-9]/

    @Test func noLayoutCodeContainsLiteralFontSizes() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ExplorerDesign", directoryHint: .isDirectory)
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        var checked = 0
        while let file = enumerator?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            checked += 1
            let source = try String(contentsOf: file, encoding: .utf8)
            let violations = source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line -> String? in
                let text = line.trimmingCharacters(in: .whitespaces)
                guard !text.hasPrefix("//"), !text.contains("lint:allow"), text.contains(Self.literalFontSize) else { return nil }
                return "\(index + 1): \(text)"
            }
            #expect(violations.isEmpty, "\(file.lastPathComponent): \(violations)")
        }
        #expect(checked > 10)
    }
}
