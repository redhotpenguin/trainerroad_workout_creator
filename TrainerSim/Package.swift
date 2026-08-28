// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TrainerSim",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(
            name: "TrainerSim",
            path: "Sources/TrainerSim"
        )
    ]
)
