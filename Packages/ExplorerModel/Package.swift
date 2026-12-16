// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerModel",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerModel", targets: ["ExplorerModel"]),
        // The model's test doubles (fakes of every service, recording UI contracts, the test
        // harness): only test targets depend on it, so no app build links it.
        .library(name: "ExplorerModelTestSupport", targets: ["ExplorerModelTestSupport"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
        .package(path: "../ExplorerFileSystem"),
        .package(path: "../ExplorerOperations"),
        .package(path: "../ExplorerSystem"),
        .package(path: "../ExplorerStores"),
        .package(path: "../ExplorerSearch"),
        .package(path: "../ExplorerPreview"),
    ],
    targets: [
        .target(
            name: "ExplorerModel",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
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
        .target(
            name: "ExplorerModelTestSupport",
            dependencies: [
                "ExplorerModel",
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
                .product(name: "ExplorerOperations", package: "ExplorerOperations"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
                .product(name: "ExplorerStores", package: "ExplorerStores"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerModelTests",
            dependencies: [
                "ExplorerModel",
                "ExplorerModelTestSupport",
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
