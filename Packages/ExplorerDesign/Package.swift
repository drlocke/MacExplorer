// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerDesign",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerDesign", targets: ["ExplorerDesign"]),
        // ViewSnapshot, the off-screen renderer of the UI packages' review renders: only test
        // targets depend on it, so no app build links it.
        .library(name: "ExplorerDesignTestSupport", targets: ["ExplorerDesignTestSupport"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
        .package(path: "../ExplorerPreview"),
    ],
    targets: [
        .target(
            name: "ExplorerDesign",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "ExplorerDesignTestSupport",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerDesignTests",
            dependencies: [
                "ExplorerDesign",
                "ExplorerDesignTestSupport",
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
