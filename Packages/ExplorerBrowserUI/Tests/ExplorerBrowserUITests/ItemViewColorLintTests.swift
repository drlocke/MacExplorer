import Foundation
import Testing

/// VIEW-146: the item views of every layout (rows, tiles, Content, Gallery, Home) draw with the
/// dynamic tokens of Design's `Theme` and `ItemStyle` only; the tag palette is the exception
/// (marked `// lint:allow`). The rule is the one of ExplorerDesignTests' ItemViewColorLintTests.
@Suite("Item view colour lint")
struct ItemViewColorLintTests {
    static let hardCodedColor = /\b(?:NSColor|CGColor)\s*\(|\bNSColor\.(?:white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system[A-Z]\w*)\b|[:(,=?]\s*\.(?:white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system(?:Red|Green|Blue|Orange|Yellow|Pink|Purple|Teal|Indigo|Brown|Mint|Cyan|Gray))\b/

    /// The item-view sources.
    static let itemViewFiles = [
        "Grid/GridItemView.swift", "Grid/NameLabelLayout.swift", "Details/DetailsCells.swift", "Gallery/GalleryViews.swift", "Home/HomeViews.swift",
    ]

    private var sources: URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ExplorerBrowserUI", directoryHint: .isDirectory)
    }

    @Test func theItemViewsUseNoHardCodedColoursExceptTheTagPalette() throws {
        for path in Self.itemViewFiles {
            let source = try String(contentsOf: sources.appending(path: path), encoding: .utf8)
            let violations = source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line -> String? in
                let text = line.trimmingCharacters(in: .whitespaces)
                guard !text.hasPrefix("//"), !text.contains("lint:allow"), text.contains(Self.hardCodedColor) else { return nil }
                return "\(index + 1): \(text)"
            }
            #expect(violations.isEmpty, "\(path): \(violations)")
        }
    }

    // MARK: A11Y-G083

    /// A literal font size (`ofSize: 13`); sizes come from ``Typography`` so text scales.
    static let literalFontSize = /ofSize:\s*[0-9]/

    @Test func noLayoutCodeContainsLiteralFontSizes() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/ExplorerBrowserUI", directoryHint: .isDirectory)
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
