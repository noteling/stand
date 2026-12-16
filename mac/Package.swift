// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Stand",
    platforms: [.macOS("14.2")], // 14.2 for Core Audio process taps
    targets: [
        // Public avatar state and a renderer shared by the preview and the camera process.
        .target(name: "StandAvatar", path: "Sources/StandAvatar"),
        // What the app is made of: the voice model connection, everything it hears, the speakers, the project's text files.
        .target(name: "StandCore", dependencies: ["StandAvatar"], path: "Sources/StandCore"),
        // The app. The same binary also runs `--probe` checks from the command line.
        .executableTarget(name: "Stand", dependencies: ["StandCore", "StandAvatar"], path: "Sources/Stand"),
        .executableTarget(name: "StandCamera", dependencies: ["StandAvatar"], path: "Sources/StandCamera"),
        // Deterministic checks use the same CLT-only toolchain as the app (no XCTest dependency).
        .executableTarget(name: "LaunchChecks", dependencies: ["StandCore"], path: "Checks/LaunchChecks"),
        .executableTarget(name: "AvatarChecks", dependencies: ["StandAvatar", "StandCore"], path: "Checks/AvatarChecks"),
    ]
)
