import AppKit
import DwarfshellCore

/// Draws the files that build.sh puts in the app, and one board to look at.
func drawIcon(_ folder: URL) throws -> Int32 {
    func write(_ image: CGImage?, _ path: String) throws {
        let to = folder.appending(path: path)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw ChatError("The drawing failed") }
        try png.write(to: to)
    }
    let off = IconPose(IconState(fire: .off))
    for size in [16, 32, 128, 256, 512] {
        try write(IconArt.image(off, dark: false, pixels: size), "AppIcon.iconset/icon_\(size)x\(size).png")
        try write(IconArt.image(off, dark: false, pixels: size * 2), "AppIcon.iconset/icon_\(size)x\(size)@2x.png")
    }
    try write(IconArt.image(off, dark: false, pixels: 1024, rounded: false), "AppIcon.icon/Assets/light.png")
    try write(IconArt.image(off, dark: true, pixels: 1024, rounded: false), "AppIcon.icon/Assets/dark.png")

    let states: [IconState] = [.init(fire: .off), .init(fire: .loading), .init(fire: .ready), .init(fire: .inference), .init(fire: .command),
                               .init(fire: .ready, light: .unread), .init(fire: .inference, light: .unread), .init(fire: .ready, light: .waiting)]
    let side = 240, c = CGContext(data: nil, width: side * states.count, height: side * 2 + 160, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let row = c.height / 2
    for (r, dark) in [true, false].enumerated() {
        c.setFillColor(gray: dark ? 0.28 : 0.89, alpha: 1)
        c.fill(CGRect(x: 0, y: r * row, width: c.width, height: row))
        for (i, s) in states.enumerated() {
            for (pixels, x, y) in [(side, 0, 80), (64, 30, 10), (32, 130, 26)] {
                c.draw(IconArt.image(IconPose(s), time: 1.2, dark: dark, pixels: pixels)!, in: CGRect(x: i * side + x, y: r * row + y, width: pixels, height: pixels))
            }
        }
    }
    try write(c.makeImage(), "states.png")
    print(folder.path)
    return 0
}
