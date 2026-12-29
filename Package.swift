// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DS4Chat",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "DS4Link", targets: ["DS4Link"])],
    targets: [
        // What the Mac and the iPhone say to each other. The only part that runs on both.
        .target(name: "DS4Link"),
        .target(name: "DS4ChatCore", dependencies: ["DS4Link"]),
        .executableTarget(name: "DS4Chat", dependencies: ["DS4ChatCore", "DS4Link"]),
        .executableTarget(name: "ds4chat-check", dependencies: ["DS4ChatCore", "DS4Link"]),
        .testTarget(name: "DS4ChatCoreTests", dependencies: ["DS4ChatCore", "DS4Chat", "DS4Link"]),
    ]
)
