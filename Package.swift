// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DS4Chat",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "DS4ChatCore"),
        .executableTarget(name: "DS4Chat", dependencies: ["DS4ChatCore"]),
        .executableTarget(name: "ds4chat-check", dependencies: ["DS4ChatCore"]),
        .testTarget(name: "DS4ChatCoreTests", dependencies: ["DS4ChatCore", "DS4Chat"]),
    ]
)
