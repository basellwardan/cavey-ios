// swift-tools-version:5.9
// Only for `swift test`: checks the core logic without a simulator.
// The iPhone app itself is described in project.yml.
import PackageDescription

let package = Package(
    name: "CaveyCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CaveyCore", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["CaveyCore"], path: "Tests/CoreTests"),
    ]
)
