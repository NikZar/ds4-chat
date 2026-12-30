import Compression
import Foundation
import Testing
@testable import DwarfshellCore

/// A PNG as Chromium makes it, with every row filtered in another way.
private func png(_ w: Int, _ h: Int, n: Int = 3, depth: UInt8 = 8, claims: (Int, Int)? = nil, extra: Int = 0, point: (Int, Int, Int) -> UInt8) -> Data {
    func number(_ v: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(v >> $0 & 255) } }
    func part(_ kind: String, _ d: [UInt8]) -> [UInt8] { number(d.count) + Array(kind.utf8) + d + [0, 0, 0, 0] }
    var raw: [UInt8] = []
    let all = (0..<h).map { y in (0..<(w * n)).map { point($0 / n, y, $0 % n) } }
    for y in 0..<h {
        let f = y % 5
        raw.append(UInt8(f))
        for x in 0..<(w * n) {
            let a = x < n ? 0 : Int(all[y][x - n]), b = y == 0 ? 0 : Int(all[y - 1][x]), c = x < n || y == 0 ? 0 : Int(all[y - 1][x - n])
            let p = a + b - c, near = [a, b, c].min { abs(p - $0) < abs(p - $1) }!
            raw.append(all[y][x] &- UInt8([0, a, b, (a + b) / 2, near][f]))
        }
    }
    raw += [UInt8](repeating: 0, count: extra)
    var packed = [UInt8](repeating: 0, count: raw.count + 1000)
    packed.removeSubrange(compression_encode_buffer(&packed, packed.count, raw, raw.count, nil, COMPRESSION_ZLIB)...)
    let size = claims ?? (w, h)
    return Data([137, 80, 78, 71, 13, 10, 26, 10] + part("IHDR", number(size.0) + number(size.1) + [depth, n == 3 ? 2 : 6, 0, 0, 0])
        + part("IDAT", [0x78, 1] + packed.prefix(9)) + part("IDAT", packed.dropFirst(9) + [0, 0, 0, 0]) + part("IEND", []))
}

@Suite struct BrowserTests {
    private let point: (Int, Int, Int) -> UInt8 = { UInt8(truncatingIfNeeded: $0 * 37 + $1 * 91 + $2 * 53) }

    @Test(arguments: [3, 4]) func readsThePictureOfChromium(n: Int) throws {
        let p = try #require(PlainPNG(png(23, 11, n: n, point: point)))
        #expect(p.width == 23 && p.height == 11 && p.pixels.count == 23 * 11 * 4)
        for (x, y) in [(0, 0), (22, 0), (3, 1), (0, 4), (22, 10)] { for k in 0..<3 { #expect(p.pixels[(y * 23 + x) * 4 + k] == point(x, y, k)) } }
    }

    @Test func refusesEveryOtherPicture() {
        let good = png(9, 6, point: point)
        #expect(PlainPNG(good) != nil)
        #expect(PlainPNG(png(9, 6, depth: 16, point: point)) == nil)
        // More or less than it says.
        #expect(PlainPNG(png(9, 6, claims: (9, 7), point: point)) == nil && PlainPNG(png(9, 6, extra: 1, point: point)) == nil)
        for c in [(0, 6), (9, 0), (60_000, 60_000), (2001, 6), (0xffff_ffff, 1)] { #expect(PlainPNG(png(9, 6, claims: c, point: point)) == nil) }
        #expect(PlainPNG(Data()) == nil && PlainPNG(Data("GIF89a".utf8)) == nil)
        for n in 0..<good.count { #expect(PlainPNG(good.prefix(n)) == nil) }
        // Whatever is changed in it, it answers.
        for i in good.indices { for v in [0, 1, 127, 255] as [UInt8] { var d = good; d[i] = v; _ = PlainPNG(d) } }
    }

    @Test func theAddressIsOnlyText() {
        let p = png(2, 2, point: point).base64EncodedString()
        #expect(Workshop.picture("http://localhost:3000/\u{202E}x\n\(p)\n")?.address.contains("\u{202E}") == false)
        #expect(Workshop.picture("\n\(p)")?.address == "")
        #expect(Workshop.picture("http://localhost\nnot a picture") == nil && Workshop.picture("") == nil)
    }

    @Test func onlyItsOwnCommandIsTheBrowser() {
        func s(_ c: String) -> Sessions.Session { .init(id: "1", project: "p", name: "browser", command: c, startedAt: Date(), port: nil) }
        #expect(s(" browser serve\n").isBrowser && !s("browser serve; ls").isBrowser && !s("npm run dev").isBrowser)
    }

    @Test func onlyIsolatedProjectsHearOfIt() {
        #expect(Conversation.defaultSystemPrompt(project: "p").contains(AgentBrowser.command))
        #expect(!Conversation.defaultSystemPrompt(project: "p", folder: "/x").contains(AgentBrowser.command) && !Conversation.defaultSystemPrompt().contains(AgentBrowser.command))
    }

    @Test func theAppAndTheScriptAgree() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../workshop").standardizedFileURL
        let s = try String(contentsOf: folder.appending(path: "add-browser.sh"), encoding: .utf8)
        #expect(s.contains("\nbytes=\(AgentBrowser.bytes)\n"))
        #expect(s.firstMatch(of: #/\nsum=[0-9a-f]{64}\n/#) != nil)
    }

    @Test func aPageAskedForManyTimesIsAHabitToo() {
        var s = ProjectSettings()
        let r = SiteRequest(project: "p", host: "example.org", level: .read, method: "GET", path: "/", page: "www.example.org")
        for _ in 0..<SiteHabit.enough { s.learn(r, .page, message: UUID()) }
        #expect(s.suggestion(for: r) != nil)
        s.learn(r, .no, message: UUID())
        #expect(s.suggestion(for: r) == nil)
    }

    /// What the two Python programs and the app tell each other.
    @Test func theGuardianKnowsThePages() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../workshop").standardizedFileURL
        let guardian = try String(contentsOf: folder.appending(path: "guardian.py"), encoding: .utf8), browser = try String(contentsOf: folder.appending(path: "browser.py"), encoding: .utf8)
        for a in [SiteRequest.Answer.no, .once, .page, .always, .block] { #expect(guardian.contains("\"\(a.rawValue)\"")) }
        #expect(guardian.contains(#"o["op"] == "closed""#) && guardian.contains(#"BROWSER = "+browser""#) && browser.contains("+browser:"))
        #expect(guardian.contains(#"pop("ds4-ask""#) && browser.contains("Ds4-Ask: "))
    }
}
