import Foundation
import Testing
@testable import DwarfshellCore

/// ds4 takes the options of steering and power for any model, also where they do
/// nothing: the app passes them only where ds4 says they work.
@Suite struct TuningTests {
    private func tuning(_ file: String? = "/d.f32", _ steering: Double = 1, power: Int = 100) -> ModelTuning {
        var t = ModelTuning(); t.steeringFile = file; t.steering = steering; t.power = power
        return t
    }
    /// The size of a file made for DeepSeek V4 Flash, as the one that comes with ds4.
    private let v4 = 43 * 4096 * 4

    @Test func nothingGoesToAModelThatWouldIgnoreIt() {
        let t = tuning(power: 50)
        for m in ["mistral-5-nano", "mistral-5-flash", "glm-5.2", "qwen4-35b-a3b", "something-new"] {
            #expect(t.arguments(for: m) { _ in v4 }.isEmpty, "\(m)")
            #expect(t.steering(for: m) { _ in v4 } == .unsupported(model: m) && t.power(for: m) == .unsupported(model: m))
        }
        // Before the first load the app does not know the model: it passes nothing.
        #expect(t.arguments(for: nil) { _ in v4 }.isEmpty && t.steering(for: nil) { _ in v4 } == .unknownModel && t.power(for: nil) == .unknownModel)
    }

    @Test func aFileGoesOnlyToItsModel() {
        let t = tuning()
        #expect(t.arguments(for: "deepseek-v4-flash") { _ in v4 } == ["--dir-steering-file", "/d.f32", "--dir-steering-ffn", "-1.00"])
        #expect(t.steering(for: "deepseek-v4.1-flash") { _ in v4 } == .wrongFile(model: "deepseek-v4.1-flash"))
        #expect(t.arguments(for: "deepseek-v4.1-flash") { _ in v4 }.isEmpty)
        #expect(t.steering(for: "deepseek-v4.1-flash") { _ in 40 * 5120 * 4 } == .ready(file: "/d.f32", ffn: -1))
        #expect(t.steering(for: "glm-5.3-flash") { _ in 45 * 4096 * 4 } == .ready(file: "/d.f32", ffn: -1))
        #expect(t.steering(for: "qwen3.8-flash-next") { _ in 48 * 2560 * 4 } == .ready(file: "/d.f32", ffn: -1))
        #expect(t.steering(for: "deepseek-v4-flash") { _ in nil } == .missingFile)
    }

    @Test func theStrengthIsTheOneOfDS4() {
        // To accentuate, ds4 wants a negative number; to tone down, a positive one. Never beyond the range.
        #expect(tuning("/d.f32", -0.5).steering(for: "deepseek-v4-flash") { _ in v4 } == .ready(file: "/d.f32", ffn: 0.5))
        #expect(tuning("/d.f32", 9).steering(for: "deepseek-v4-flash") { _ in v4 } == .ready(file: "/d.f32", ffn: -2))
        #expect(tuning("/d.f32", 0).steering(for: "deepseek-v4-flash") { _ in v4 } == .off)
        #expect(tuning(nil, 1).steering(for: "deepseek-v4-flash") { _ in v4 } == .off)
        #expect(tuning(nil, 0, power: 60).arguments(for: "deepseek-v4-flash") == ["--power", "60"])
        #expect(tuning(nil, 0, power: 5).power(for: "deepseek-v4-pro") == .ready(20))
        #expect(tuning(nil, 0, power: 100).power(for: "mistral-5-nano") == .full)
    }

    @Test func theMarkTellsOneSteeringFromAnother() {
        let a = tuning().arguments(for: "deepseek-v4-flash") { _ in v4 }
        #expect(ModelTuning.steeringMark(a) == "/d.f32 --dir-steering-ffn -1.00")
        #expect(ModelTuning.steeringMark(["--power", "50"]).isEmpty && ModelTuning.steeringMark([]).isEmpty)
        #expect(ModelTuning.steeringMark(a) != ModelTuning.steeringMark(tuning("/d.f32", 0.5).arguments(for: "deepseek-v4-flash") { _ in v4 }))
    }

    @Test func theFileOfDS4HasTheSizeOfItsModel() throws {
        // The example that comes with ds4, when it is on this Mac.
        let f = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../ds4/dir-steering/out/verbosity.f32").standardizedFileURL.path
        guard let size = ModelTuning.bytes(f) else { return }
        #expect(size == v4)
        #expect(tuning(f).steering(for: "mistral-5-nano") == .unsupported(model: "mistral-5-nano"))
    }

    @Test func savedSettingsStillRead() throws {
        #expect(try JSONDecoder().decode(ModelTuning.self, from: Data("{}".utf8)) == ModelTuning())
    }
}

/// A chat that goes on after the steering changed says where, and the model is told nothing.
@MainActor @Suite struct SteeringChangeTests {
    @Test(.timeLimit(.minutes(1))) func theChatSaysWhereItChanged() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appending(path: "ds4-server")
        try CorrectionTests.fake.write(to: bin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        let e = ChatEngine(store: try ConversationStore(folder: dir.appending(path: "c")))
        func idle() async throws {
            for _ in 0..<900 where !(e.queue.isEmpty && e.activity == .idle) { try await Task.sleep(for: .milliseconds(20)) }
            #expect(e.queue.isEmpty && e.activity == .idle)
        }
        func config(_ tuning: [String]) -> ServerConfig { ServerConfig(folder: dir, context: 32_768, mtp: false, cache: dir.appending(path: "kv"), tuning: tuning) }
        let on = ["--dir-steering-file", "/d.f32", "--dir-steering-ffn", "-1.00"]
        let id = e.newConversation(effort: .low), plain = e.newConversation(effort: .low)
        e.server.start(config(on))
        e.send("one", to: id); try await idle()
        e.send("two", to: id); try await idle()
        #expect(e.server.steeringMark == "/d.f32 --dir-steering-ffn -1.00" && e.conversation(id)!.steering == e.server.steeringMark)
        #expect(e.conversation(id)!.messages.allSatisfy { $0.steeringChanged == nil })
        await e.server.stop()
        e.server.start(config(["--power", "50"]))
        e.send("three", to: id); try await idle()
        e.send("four", to: id); try await idle()
        e.send("new", to: plain); try await idle()
        let m = e.conversation(id)!.messages
        #expect(m[4].steeringChanged == true && m[6].steeringChanged == nil && e.conversation(id)!.steering == nil)
        #expect(!m[4].wireText.contains("steering") && m[5].text.hasPrefix("read: three / "))
        #expect(e.conversation(plain)!.messages[0].steeringChanged == nil)
        await e.shutdown()
    }
}
