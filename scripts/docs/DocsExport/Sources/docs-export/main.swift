import ExplorerCore
import Foundation

// docs-export: writes the generated parts of the reference documents (run by
// scripts/render-docs.sh, see Package.swift).
//
//   docs-export shortcuts <docs/KEYBOARD_SHORTCUTS.md> [--check]
//   docs-export features <docs/plan/features> <docs/FEATURES.md> <docs/features> [--check]
//
// Each document keeps its hand-written introduction above the generated-content marker
// (``GeneratedSection/marker``); everything below the marker is replaced. The area pages in
// docs/features/ are generated completely. With --check the tool writes nothing and fails when a
// document is out of date.

LocalizationOverride.globalLanguage = "en"

let usage = """
    usage: docs-export shortcuts <KEYBOARD_SHORTCUTS.md> [--check]
           docs-export features <specification directory> <FEATURES.md> <area pages directory> [--check]

    """

var arguments = Array(CommandLine.arguments.dropFirst())
let checkOnly = arguments.contains("--check")
arguments.removeAll { $0 == "--check" }

do {
    switch (arguments.first, arguments.count) {
    case ("shortcuts", 2):
        try GeneratedSection.update(file: arguments[1], body: ShortcutReference.markdown(), checkOnly: checkOnly)
    case ("features", 4):
        let matrix = try FeatureMatrix(specificationDirectory: arguments[1])
        for warning in matrix.warnings { Console.warn(warning) }
        try GeneratedSection.update(file: arguments[2], body: matrix.overviewMarkdown(), checkOnly: checkOnly)
        try GeneratedPages.update(directory: arguments[3], pages: matrix.areaPages(), marker: FeatureMatrix.pageMarker, checkOnly: checkOnly)
    default:
        Console.error(usage)
        exit(2)
    }
} catch {
    Console.error("✗ \(error)\n")
    exit(1)
}
