// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerCommands",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerCommands", targets: ["ExplorerCommands"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
        .package(path: "../ExplorerModel"),
        .package(path: "../ExplorerFileSystem"),
        .package(path: "../ExplorerOperations"),
        .package(path: "../ExplorerSystem"),
        .package(path: "../ExplorerStores"),
        .package(path: "../ExplorerSearch"),
        .package(path: "../ExplorerPreview"),
    ],
    targets: [
        .target(
            name: "ExplorerCommands",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
                .product(name: "ExplorerOperations", package: "ExplorerOperations"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
                .product(name: "ExplorerStores", package: "ExplorerStores"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerCommandsTests",
            dependencies: [
                "ExplorerCommands",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerModelTestSupport", package: "ExplorerModel"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
                .product(name: "ExplorerOperations", package: "ExplorerOperations"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
                .product(name: "ExplorerStores", package: "ExplorerStores"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
