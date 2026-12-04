// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaskRadar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TaskRadarCore", targets: ["TaskRadarCore"]),
        .executable(name: "TaskRadar", targets: ["TaskRadar"])
    ],
    targets: [
        .target(
            name: "TaskRadarCore"
        ),
        .executableTarget(
            name: "TaskRadar",
            dependencies: ["TaskRadarCore"],
            linkerSettings: [
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "TaskRadarCoreTests",
            dependencies: ["TaskRadarCore"]
        )
    ]
)
