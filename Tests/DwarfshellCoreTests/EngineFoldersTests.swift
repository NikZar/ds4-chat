import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct EngineFoldersTests {
    private let root = URL(filePath: RealPath.of(FileManager.default.temporaryDirectory)!).appending(path: "engine folders \(UUID().uuidString)")
    private var support: URL { root.appending(path: "support") }

    private func ds4(_ path: String, model: Bool = false) throws -> URL {
        let f = root.appending(path: path)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: f.appending(path: "ds4-server"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.appending(path: "ds4-server").path)
        if model { try Data(count: 64).write(to: f.appending(path: "ds4flash.gguf")) }
        return f
    }

    private func app(_ path: String) throws -> URL {
        let u = root.appending(path: path)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func withoutAnIncludedEngineTheOneNextToTheAppIsFound() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try app("work/dwarfshell/build/Dwarfshell.app"), near = try ds4("work/ds4")
        try FileManager.default.createDirectory(at: root.appending(path: "work/dwarfshell/Sources/DwarfshellMac"), withIntermediateDirectories: true)
        let stack = EngineFolders.stack(of: app)
        #expect(stack.path == root.appending(path: "work").path)
        let f = EngineFolders(app: app, included: nil, stack: stack, support: support)
        #expect(f.find() == near.path)
        #expect(!f.usesIncluded("") && f.engine("") == nil && f.engine(near.path) == near)
        // Nothing chosen: the model will be where the first steps put ds4.
        #expect(f.model("").path == near.path && f.model("/elsewhere").path == "/elsewhere" && !f.lacksModel(""))
    }

    @Test func theIncludedEngineKeepsItsModelOutsideTheApp() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try app("Applications/Dwarfshell.app"), inside = try ds4("Applications/Dwarfshell.app/Contents/Resources/ds4")
        #expect(EngineFolders.included(in: app.appending(path: "Contents/Resources")) == inside && EngineFolders.included(in: app) == nil)
        let f = EngineFolders(app: app, included: inside, stack: root.appending(path: "stack"), support: support)
        // Another ds4 without a model adds nothing to the one inside the app.
        let other = try ds4("Applications/ds4")
        #expect(f.find() == nil)
        #expect(f.usesIncluded("") && f.engine("") == inside && f.model("") == support.appending(path: "Model") && f.lacksModel(""))
        // The user's own folder wins as long as ds4 is there.
        #expect(!f.usesIncluded(other.path) && f.engine(other.path) == other && f.model(other.path) == other && !f.lacksModel(other.path))
        #expect(f.usesIncluded("/gone") && f.model("/gone") == support.appending(path: "Model"))
        try FileManager.default.createDirectory(at: support.appending(path: "Model"), withIntermediateDirectories: true)
        try Data(count: 64).write(to: support.appending(path: "Model/ds4flash.gguf"))
        #expect(!f.lacksModel(""))
        // With a model, the one where the first steps put it is worth finding.
        let withModel = try ds4("stack/ds4", model: true)
        #expect(f.find() == withModel.path)
    }
}
