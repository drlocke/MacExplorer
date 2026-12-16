// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerCore", targets: ["ExplorerCore"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
    ],
    targets: [
        .target(
            name: "ExplorerCore",
            dependencies: [
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerCoreTests",
            dependencies: [
                "ExplorerCore",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
