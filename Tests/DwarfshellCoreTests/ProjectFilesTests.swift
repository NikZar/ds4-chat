import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct UntarTests {
    private func entry(_ name: String, _ body: String = "", kind: Character = "0", link: String = "", mode: String = "0000644", size: String? = nil) -> Data {
        var h = Data(count: 512)
        func put(_ s: String, _ at: Int) { h.replaceSubrange(at..<at + s.utf8.count, with: Data(s.utf8)) }
        put(name, 0); put(mode, 100)
        put(size ?? String(repeating: "0", count: 11 - String(body.utf8.count, radix: 8).count) + String(body.utf8.count, radix: 8), 124)
        put("        ", 148); put(String(kind), 156); put(link, 157); put("ustar  ", 257)
        let sum = String(h.reduce(0) { $0 + Int($1) }, radix: 8)
        put(String(repeating: "0", count: 6 - sum.count) + sum + "\0 ", 148)
        var d = h + Data(body.utf8)
        d.append(Data(count: (512 - d.count % 512) % 512))
        return d
    }

    private func extract(_ entries: [Data], end: Bool = true) throws -> (root: URL, skipped: Int) {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), root = base.appending(path: "root")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let a = base.appending(path: "a.tar")
        try (entries.reduce(Data(), +) + Data(count: end ? 1024 : 0)).write(to: a)
        return (root, try Untar.extract(a, to: root))
    }

    private func contents(_ root: URL) -> [String] { ((try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? []).sorted() }

    @Test func normalFiles() throws {
        let long = String(repeating: "x", count: 150) + ".txt"
        let (r, s) = try extract([entry("./d/", kind: "5"), entry("./d/a.txt", "hello"), entry("././@LongLink", "./d/\(long)\0", kind: "L"),
                                  entry("./d/xxx", "long"), entry("./empty")])
        #expect(s == 0 && contents(r) == ["d", "d/a.txt", "d/\(long)", "empty"])
        #expect(try String(contentsOf: r.appending(path: "d/a.txt"), encoding: .utf8) == "hello")
    }

    @Test func nothingLeavesTheFolder() throws {
        let (r, s) = try extract([entry("../outside", "x"), entry("/tmp/ds4-outside", "x"), entry("a/../../outside", "x"),
                                  entry("link", kind: "2", link: "/tmp"), entry("link/ds4-outside", "inside"),
                                  entry("hard", "x", kind: "1", link: "/etc/hosts"), entry("dev", kind: "3"), entry("ok", "x")])
        #expect(s == 6 && contents(r) == ["link", "link/ds4-outside", "ok"])
        #expect(contents(r.deletingLastPathComponent()).allSatisfy { $0 == "a.tar" || $0.hasPrefix("root") })
        #expect(!FileManager.default.fileExists(atPath: "/tmp/ds4-outside"))
    }

    @Test func sameNameIsNotOverwritten() throws {
        let (r, s) = try extract([entry("a", "one"), entry("a", "two"), entry("b\u{202E}txt.app", "x")])
        #expect(s == 1 && contents(r) == ["a", "b⟨U+202E⟩txt.app"])
        #expect(try String(contentsOf: r.appending(path: "a"), encoding: .utf8) == "one")
    }

    @Test func appsAreMarkedAsDownloaded() throws {
        let (r, _) = try extract([entry("X.app/Contents/MacOS/X", "x", mode: "0007755")])
        for p in ["X.app", "X.app/Contents", "X.app/Contents/MacOS/X"] {
            #expect(getxattr(r.appending(path: p).path, "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(p)")
        }
        let mode = try FileManager.default.attributesOfItem(atPath: r.appending(path: "X.app/Contents/MacOS/X").path)[.posixPermissions] as? Int
        #expect(mode == 0o755)
    }

    @Test func damagedArchivesAreRefused() {
        var broken = entry("a", "hello"); broken[0] = 66
        #expect(throws: ChatError.self) { try extract([broken]) }
        #expect(throws: ChatError.self) { try extract([entry("a", "hello")], end: false) }
        #expect(throws: ChatError.self) { try extract([entry("a", size: "77777777777")]) }
        #expect(throws: ChatError.self) { try extract([Data([0x1F, 0x8B]) + Data(repeating: 7, count: 2000)]) }
    }

    @Test func freeNames() throws {
        let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        #expect(Workshop.freeName("a.txt", in: d).lastPathComponent == "a.txt")
        try Data().write(to: d.appending(path: "a.txt"))
        try FileManager.default.createSymbolicLink(atPath: d.appending(path: "a 2.txt").path, withDestinationPath: "/missing")
        #expect(Workshop.freeName("a.txt", in: d).lastPathComponent == "a 3.txt")
    }
}
