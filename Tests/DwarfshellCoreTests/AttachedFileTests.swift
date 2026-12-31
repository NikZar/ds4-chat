import AppKit
import PDFKit
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

@MainActor @Suite struct AttachedFileTests {
    /// A PDF whose pages hold a text, or only a grey picture where it is nil.
    private func pdf(_ pages: [String?], named name: String = "test.pdf", padding: Int = 0, password: String? = nil) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "attached-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let u = folder.appending(path: name)
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let info = password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] as CFDictionary }
        let c = try #require(CGContext(u as CFURL, mediaBox: &box, info))
        for p in pages {
            c.beginPDFPage(nil)
            if let p {
                NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                (p as NSString).draw(in: box.insetBy(dx: 20, dy: 20), withAttributes: [.font: NSFont.systemFont(ofSize: 6)])
                NSGraphicsContext.current = nil
            } else { c.setFillColor(gray: 0.5, alpha: 1); c.fill(CGRect(x: 100, y: 100, width: 300, height: 300)) }
            c.endPDFPage()
        }
        c.closePDF()
        if padding > 0 {
            let h = try FileHandle(forWritingTo: u); try h.seekToEnd()
            try h.write(contentsOf: Data(("\n%" + String(repeating: "x", count: padding) + "\n").utf8)); try h.close()
        }
        return u
    }

    @Test func theTextOfAPDFIsRead() throws {
        let l = try AttachedFile.load(pdf(["Hello from page one", nil, "Goodbye"]), context: 32768)
        let a = try #require(l.attachments.first)
        #expect(l.attachments.count == 1 && l.notice == nil && a.kind == .text && a.name == "test.pdf")
        #expect(a.text == "[Page 1 of 3]\nHello from page one\n\n[Page 2 of 3]\n[No text on this page: it may be a picture.]\n\n[Page 3 of 3]\nGoodbye")
    }

    @Test func aLargeFileWithLittleTextIsFine() throws {
        let u = try pdf(["A short resume"], padding: 95 * 1024)
        #expect(try u.resourceValues(forKeys: [.fileSizeKey]).fileSize! > 48 * 1024)
        #expect(try AttachedFile.load(u, context: 32768).attachments.first?.text == "A short resume")
    }

    @Test func tooMuchTextIsRefused() throws {
        let u = try pdf(Array(repeating: String(repeating: "many words ", count: 300), count: 4))
        #expect(throws: Problem.self) { try AttachedFile.load(u, context: 4096) }
    }

    @Test func aScanBecomesPictures() throws {
        let short = try AttachedFile.load(pdf([nil, nil]), context: 32768)
        #expect(short.attachments.map(\.name) == ["test.pdf, 1", "test.pdf, 2"] && short.attachments.allSatisfy { $0.kind == .image } && short.notice == nil)
        let long = try AttachedFile.load(pdf(Array(repeating: nil, count: 12)), context: 131072)
        #expect(long.attachments.count == 10 && long.notice != nil)
        let tight = try AttachedFile.load(pdf([nil, nil, nil, nil]), context: 6000)
        #expect(tight.attachments.count == 2 && tight.notice != nil)
    }

    @Test func aLockedOrBrokenPDFSaysSo() throws {
        let locked = try pdf(["Secret"], password: "key")
        #expect(throws: Problem.self) { try AttachedFile.load(locked, context: 32768) }
        let broken = locked.deletingLastPathComponent().appending(path: "broken.pdf")
        try Data("not a pdf".utf8).write(to: broken)
        #expect(throws: Problem.self) { try AttachedFile.load(broken, context: 32768) }
    }
}
