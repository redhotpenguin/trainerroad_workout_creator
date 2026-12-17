// swift-tools-version: 6.2
import PackageDescription

// Shared code for Coach Says on macOS, iPadOS and iOS.
let package = Package(
    name: "WorkoutKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "WorkoutCore", targets: ["WorkoutCore"]),
        .library(name: "Persistence", targets: ["Persistence"]),
        .library(name: "TrainerRoadSync", targets: ["TrainerRoadSync"]),
        .library(name: "TrainerKit", targets: ["TrainerKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "6.29.3"),
    ],
    targets: [
        // Models, MRC format, power metrics, export, units. No dependencies.
        .target(name: "WorkoutCore"),
        // SQLite via GRDB: schema, migrations, repository.
        .target(name: "Persistence", dependencies: [
            "WorkoutCore",
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
        // Optional TrainerRoad sign-in and sync. Mac only in the app; delete
        // after the TrainerRoad cutoff.
        .target(name: "TrainerRoadSync", dependencies: ["WorkoutCore", "Persistence"]),
        // Trainer, heart-rate and fan connections over Bluetooth and DIRCON.
        .target(name: "TrainerKit"),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"]),
        .testTarget(name: "TrainerKitTests", dependencies: ["TrainerKit"]),
        .testTarget(name: "PersistenceTests", dependencies: [
            "Persistence", .product(name: "GRDB", package: "GRDB.swift"),
        ]),
    ],
    swiftLanguageModes: [.v5]
)
