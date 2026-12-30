import AppKit
import DwarfshellCore
import UniformTypeIdentifiers

/// A file of the Mac as something to send with a message.
enum AttachedFile {
    /// A text file whole, or an image made small enough. `context` is how much the model can read.
    static func load(_ u: URL, context: Int) throws -> Attachment {
        let name = u.lastPathComponent
        if UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true {
            guard let i = NSImage(contentsOf: u), let a = encode(i, name: name)
            else { throw ChatError("the image cannot be read") }
            return a
        }
        // ds4-agent also bounds what a single read can add to the context.
        let limit = min(128 * 1024, context * 3 / 2)
        let size = try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else {
            throw ChatError("the file is \(size / 1024) KB; with this context the maximum is \(limit / 1024) KB")
        }
        guard let s = String(data: try Data(contentsOf: u), encoding: .utf8), !s.contains("\0")
        else { throw ChatError("it is neither a UTF-8 text file nor an image") }
        return Attachment(name: name, text: s)
    }

    /// The encoder reads 28 pixel squares: 1120 pixels cost at most 1600 tokens.
    private static func encode(_ image: NSImage, name: String) -> Attachment? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, 1120 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(.white)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = c.makeImage(),
              let data = NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:]) else { return nil }
        return Attachment(name: name, image: data, mime: "image/png", tokens: (w / 28 + 1) * (h / 28 + 1))
    }
}
