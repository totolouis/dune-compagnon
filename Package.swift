// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Dune",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure logic: sprite sheet model, behaviour state machine. No AppKit, unit tested.
        .target(name: "DuneCore"),
        // The desktop companion.
        .executableTarget(name: "Dune", dependencies: ["DuneCore"]),
        // Offline tool: photos -> palette -> sprite sheet + app icon.
        .executableTarget(name: "SpriteForge"),
        .testTarget(name: "DuneCoreTests", dependencies: ["DuneCore"]),
    ]
)
