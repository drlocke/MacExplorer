// swift-tools-version:6.2
// Documentation tools, run by scripts/render-docs.sh (`make docs`):
//
// - docs-export: generates the reference parts of docs/KEYBOARD_SHORTCUTS.md (from ExplorerCore's
//   command catalog, key binding presets and menu layout), docs/FEATURES.md and the area pages in
//   docs/features/ (from the feature specification in docs/plan/features/ plus the command
//   catalog and the setting labels of the Settings window).
// - docs-site: renders README.md, CHANGELOG.md and docs/**/*.md (without the internal
//   specification in docs/plan and docs/research) to standalone HTML in build/docs/ and validates
//   every relative link and #anchor.
//
// Build with xcodebuild (scripts/render-docs.sh does), because `swift build` does not compile the
// String Catalog that gives the commands their English titles.
import PackageDescription

let package = Package(
    name: "DocsExport",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "docs-export", targets: ["docs-export"]),
        .executable(name: "docs-site", targets: ["docs-site"]),
    ],
    dependencies: [
        .package(path: "../../../Packages/ExplorerCore"),
    ],
    targets: [
        .executableTarget(
            name: "docs-export",
            dependencies: [.product(name: "ExplorerCore", package: "ExplorerCore")],
            path: "Sources/docs-export"
        ),
        .executableTarget(
            name: "docs-site",
            path: "Sources/docs-site"
        ),
    ]
)
