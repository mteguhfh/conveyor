// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Conveyor",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Conveyor", targets: ["Conveyor"]),
        .library(name: "ConveyorCore", targets: ["ConveyorCore"]),
    ],
    targets: [
        // Pure layout, settings and geometry maths. No AppKit, no Accessibility,
        // so every rule here can be covered by unit tests on any machine.
        .target(name: "ConveyorCore", path: "Sources/ConveyorCore"),

        // The menu bar app: Accessibility plumbing, event tap, strip engine.
        .executableTarget(
            name: "Conveyor",
            dependencies: ["ConveyorCore"],
            path: "Sources/Conveyor"
        ),

        .testTarget(
            name: "ConveyorCoreTests",
            dependencies: ["ConveyorCore"],
            path: "Tests/ConveyorCoreTests"
        ),
    ],
    swiftLanguageVersions: [.v5]
)
