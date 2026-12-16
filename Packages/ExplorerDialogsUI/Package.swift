// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerDialogsUI",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerDialogsUI", targets: ["ExplorerDialogsUI"]),
        // The recording dialog host, window presenter, settings services, panels, folder
        // chooser and hot-key probe of the tests: only test targets depend on it, so no app build
        // links it.
        .library(name: "ExplorerDialogsUITestSupport", targets: ["ExplorerDialogsUITestSupport"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
        .package(path: "../ExplorerModel"),
        .package(path: "../ExplorerDesign"),
        .package(path: "../ExplorerPreview"),
        .package(path: "../ExplorerSearch"),
        .package(path: "../ExplorerStores"),
        .package(path: "../ExplorerSystem"),
        .package(path: "../ExplorerFileSystem"),
        // The value types of the DialogPresenting contract (FileConflict, OperationFailure,
        // FailurePresentation, OperationQuestion, DeleteConfirmation …) live in ExplorerOperations.
        .package(path: "../ExplorerOperations"),
    ],
    targets: [
        .target(
            name: "ExplorerDialogsUI",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerDesign", package: "ExplorerDesign"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerStores", package: "ExplorerStores"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
                .product(name: "ExplorerOperations", package: "ExplorerOperations"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "ExplorerDialogsUITestSupport",
            dependencies: [
                "ExplorerDialogsUI",
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerDialogsUITests",
            dependencies: [
                "ExplorerDialogsUI",
                "ExplorerDialogsUITestSupport",
                .product(name: "ExplorerModelTestSupport", package: "ExplorerModel"),
                .product(name: "ExplorerDesignTestSupport", package: "ExplorerDesign"),
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerDesign", package: "ExplorerDesign"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
                .product(name: "ExplorerOperations", package: "ExplorerOperations"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
                .product(name: "ExplorerSystem", package: "ExplorerSystem"),
                .product(name: "ExplorerStores", package: "ExplorerStores"),
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
