// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OrbitaDel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OrbitaDelCore", targets: ["OrbitaDelCore"]),
        .executable(name: "OrbitaDel", targets: ["OrbitaDel"])
    ],
    targets: [
        .target(
            name: "OrbitaDelCore"
        ),
        .executableTarget(
            name: "OrbitaDel",
            dependencies: ["OrbitaDelCore"],
            linkerSettings: [
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "OrbitaDelCoreTests",
            dependencies: ["OrbitaDelCore"]
        )
    ]
)
