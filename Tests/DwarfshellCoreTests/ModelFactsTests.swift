import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct ModelFactsTests {
    /// The head of a model, as ds4 writes it.
    private struct Head {
        var d = Data(), values = 0, tensors = 0
        static func n(_ v: Int, _ bytes: Int) -> Data { withUnsafeBytes(of: UInt64(v).littleEndian) { Data($0.prefix(bytes)) } }
        static func t(_ s: String) -> Data { n(s.utf8.count, 8) + Data(s.utf8) }
        mutating func text(_ k: String, _ v: String) { d += Self.t(k) + Self.n(8, 4) + Self.t(v); values += 1 }
        mutating func number(_ k: String, _ v: Int) { d += Self.t(k) + Self.n(4, 4) + Self.n(v, 4); values += 1 }
        mutating func words(_ k: String, _ v: [String]) { d += Self.t(k) + Self.n(9, 4) + Self.n(8, 4) + Self.n(v.count, 8) + v.reduce(Data()) { $0 + Self.t($1) }; values += 1 }
        mutating func bytes(_ k: String, _ v: Int) { d += Self.t(k) + Self.n(9, 4) + Self.n(0, 4) + Self.n(v, 8) + Data(count: v); values += 1 }
        mutating func tensor(_ k: String, _ sides: [Int]) { d += Self.t(k) + Self.n(sides.count, 4) + sides.reduce(Data()) { $0 + Self.n($1, 8) } + Self.n(30, 4) + Self.n(0, 8); tensors += 1 }
        func file(body: Int = 0) -> Data { Data("GGUF".utf8) + Self.n(3, 4) + Self.n(tensors, 8) + Self.n(values, 8) + d + Data(count: body) }
    }
    private func read(_ d: Data) -> ModelFacts? { d.withUnsafeBytes { ModelFacts.read($0) } }
    private func head(_ family: String, _ guesses: Int?) -> Head {
        var h = Head()
        h.text("general.architecture", family); h.words("tokenizer.words", ["a", "", "ciao"]); h.bytes("tokenizer.map", 5)
        if let guesses { h.number("\(family).nextn_predict_layers", guesses) }
        return h
    }

    /// ds4 refuses to start with "--mtp" for the others.
    @Test func onlySomeModelsGuessAhead() {
        for f in ["mistral5", "qwen4exp", "glm5-next", "glm-dsa"] {
            #expect(read(head(f, 1).file())?.guessesAhead == true && read(head(f, 0).file())?.guessesAhead == false && read(head(f, nil).file())?.guessesAhead == false, "\(f)")
        }
        // Their files name the layer all the same.
        for f in ["deepseek4", "deepseek41", "new"] { #expect(read(head(f, 1).file())?.guessesAhead == false, "\(f)") }
    }

    @Test func theTablesThatStayOnTheDiskAreCounted() {
        var q = head("qwen4exp", 1)
        q.tensor("blk.0.weight", [3, 3]); q.tensor("per_layer_token_embd.weight", [10, 20])
        #expect(read(q.file(body: 1000)) == ModelFacts(guessesAhead: true, onDisk: 400))
        var d = head("deepseek41", 1)
        d.tensor("blk.1.engram_embd.weight", [264, 2]); d.tensor("blk.14.engram_embd.weight", [264, 3])
        #expect(read(d.file(body: 5000)) == ModelFacts(guessesAhead: false, onDisk: 1320))
        // The same name in another family is a part like any other.
        var m = head("mistral5", 1)
        m.tensor("per_layer_token_embd.weight", [10, 20])
        #expect(read(m.file(body: 1000))?.onDisk == 0)
        // The measures in the real files, for the two in the list.
        #expect(ModelVersion.qwen4.file.bytes - ModelVersion.qwen4.inMemory == 128 * 160_003_584 * 2)
        #expect(ModelVersion.deepseek41.file.bytes - ModelVersion.deepseek41.inMemory == 264 * (384_006_168 + 384_016_682))
    }

    @Test func aBrokenFileSaysNothingAndDoesNotStopTheApp() throws {
        var h = head("qwen4exp", 1)
        h.tensor("per_layer_token_embd.weight", [10, 20])
        let whole = h.file(body: 400)
        #expect(read(whole) != nil && read(h.file()) == nil, "A table larger than the file")
        for n in 0..<(whole.count - 400) { #expect(read(whole.prefix(n)) == nil, "cut at \(n)") }
        #expect(read(Data(repeating: 0xff, count: 200)) == nil)
        var huge = Data("GGUF".utf8); huge += Data(repeating: 0xff, count: 100)
        #expect(read(huge) == nil)
        var over = head("qwen4exp", 1)
        over.tensor("per_layer_token_embd.weight", [Int.max, Int.max])
        #expect(read(over.file()) == nil)
        #expect(ModelFacts.of(URL(filePath: "/nowhere/model.gguf")) == ModelFacts())
    }
}
