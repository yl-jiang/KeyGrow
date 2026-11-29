// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyGrow",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KeyGrowCore"),
        .executableTarget(
            name: "KeyGrow",
            dependencies: ["KeyGrowCore"],
            resources: [.process("Resources")]
        )
    ]
)
