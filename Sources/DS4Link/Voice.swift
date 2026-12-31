import AVFoundation
import Speech

/// Speech to text with Apple's own model, which runs on this device. The sound
/// is never saved, and never leaves it.
public enum Voice {
    public enum Model: Sendable { case unavailable, missing, ready }

    /// The language with its most common country: it_IT, en_US…
    public static func locale(of language: String) -> String {
        Locale.Language(identifier: Locale.Language(identifier: language).maximalIdentifier).region.map { "\(language)_\($0.identifier)" } ?? language
    }

    public static func model(for language: String) async -> Model {
        guard #available(macOS 26, iOS 26, *), let ear = await Ear(language) else { return .unavailable }
        if await AssetInventory.status(forModules: [ear.module]) == .installed { return .ready }
        // Until an app asks for it, a language that is here counts as missing.
        // Making the request downloads nothing.
        _ = try? await AssetInventory.assetInstallationRequest(supporting: [ear.module])
        return await AssetInventory.status(forModules: [ear.module]) == .installed ? .ready : .missing
    }

    /// The system downloads the language from Apple and keeps it for every app.
    public static func install(_ language: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard #available(macOS 26, iOS 26, *), let ear = await Ear(language) else { throw VoiceProblem.noLanguage }
        guard let r = try await AssetInventory.assetInstallationRequest(supporting: [ear.module]) else { return }
        let watch = r.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
        defer { watch.invalidate() }
        try await r.downloadAndInstall()
    }
}

/// In words made for the user. Both apps have them in their own languages.
public enum VoiceProblem: LocalizedError {
    case noLanguage, notReady, noMicrophone, microphone(any Error)

    public var errorDescription: String? {
        switch self {
        case .noLanguage: String(localized: "This language is not available")
        case .notReady: String(localized: "The speech model is not ready")
        case .noMicrophone: String(localized: "No microphone found")
        case .microphone(let e): String(localized: "The microphone does not start: \(e.localizedDescription)")
        }
    }
}

/// The model that listens: the newer one, or on a device that cannot run it the
/// one of the keyboard's dictation.
@available(macOS 26, iOS 26, *)
private enum Ear: Sendable {
    case newer(SpeechTranscriber), older(DictationTranscriber)

    init?(_ language: String) async {
        let wanted = Locale(identifier: language)
        if SpeechTranscriber.isAvailable {
            guard let l = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) else { return nil }
            self = .newer(SpeechTranscriber(locale: l, preset: .progressiveTranscription))
        } else {
            guard let l = await DictationTranscriber.supportedLocale(equivalentTo: wanted) else { return nil }
            self = .older(DictationTranscriber(locale: l, contentHints: [], transcriptionOptions: [.punctuation],
                                                reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []))
        }
    }

    var module: any SpeechModule {
        switch self { case .newer(let t): t; case .older(let t): t }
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

/// Puts what is heard in the message, after what was already there.
public struct Dictated: Sendable {
    private var before: String
    private var written: String
    /// How much of what was heard is already in the message, or was taken out of it by the user.
    private var skipped = 0
    private var shown = 0
    public init(after draft: String) { before = draft; written = draft }

    /// The new message, given the one on screen.
    public mutating func text(_ h: Heard, draft: String) -> String {
        // The user has typed meanwhile: go on from there.
        if draft != written { before = draft; skipped = shown }
        shown = h.text.count
        var rest = Heard()
        rest.settled = String(h.text.dropFirst(skipped))
        written = rest.added(to: before)
        return written
    }
}

/// One dictation. Sound goes in from any thread, text comes out.
@available(macOS 26, iOS 26, *)
public final class VoiceSession: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let ear: Ear
    private let format: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()
    private var converter: AVAudioConverter?

    public init(language: String) async throws {
        guard let ear = await Ear(language) else { throw VoiceProblem.noLanguage }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [ear.module]) else { throw VoiceProblem.notReady }
        self.ear = ear
        format = f
        analyzer = SpeechAnalyzer(modules: [ear.module])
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
        switch ear {
        case .newer(let t): for try await r in t.results { h.take(String(r.text.characters), final: r.isFinal); await changed(h) }
        case .older(let t): for try await r in t.results { h.take(String(r.text.characters), final: r.isFinal); await changed(h) }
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
    private let lock = NSLock()
    /// Nil when nobody listens.
    private var heard: (@Sendable (AVAudioPCMBuffer) -> Void)?
    public init() {}

    /// `level` goes from 0 to 1. On the iPhone it can take a moment: not on the main thread.
    public func start(_ sound: @escaping @Sendable (AVAudioPCMBuffer) -> Void, level: @escaping @Sendable (Double) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        heard = { sound($0); level(Self.level($0)) }
        do {
            #if os(iOS)
            // What was playing stops, and goes on after "close".
            try AVAudioSession.sharedInstance().setCategory(.record)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            try open()
        } catch { close(); throw error as? VoiceProblem ?? .microphone(error) }
    }

    public func stop() {
        lock.lock(); defer { lock.unlock() }
        close()
    }

    #if os(iOS)
    /// Another microphone has come or gone, and the engine has stopped by itself. False when it cannot go on.
    public func goOn() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard heard != nil else { return false }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        return (try? open()) != nil
    }
    #endif

    private func open() throws {
        guard let heard else { return }
        let node = engine.inputNode, f = node.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else { throw VoiceProblem.noMicrophone }
        node.installTap(onBus: 0, bufferSize: 4096, format: f) { b, _ in heard(b) }
        engine.prepare()
        try engine.start()
    }

    private func close() {
        guard heard != nil else { return }
        heard = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    static func level(_ b: AVAudioPCMBuffer) -> Double {
        guard let d = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        var sum = 0.0
        for i in 0..<Int(b.frameLength) { sum += Double(d[i] * d[i]) }
        let db = 10 * log10(max(sum / Double(b.frameLength), 1e-9))
        return min(max((db + 55) / 45, 0), 1)
    }
}
