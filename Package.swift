// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ticky",
    platforms: [
        .macOS(.v14),
        .watchOS(.v11)
    ],
    products: [
        .library(name: "TickyCore", targets: ["TickyCore"]),
        .library(name: "TickyWatchAudio", targets: ["TickyWatchAudio"])
    ],
    targets: [
        .target(name: "TickyCore"),
        .target(name: "TickyWatchAudio", dependencies: ["TickyCore"]),
        .testTarget(name: "TickyCoreTests", dependencies: ["TickyCore"])
    ]
)
