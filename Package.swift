// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SpaceManager",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SpaceManager", targets: ["SpaceManager"])
    ],
    targets: [
        .executableTarget(
            name: "SpaceManager",
            path: "Sources/SpaceManager"
        )
    ]
)
