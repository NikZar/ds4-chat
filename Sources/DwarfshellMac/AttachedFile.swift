import AppKit
import DwarfshellCore
import PDFKit
import UniformTypeIdentifiers

/// A file of the Mac as something to send with a message.
enum AttachedFile {
    struct Loaded {
        var attachments: [Attachment]
        /// What the user should know, when not all of the file is there.
        var notice: String?
    }

    /// A text file whole, the text of a PDF, or an image made small enough. `context` is how much the model can read.
    static func load(_ u: URL, context: Int) throws -> Loaded {
        // ds4-agent also bounds what a single read can add to the context.
        let limit = min(128 * 1024, context * 3 / 2)
        if UTType(filenameExtension: u.pathExtension)?.conforms(to: .pdf) == true { return try pdf(u, limit: limit, context: context) }
        return Loaded(attachments: [try plain(u, limit: limit)])
    }

    private static func plain(_ u: URL, limit: Int) throws -> Attachment {
        let name = u.lastPathComponent
        if UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true {
            guard let i = NSImage(contentsOf: u), let a = encode(i, name: name)
            else { throw Problem("the image cannot be read") }
            return a
        }
        let size = try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= limit else {
            throw Problem("the file is \(size / 1024) KB; with this context the maximum is \(limit / 1024) KB")
        }
        guard let s = String(data: try Data(contentsOf: u), encoding: .utf8), !s.contains("\0")
        else { throw Problem("it is not a text file, a PDF or an image") }
        return Attachment(name: name, text: s)
    }

    /// The limit is on the text: the size of the file says nothing about it. Pages that are only pictures go as images.
    private static func pdf(_ u: URL, limit: Int, context: Int) throws -> Loaded {
        let name = u.lastPathComponent
        guard let d = PDFDocument(url: u), d.pageCount > 0 else { throw Problem("the PDF cannot be read") }
        guard !d.isLocked else { throw Problem("the PDF is protected by a password") }
        var text = "", hasText = false
        for i in 0..<d.pageCount {
            let page = (d.page(at: i)?.string ?? "").replacing("\0", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !page.isEmpty { hasText = true }
            // Read by the model, so in English.
            if d.pageCount > 1 { text += "[Page \(i + 1) of \(d.pageCount)]\n" }
            text += (page.isEmpty ? "[No text on this page: it may be a picture.]" : page) + "\n\n"
            guard !hasText || text.utf8.count <= limit else {
                throw Problem("the text of the PDF is too long: with this context the maximum is \(limit / 1024) KB. Attach only the pages you need.")
            }
        }
        if hasText { return Loaded(attachments: [Attachment(name: name, text: text.trimmingCharacters(in: .whitespacesAndNewlines))]) }
        // A scan. Half of the context stays free for the chat.
        var pages: [Attachment] = [], tokens = 0
        for i in 0..<min(d.pageCount, 10) {
            guard let p = d.page(at: i), let a = encode(p.thumbnail(of: CGSize(width: 1120, height: 1120), for: .cropBox), name: d.pageCount > 1 ? "\(name), \(i + 1)" : name)
            else { throw Problem("the PDF cannot be read") }
            tokens += a.tokens
            if !pages.isEmpty, tokens > context / 2 { break }
            pages.append(a)
        }
        return Loaded(attachments: pages, notice: pages.count == d.pageCount ? nil
            : String(localized: "the PDF has no text, only pictures: \(pages.count) of its \(d.pageCount) pages are attached, from the first"))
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
