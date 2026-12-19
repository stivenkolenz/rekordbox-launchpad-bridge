// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LaunchpadCueBridge",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "BridgeCore"),
        .executableTarget(name: "LaunchpadCueBridge", dependencies: ["BridgeCore"]),
        .testTarget(name: "BridgeCoreTests", dependencies: ["BridgeCore"]),
    ]
)
