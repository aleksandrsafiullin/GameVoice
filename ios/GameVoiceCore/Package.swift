// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GameVoiceCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "GameVoiceCore", targets: ["GameVoiceCore"]),
    ],
    targets: [
        .target(
            name: "GameVoiceCore",
            dependencies: [],
            path: "Sources/GameVoiceCore"
        ),
        .testTarget(
            name: "GameVoiceCoreTests",
            dependencies: ["GameVoiceCore"],
            path: "Tests/GameVoiceCoreTests"
        ),
    ]
)
