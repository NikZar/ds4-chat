import AVFoundation
import Speech

/// Speech to text with macOS's own model, which runs on this Mac. The sound is
/// never saved, and never leaves it.
public enum Voice {
    public enum Model: Sendable { case unavailable, missing, ready }

    public static func model(for language: String) async -> Model {
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable,
              let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { return .unavailable }
        let t = SpeechTranscriber(locale: l, preset: .progressiveTranscription)
        if await AssetInventory.status(forModules: [t]) == .installed { return .ready }
        // Until an app asks for it, a language that is here counts as missing.
        // Making the request downloads nothing.
        _ = try? await AssetInventory.assetInstallationRequest(supporting: [t])
        return await AssetInventory.status(forModules: [t]) == .installed ? .ready : .missing
    }

    /// macOS downloads the language from Apple and keeps it for every app.
    public static func install(_ language: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard #available(macOS 26, *), let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else {
            throw ChatError("Questa lingua non è disponibile")
        }
        guard let r = try await AssetInventory.assetInstallationRequest(supporting: [SpeechTranscriber(locale: l, preset: .progressiveTranscription)]) else { return }
        let watch = r.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
        defer { watch.invalidate() }
        try await r.downloadAndInstall()
    }
}

/// What has been heard. The end of it may still change.
public struct Heard: Sendable, Equatable {
    public var settled = ""
    public var guess = ""
    public var text: String { settled + guess }
    public init() {}

    mutating func take(_ text: String, final: Bool) {
        if final { settled += text; guess = "" } else { guess = text }
    }

    /// After what was already written, with one space in between.
    public func added(to draft: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return draft }
        return draft.isEmpty || draft.last!.isWhitespace ? draft + t : draft + " " + t
    }
}

/// One dictation. Sound goes in from any thread, text comes out.
@available(macOS 26, *)
public final class VoiceSession: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()
    private var converter: AVAudioConverter?

    public init(language: String) async throws {
        guard let l = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else { throw ChatError("Questa lingua non è disponibile") }
        transcriber = SpeechTranscriber(locale: l, preset: .progressiveTranscription)
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw ChatError("Il modello vocale non è pronto") }
        format = f
        analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        self.input = input
        try await analyzer.start(inputSequence: stream)
        // When speech starts at once, the model drops the first word.
        let size = AVAudioFrameCount(format.sampleRate * 0.6)
        if let quiet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) {
            quiet.frameLength = size
            for b in UnsafeMutableAudioBufferListPointer(quiet.mutableAudioBufferList) { memset(b.mData, 0, Int(b.mDataByteSize)) }
            input.yield(AnalyzerInput(buffer: quiet))
        }
    }

    /// Ends after `finish`.
    public func listen(_ changed: @Sendable (Heard) async -> Void) async throws {
        var h = Heard()
        for try await r in transcriber.results {
            h.take(String(r.text.characters), final: r.isFinal)
            await changed(h)
        }
    }

    public func hear(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        let size = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 32
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else { return }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            status.pointee = next == nil ? .noDataNow : .haveData
            defer { next = nil }
            return next
        }
        if error == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
    }

    /// The last words are settled, then `listen` returns.
    public func finish() async throws {
        input.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
    }

    public func cancel() async {
        input.finish()
        await analyzer.cancelAndFinishNow()
    }
}

public final class Microphone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    public init() {}

    /// `level` goes from 0 to 1.
    public func start(_ sound: @escaping @Sendable (AVAudioPCMBuffer) -> Void, level: @escaping @Sendable (Double) -> Void) throws {
        let node = engine.inputNode, f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw ChatError("Non trovo un microfono") }
        node.installTap(onBus: 0, bufferSize: 4096, format: f) { b, _ in
            sound(b)
            level(Self.level(b))
        }
        engine.prepare()
        do { try engine.start() } catch { stop(); throw ChatError("Il microfono non si avvia: \(error.localizedDescription)") }
    }

    public func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    static func level(_ b: AVAudioPCMBuffer) -> Double {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        var sum = 0.0
        for i in 0..<Int(b.frameLength) { sum += Double(d[i] * d[i]) }
        let db = 10 * log10(max(sum / Double(b.frameLength), 1e-9))
        return min(max((db + 55) / 45, 0), 1)
    }
}
