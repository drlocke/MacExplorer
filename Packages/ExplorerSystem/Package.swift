// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerSystem",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerSystem", targets: ["ExplorerSystem"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
    ],
    targets: [
        .target(
            name: "ExplorerSystem",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerSystemTests",
            dependencies: [
                "ExplorerSystem",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
