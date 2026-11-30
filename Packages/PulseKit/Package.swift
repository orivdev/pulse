// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PulseKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "PulseCore", targets: ["PulseCore"]),
        .library(name: "PulseStore", targets: ["PulseStore"]),
        .library(name: "PulseDesign", targets: ["PulseDesign"]),
    ],
    targets: [
        // Process and system sampling, attribution, alert rules. No UI, no network.
        .target(name: "PulseCore"),
        // Local SQLite history (system SQLite, no third-party dependency).
        .target(
            name: "PulseStore",
            dependencies: ["PulseCore"],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // Design tokens and shared SwiftUI components.
        .target(name: "PulseDesign", dependencies: ["PulseCore"]),
        .testTarget(name: "PulseCoreTests", dependencies: ["PulseCore"]),
        .testTarget(name: "PulseStoreTests", dependencies: ["PulseStore"]),
    ]
)
