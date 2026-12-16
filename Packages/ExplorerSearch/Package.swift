// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerSearch",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerSearch", targets: ["ExplorerSearch"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
    ],
    targets: [
        .target(
            name: "ExplorerSearch",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerSearchTests",
            dependencies: [
                "ExplorerSearch",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
