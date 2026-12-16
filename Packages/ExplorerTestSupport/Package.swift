// swift-tools-version:6.2
import PackageDescription

// Shared helpers for the test targets of every MacExplorer package: temporary directories,
// file tree builders, fixture generators, asynchronous polling and private pasteboards.
// Production code must never depend on this package.
let package = Package(
    name: "ExplorerTestSupport",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerTestSupport", targets: ["ExplorerTestSupport"]),
    ],
    targets: [
        .target(
            name: "ExplorerTestSupport",
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
        .testTarget(
            name: "ExplorerTestSupportTests",
            dependencies: ["ExplorerTestSupport"],
            swiftSettings: [.enableUpcomingFeature("ExistentialAny")]
        ),
    ]
)
