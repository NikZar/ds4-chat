import Foundation
import Testing
@testable import DwarfshellCore

@Suite @MainActor struct ModelLibraryTests {
    private let files = FileManager.default
    private func file(_ name: String) -> ModelFile { ModelFile(name: name, bytes: 4, sha256: "", url: URL(string: "https://example.test/\(name)")!) }
    private func folder(_ names: String...) throws -> URL {
        let d = files.temporaryDirectory.appending(path: "models \(UUID().uuidString)")
        try files.createDirectory(at: d.appending(path: "gguf"), withIntermediateDirectories: true)
        for n in names { try Data(n.utf8.prefix(4)).write(to: d.appending(path: "gguf/\(n)")) }
        return d
    }

    @Test func oneModelIsInUseAndTheOthersWait() throws {
        let d = try folder("aaaa", "bbbb"), a = file("aaaa"), b = file("bbbb"), l = ModelLibrary(folder: d, isOwn: true)
        defer { try? files.removeItem(at: d) }
        #expect(l.current == nil && !l.isCurrent(a) && l.isInstalled(a) && !l.isInstalled(file("cccc")))
        try l.use(a)
        #expect(l.isCurrent(a) && !l.isCurrent(b))
        try l.use(b)
        #expect(l.isCurrent(b) && !l.isCurrent(a) && l.isInstalled(a))
        #expect(throws: Problem.self) { try l.use(file("cccc")) }
        #expect(l.isCurrent(b))
        #expect(try files.contentsOfDirectory(atPath: d.path).sorted() == ["ds4flash.gguf", "gguf"])
    }

    @Test func deletesOnlyItsOwnAndNeverTheOneInUse() throws {
        let d = try folder("aaaa", "bbbb", "bbbb.dwarfshell-part"), a = file("aaaa"), b = file("bbbb")
        defer { try? files.removeItem(at: d) }
        let own = ModelLibrary(folder: d, isOwn: true), theirs = ModelLibrary(folder: d, isOwn: false)
        try own.use(a)
        #expect(throws: Problem.self) { try own.delete(a) }
        #expect(throws: Problem.self) { try theirs.delete(b) }
        #expect(own.isInstalled(a) && own.isInstalled(b))
        try own.delete(b)
        #expect(try files.contentsOfDirectory(atPath: d.appending(path: "gguf").path) == ["aaaa"])
    }

    /// Who keeps the model itself under the name of the link must not lose it.
    @Test func aModelInThePlaceOfTheLinkIsNeverReplaced() throws {
        let d = try folder("aaaa"), l = ModelLibrary(folder: d, isOwn: false)
        defer { try? files.removeItem(at: d) }
        try Data("mine".utf8).write(to: d.appending(path: "ds4flash.gguf"))
        #expect(throws: Problem.self) { try l.use(file("aaaa")) }
        #expect(try String(contentsOf: d.appending(path: "ds4flash.gguf"), encoding: .utf8) == "mine")
    }

    @Test func readsTheDiskOnlyWhenTheModelDoesNotFit() {
        let gib = SetupStatus.gib
        func on(_ v: ModelVersion, _ memory: Int, _ d: DiskReading = .automatic) -> Bool { d.isOn(bytes: v.inMemory, memory: memory * gib) }
        // What the app suggests for a Mac stays in memory.
        for m in [48, 64, 96, 128, 256] { #expect(!on(.suggested(memory: m * gib), m), "\(m)") }
        #expect(on(.small, 32) && on(.balanced, 48) && on(.best, 48) && on(.best, 64))
        // The tables that stay on the disk do not count.
        #expect(!on(.qwen4, 48) && on(.qwen4, 24) && !on(.deepseek4, 96) && !on(.glm, 128) && on(.mistralFlash, 128) && on(.deepseek41, 128) && !on(.deepseek41, 256))
        #expect(on(.small, 128, .always) && !on(.best, 32, .never) && !DiskReading.automatic.isOn(bytes: 1, memory: 0))
    }

    /// A stand-in that writes down how it was started.
    @Test func ds4IsToldToReadTheDiskAndTheChatSaysWhenTheModelChanged() async throws {
        let d = try folder("aaaa", "bbbb"), bin = d.appending(path: "ds4-server")
        defer { try? files.removeItem(at: d) }
        try CorrectionTests.fake.write(to: bin, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: d.appending(path: "c")))
        func config(_ name: String, disk: Bool = false) -> ServerConfig {
            ServerConfig(folder: d, context: 32_768, mtp: false, cache: d.appending(path: "kv"), weights: d.appending(path: "gguf/\(name)").path, readsDisk: disk)
        }
        func ask(_ t: String, _ id: UUID) async throws {
            e.send(t, to: id)
            for _ in 0..<900 where !(e.queue.isEmpty && e.activity == .idle) { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(config("aaaa") != config("bbbb") && config("aaaa") != config("aaaa", disk: true))
        #expect(!ServerController.arguments(config("aaaa"), port: 1).contains("--ssd-streaming"))
        #expect(ServerController.arguments(config("aaaa", disk: true), port: 1).contains("--ssd-streaming"))
        let id = e.newConversation(effort: .low)
        e.server.start(config("aaaa"))
        try await ask("one", id); try await ask("two", id)
        #expect(e.conversation(id)!.weights == "aaaa" && e.conversation(id)!.messages.allSatisfy { $0.modelChanged == nil })
        await e.server.stop()
        e.server.start(config("bbbb"))
        try await ask("three", id); try await ask("four", id)
        let m = e.conversation(id)!.messages
        #expect(m[4].modelChanged == true && m[6].modelChanged == nil && e.conversation(id)!.weights == "bbbb")
        await e.server.stop()
    }
}
