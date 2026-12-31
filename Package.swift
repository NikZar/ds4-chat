// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Dwarfshell",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "DS4Link", targets: ["DS4Link"])],
    targets: [
        // What the Mac and the iPhone say to each other, the icons they both draw and the dictation. The only part that runs on both.
        .target(name: "DS4Link"),
        // Finds the processes of a light project. In C, because Swift cannot call what it needs.
        .target(name: "CFence"),
        .target(name: "DwarfshellCore", dependencies: ["DS4Link", "CFence"]),
        .executableTarget(name: "DwarfshellMac", dependencies: ["DwarfshellCore", "DS4Link"]),
        .executableTarget(name: "dwarfshell-check", dependencies: ["DwarfshellCore", "DS4Link"]),
        .testTarget(name: "DwarfshellCoreTests", dependencies: ["DwarfshellCore", "DwarfshellMac", "DS4Link"], exclude: ["JellyMoments.json", "service.py"]),
    ]
)
