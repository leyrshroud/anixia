// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnixCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "AnixCore",
            targets: ["AnixCore"]
        ),
    ],
    targets: [
        .target(
            name: "AnixCore",
            path: "Sources/AnixCore"
        ),
        .testTarget(
            name: "AnixCoreTests",
            dependencies: ["AnixCore"],
            path: "Tests/AnixCoreTests"
        ),
    ]
)
