// swift-tools-version:6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "ExplorerChromeUI",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ExplorerChromeUI", targets: ["ExplorerChromeUI"]),
    ],
    dependencies: [
        .package(path: "../ExplorerTestSupport"),
        .package(path: "../ExplorerCore"),
        .package(path: "../ExplorerModel"),
        .package(path: "../ExplorerDesign"),
        .package(path: "../ExplorerPreview"),
        // Tests only: scripted natural-language interpreters (SRCH-065).
        .package(path: "../ExplorerSearch"),
        // Tests only: they build other apps' progress snapshots (MAC-G051).
        .package(path: "../ExplorerFileSystem"),
    ],
    targets: [
        .target(
            name: "ExplorerChromeUI",
            dependencies: [
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerDesign", package: "ExplorerDesign"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
            ],
            resources: [.process("Resources")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "ExplorerChromeUITests",
            dependencies: [
                "ExplorerChromeUI",
                .product(name: "ExplorerCore", package: "ExplorerCore"),
                .product(name: "ExplorerModel", package: "ExplorerModel"),
                .product(name: "ExplorerModelTestSupport", package: "ExplorerModel"),
                .product(name: "ExplorerDesignTestSupport", package: "ExplorerDesign"),
                .product(name: "ExplorerDesign", package: "ExplorerDesign"),
                .product(name: "ExplorerPreview", package: "ExplorerPreview"),
                .product(name: "ExplorerTestSupport", package: "ExplorerTestSupport"),
                .product(name: "ExplorerSearch", package: "ExplorerSearch"),
                .product(name: "ExplorerFileSystem", package: "ExplorerFileSystem"),
            ],
            swiftSettings: swiftSettings
        ),
    ]
)
