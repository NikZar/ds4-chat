import Foundation
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

@Suite struct FileTreeTests {
    private func place() throws -> String {
        let u = FileManager.default.temporaryDirectory.appending(path: "tree \(UUID().uuidString)")
        for d in ["p/b/deep", "p/.hidden", "out"] { try FileManager.default.createDirectory(at: u.appending(path: d), withIntermediateDirectories: true) }
        for f in ["p/a.txt", "p/.DS_Store", "p/b/è.txt", "p/b/deep/z", "out/secret"] { try Data("123".utf8).write(to: u.appending(path: f)) }
        try FileManager.default.createSymbolicLink(at: u.appending(path: "p/link"), withDestinationURL: u.appending(path: "out"))
        return RealPath.of(u.appending(path: "p"))!
    }

    @Test func listsOneFolderAtATime() throws {
        let p = try place(), t = LightFiles.list(p, [Data(), Data("b".utf8), Data("link".utf8), Data("../out".utf8), Data("gone".utf8)])
        #expect(t[Data()]!.map(\.name) == [".hidden", "b", "a.txt", "link"] && t[Data()]!.map(\.isFolder) == [true, true, false, false] && t[Data()]![2].size == 3)
        #expect(t[Data("b".utf8)]!.map(\.name) == ["deep", "è.txt"] && t[Data("b".utf8)]!.map { String(decoding: $0.id, as: UTF8.self).precomposedStringWithCanonicalMapping } == ["b/deep", "b/è.txt"])
        // Neither through a link nor up.
        #expect(t.count == 2)
        #expect(t[Data("b".utf8)]![0].isInside(Data("b".utf8)) && !ProjectItem(id: Data("bc".utf8), isFolder: false, size: 0).isInside(Data("b".utf8)))
    }

    @MainActor @Test(.timeLimit(.minutes(1))) func opensAndCloses() async throws {
        let p = try place(), w = FilesWork(Workshop(scripts: URL(filePath: "/")), "p") { p }
        func until(_ f: () -> Bool, _ l: Int = #line) async throws { for _ in 0..<300 where !f() { try await Task.sleep(for: .milliseconds(10)) }; #expect(f(), "line \(l)") }
        func names() -> [String] { w.rows.map { String(repeating: " ", count: $0.depth) + $0.item.name.precomposedStringWithCanonicalMapping } }
        w.refresh(); try await until { !w.isBusy }
        w.toggle(w.rows[1].item); try await until { w.rows.count == 6 }
        w.toggle(w.rows[2].item); try await until { w.rows.count == 7 }
        #expect(names() == [".hidden", "b", " deep", "  z", " è.txt", "a.txt", "link"])
        // A folder that has gone closes, and what is chosen in a closed one is chosen no more.
        w.selection = [w.rows[3].id, w.rows[5].id]
        w.toggle(w.rows[1].item)
        #expect(names() == [".hidden", "b", "a.txt", "link"] && w.selection == [w.rows[2].id])
        w.toggle(w.rows[1].item)
        #expect(names().contains("  z"))
        try FileManager.default.removeItem(atPath: p + "/b")
        try Data().write(to: URL(filePath: p + "/new"))
        try await until { !w.isBusy }
        w.refresh(); try await until { !w.isBusy }
        #expect(names() == [".hidden", "a.txt", "link", "new"] && w.expanded.isEmpty)
    }
}
