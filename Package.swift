// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FlumeMac",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(name: "FlumeKit", targets: ["FlumeKit"]),
        .executable(name: "ParserCheck", targets: ["ParserCheck"]),
        .executable(name: "FlumeMac", targets: ["FlumeMac"])
    ],
    targets: [
        .target(
            name: "FlumeKit",
            path: "Sources/FlumeKit"
        ),
        .executableTarget(
            name: "FlumeMac",
            dependencies: ["FlumeKit"],
            path: "Sources/FlumeMac"
        ),
        .executableTarget(
            name: "ParserCheck",
            dependencies: ["FlumeKit"],
            path: "Tools/ParserCheck"
        ),
        .testTarget(
            name: "FlumeKitTests",
            dependencies: ["FlumeKit", "FlumeMac"],
            path: "Tests/FlumeKitTests"
        )
    ]
)
