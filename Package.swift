// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ration",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Ration", targets: ["Ration"]),
        .library(name: "RationCore", targets: ["RationCore"]),
    ],
    targets: [
        // Parsing, validation and alert scheduling. Testable without launching the app.
        .target(name: "RationCore"),
        // Thin SwiftUI shell. Holds no logic worth testing.
        .executableTarget(name: "Ration", dependencies: ["RationCore"]),
        .testTarget(name: "RationCoreTests", dependencies: ["RationCore"]),
    ]
)
