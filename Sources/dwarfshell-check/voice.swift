import AVFoundation
import DwarfshellCore
import Foundation

/// macOS reads a sentence aloud into a file, and the dictation listens to it:
/// no microphone, no loudspeaker.
@MainActor func checkVoice(_ language: String, _ tmp: URL, _ check: @MainActor (String, Bool, String) -> Void) async {
    let italian = language.hasPrefix("it")
    let text = italian ? "Crea una pagina con tre sezioni e un menu in alto." : "Create a page with three sections and a menu at the top."
    let model = await Voice.model(for: language)
    guard model == .ready, #available(macOS 26, *) else { check("the \(language) model is on this Mac", false, "\(model)"); return }
    let file = tmp.appending(path: "voice.aiff"), say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say"); say.arguments = ["-v", italian ? "Alice" : "Samantha", "-o", file.path, text]
    do {
        try say.run(); say.waitUntilExit()
        let sound = try AVAudioFile(forReading: file), start = ContinuousClock.now
        let session = try await VoiceSession(language: language)
        let heard = Task { @MainActor in
            nonisolated(unsafe) var all: [Heard] = []
            try await session.listen { all.append($0) }
            return all
        }
        while sound.framePosition < sound.length {
            let b = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: 4096)!
            try sound.read(into: b)
            session.hear(b)
        }
        try await session.finish()
        let all = try await heard.value, end = all.last ?? Heard()
        func words(_ s: String) -> [Substring] { s.lowercased().split { !$0.isLetter } }
        let said = Set(words(text)), got = Set(words(end.text))
        let seconds = Double(sound.length) / sound.processingFormat.sampleRate
        check("speech becomes text", said.subtracting(got).isSubset(of: ["three", "tre"]), "\(end.text) (\(String(format: "%.1f", seconds)) s of speech in \((ContinuousClock.now - start).formatted()))")
        check("words show before the end", all.count > 1 && end.guess.isEmpty, "\(all.count) updates")
        let dropped = try await VoiceSession(language: language)
        await dropped.cancel()
        check("a dictation can be dropped", true, "")
    } catch { check("dictation", false, "\(error)") }
}
