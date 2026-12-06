// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NudgeOrbit",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NudgeOrbitCore", targets: ["NudgeOrbitCore"]),
        .executable(name: "NudgeOrbit", targets: ["NudgeOrbit"])
    ],
    targets: [
        .target(
            name: "NudgeOrbitCore"
        ),
        .executableTarget(
            name: "NudgeOrbit",
            dependencies: ["NudgeOrbitCore"],
            linkerSettings: [
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "NudgeOrbitCoreTests",
            dependencies: ["NudgeOrbitCore"]
        )
    ]
)
