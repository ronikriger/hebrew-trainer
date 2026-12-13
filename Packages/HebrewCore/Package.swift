// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HebrewCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HebrewCore", targets: ["HebrewCore"])
    ],
    targets: [
        .target(
            name: "HebrewCore",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "HebrewCoreTests",
            dependencies: ["HebrewCore"]
        )
    ]
)
