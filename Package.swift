// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NVControl",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "NVControlCore", targets: ["NVControlCore"]),
        .executable(name: "NVControl", targets: ["NVControl"])
    ],
    targets: [
        .target(
            name: "NVControlCore",
            path: "Sources/NVControlCore"
        ),
        .executableTarget(
            name: "NVControl",
            dependencies: ["NVControlCore"],
            path: "Sources/NVControl"
        ),
        .testTarget(
            name: "NVControlCoreTests",
            dependencies: ["NVControlCore"],
            path: "Tests/NVControlCoreTests"
        )
    ]
)
