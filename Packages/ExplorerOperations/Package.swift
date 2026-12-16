// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerOperations",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerOperations", targets: ["ExplorerOperations"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
    ],
    targets: [
        .target(
            name: "ExplorerOperations",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerOperationsTests",
            dependencies: [
                "ExplorerOperations",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
