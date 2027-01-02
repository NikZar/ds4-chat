import Foundation
import Testing
@testable import DwarfshellCore

/// The key that keeps the model for this app, against a stand-in ds4-server that asks for it as the real one does,
/// and against one that has no such option, as every ds4 had until the option was proposed.
@MainActor @Suite(.serialized) struct ServerKeyTests {
    /// With `--api-key-file` it answers only who carries the key of the file, and 401 to the others.
    static let fake = #"""
        #!/usr/bin/python3
        import http.server, sys
        key = None
        if "--api-key-file" in sys.argv: key = open(sys.argv[sys.argv.index("--api-key-file") + 1]).readline().strip()
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                if key and self.headers.get("x-api-key") != key:
                    self.send_response(401); self.end_headers(); return
                self.send_response(200); self.end_headers(); self.wfile.write(b'{"data":[{"id":"stand-in","context_length":4096}]}')
        port = int(sys.argv[sys.argv.index("--port") + 1])
        s = http.server.ThreadingHTTPServer(("127.0.0.1", port), H); s.daemon_threads = True
        print("x: listening on http://127.0.0.1", file=sys.stderr, flush=True)
        s.serve_forever()
        """#

    private func until(_ f: () -> Bool, _ line: Int = #line) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f(), "line \(line)")
    }

    private func config(_ program: String) throws -> ServerConfig {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bin = dir.appending(path: "ds4-server")
        try Data(program.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        return ServerConfig(folder: dir, context: 4096, mtp: false, cache: dir.appending(path: "kv"))
    }

    private func isReady(_ s: ServerController) -> Bool { if case .ready = s.state { true } else { false } }

    @Test(.timeLimit(.minutes(1))) func aServerWithTheOptionServesThisAppOnly() async throws {
        let s = ServerController(), c = try config(Self.fake)
        s.start(c)
        try await until { isReady(s) }
        #expect(s.isKeyed && s.client?.hasKey == true)
        let first = try #require(s.key)
        // The file is gone as soon as the server listens, and the key is in no line of the log.
        #expect(!FileManager.default.fileExists(atPath: first.file.path))
        #expect(!s.log.contains { $0.contains(first.text) })
        #expect(await s.client?.refusesOthers() == true)
        #expect(try await s.client?.model().name == "stand-in")

        await s.stop()
        #expect(!s.isKeyed && s.key == nil)
        // A new key at each start.
        s.start(c)
        try await until { isReady(s) }
        #expect(s.isKeyed && s.key?.text != first.text)
        await s.stop()
    }

    /// The option is a proposal: a ds4 that reads the key in one header only must work, whichever it is.
    @Test(.timeLimit(.minutes(1))) func theKeyGoesInBothHeaders() async throws {
        let bearer = Self.fake.replacingOccurrences(of: #"self.headers.get("x-api-key") != key"#, with: #"self.headers.get("Authorization") != "Bearer " + key"#)
        #expect(bearer != Self.fake)
        let s = ServerController()
        s.start(try config(bearer))
        try await until { isReady(s) }
        #expect(s.isKeyed)
        await s.stop()
    }

    /// A server that does not take the key it was given is an error with its reason, not a model that never answers.
    @Test(.timeLimit(.minutes(1))) func aRefusedKeyIsSaid() async throws {
        let s = ServerController()
        s.start(try config(Self.fake.replacingOccurrences(of: "readline().strip()", with: #"readline().strip() + "x""#)))
        try await until { if case .failed = s.state { true } else { false } }
        #expect(s.state == .failed("ds4-server refused the key it was started with"))
        await s.stop()
    }

    @Test(.timeLimit(.minutes(1))) func aServerWithoutTheOptionStartsAsBefore() async throws {
        let s = ServerController()
        s.start(try config(Self.fake.replacingOccurrences(of: ServerKey.option, with: "--another-option")))
        try await until { isReady(s) }
        #expect(!s.isKeyed && s.key == nil && s.client?.hasKey == false)
        #expect(await s.client?.refusesOthers() == false)
        #expect(try await s.client?.model().name == "stand-in")
        await s.stop()
    }

    @Test func theKeyIsRandomAndForThisUserOnly() throws {
        let a = try ServerKey.make(), b = try ServerKey.make()
        defer { for k in [a, b] { try? FileManager.default.removeItem(at: k.file) } }
        #expect(a.text != b.text && a.text.count == 64 && a.text.allSatisfy(\.isHexDigit))
        #expect(try String(contentsOf: a.file, encoding: .utf8) == a.text)
        #expect(try FileManager.default.attributesOfItem(atPath: a.file.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func theOptionIsReadFromTheProgramAndIsNeverAnArgumentWithoutIt() throws {
        let c = try config(Self.fake), bin = c.folder.appending(path: "ds4-server")
        #expect(ServerKey.isKnown(to: bin))
        try Data("#!/bin/sh\nexec sleep 1\n".utf8).write(to: bin)
        #expect(!ServerKey.isKnown(to: bin) && !ServerKey.isKnown(to: c.folder.appending(path: "missing")))
        let file = URL(filePath: "/tmp/key")
        #expect(Array(ServerController.arguments(c, port: 1, keyFile: file).prefix(2)) == ["--api-key-file", "/tmp/key"])
        #expect(!ServerController.arguments(c, port: 1).contains("--api-key-file"))
    }
}
