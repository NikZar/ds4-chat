import Foundation
import Testing
@testable import DwarfshellCore

/// What the page of the model leaves waiting for a restart, and the way back from it.
@MainActor @Suite(.serialized) struct ModelLifeTests {
    private let root = URL(filePath: RealPath.of(FileManager.default.temporaryDirectory)!).appending(path: "model life \(UUID().uuidString)")
    private let kept = TestDefaults()

    private func until(_ f: () -> Bool, _ line: Int = #line) async throws {
        for _ in 0..<900 where !f() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(f(), "line \(line)")
    }

    @Test(.timeLimit(.minutes(1))) func theChoicesThatWaitCanGoBack() async throws {
        defer { kept.forget(); try? FileManager.default.removeItem(at: root) }
        let ds4 = root.appending(path: "ds4"), bin = ds4.appending(path: "ds4-server")
        try FileManager.default.createDirectory(at: ds4, withIntermediateDirectories: true)
        try Data(ServerKeyTests.fake.utf8).write(to: bin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        try Data(count: 64).write(to: ds4.appending(path: "ds4flash.gguf"))

        let p = Preferences(defaults: kept.defaults, folder: ds4.path), engine = ChatEngine(store: try ConversationStore(folder: root.appending(path: "c")))
        let life = ModelLife(engine: engine, preferences: p, folders: EngineFolders(app: root, included: nil, stack: root, support: root), cache: root.appending(path: "kv"))
        #expect(!life.needsApply && !life.canUndo)
        life.start()
        try await until { if case .ready = engine.server.state { true } else { false } }
        #expect(!life.needsApply && !life.canUndo)

        p.context = 65_536; p.diskReading = .always; p.tuning.power = 60
        #expect(life.needsApply && life.canUndo)
        // Asked to start while it runs, the model goes on as it is: the way back must not move.
        life.start()
        #expect(life.needsApply && life.canUndo)
        try life.undo()
        #expect(!life.needsApply && !life.canUndo)
        #expect(p.context == 32_768 && p.diskReading == .automatic && p.tuning == ModelTuning())

        // What holds at once is not touched, and does not wait.
        p.unloadAfter = 30
        #expect(!life.needsApply)

        // Once the model has restarted, that is where the way back leads.
        p.context = 8192
        life.apply()
        try await until { if case .ready = engine.server.state { engine.server.config?.context == 8192 } else { false } }
        p.context = 16_384
        try life.undo()
        #expect(p.context == 8192 && p.unloadAfter == 30 && !life.needsApply)
        await engine.server.stop()
    }
}
