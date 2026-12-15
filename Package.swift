// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ticky",
    platforms: [
        .macOS(.v14),
        .iOS(.v18),
        .watchOS(.v11)
    ],
    products: [
        .library(name: "TickyLocalization", targets: ["TickyLocalization"]),
        .library(name: "TickyCore", targets: ["TickyCore"]),
        .library(name: "TickyWatchAudio", targets: ["TickyWatchAudio"]),
        .library(name: "TickyPhoneAudio", targets: ["TickyPhoneAudio"])
    ],
    targets: [
        .target(
            name: "TickyLocalization",
            resources: [.process("Resources")]
        ),
        .target(name: "TickyCore"),
        .target(name: "TickyAudio", dependencies: ["TickyCore"]),
        .target(name: "TickyWatchAudio", dependencies: ["TickyCore", "TickyAudio"]),
        .target(name: "TickyPhoneAudio", dependencies: ["TickyCore", "TickyAudio"]),
        .testTarget(name: "TickyCoreTests", dependencies: ["TickyCore"]),
        .testTarget(name: "TickyLocalizationTests", dependencies: ["TickyLocalization"]),
        .testTarget(name: "TickyAudioTests", dependencies: ["TickyCore", "TickyAudio"]),
        .testTarget(name: "TickyPhoneTests", dependencies: ["TickyCore", "TickyPhoneAudio"])
    ]
)
