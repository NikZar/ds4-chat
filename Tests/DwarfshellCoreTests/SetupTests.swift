import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct SetupTests {
    @Test func followsTheInstallationStepByStep() throws {
        let files = FileManager.default
        let f = files.temporaryDirectory.appending(path: "setup \(UUID().uuidString)")
        try files.createDirectory(at: f, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: f) }
        let lima = f.appending(path: "limactl").path
        func now() -> SetupStatus { .read(folder: f, limactl: lima) }

        #expect(SetupStatus.read(folder: nil, limactl: lima).engine == .missing)
        #expect(now().engine == .missing && !now().hasLima && now().memory > 0)
        try Data("c".utf8).write(to: f.appending(path: "ds4_server.c"))
        #expect(now().engine == .source)
        try Data("x".utf8).write(to: f.appending(path: "ds4-server"))
        #expect(now().engine == .source, "Not a program yet")
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.appending(path: "ds4-server").path)
        #expect(now().engine == .ready && !now().canChat)

        // A link to a file that is not there is not a model.
        try files.createSymbolicLink(at: f.appending(path: "ds4flash.gguf"), withDestinationURL: f.appending(path: "model.gguf"))
        #expect(now().model == 0)
        try Data("model".utf8).write(to: f.appending(path: "model.gguf"))
        #expect(now().model == 5 && now().canChat)

        try Data("x".utf8).write(to: URL(filePath: lima))
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lima)
        #expect(now().hasLima)
    }

    @Test func suggestsAModelThatFits() {
        #expect([16, 48, 64, 96, 128, 256].map { ModelVersion.suggested(memory: $0 * SetupStatus.gib) } == [.small, .small, .balanced, .balanced, .best, .best])
    }

    @Test func pathsStayOneWord() {
        #expect(SetupStatus.quoted("/Users/me/ds4-stack") == "/Users/me/ds4-stack")
        #expect(SetupStatus.quoted("/Users/me/Local AI") == "'/Users/me/Local AI'")
        #expect(SetupStatus.quoted("/a'b; rm") == #"'/a'\''b; rm'"#)
    }
}
