// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerStores",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerStores", targets: ["ExplorerStores"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
    ],
    targets: [
        .target(
            name: "ExplorerStores",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerStoresTests",
            dependencies: [
                "ExplorerStores",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
