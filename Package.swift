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
        .library(name: "TickyCore", targets: ["TickyCore"]),
        .library(name: "TickyWatchAudio", targets: ["TickyWatchAudio"]),
        .library(name: "TickyPhoneAudio", targets: ["TickyPhoneAudio"])
    ],
    targets: [
        .target(name: "TickyCore"),
        .target(name: "TickyWatchAudio", dependencies: ["TickyCore"]),
        .target(name: "TickyPhoneAudio", dependencies: ["TickyCore"]),
        .testTarget(name: "TickyCoreTests", dependencies: ["TickyCore"]),
        .testTarget(name: "TickyPhoneTests", dependencies: ["TickyCore", "TickyPhoneAudio"])
    ]
)
