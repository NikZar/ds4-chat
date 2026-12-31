import AVFoundation
import DS4Link
import SwiftUI

/// Writes what the user says in the message, on this iPhone: only the text goes
/// to the Mac, when the user sends it.
@MainActor @Observable
final class Dictation {
    enum State: Equatable { case idle, starting, downloading(Double), listening, finishing }
    static let languageKey = "voiceLanguage"
    /// Those of the app, each with its most common country: it_IT, en_US…
    static let languages = Set(Bundle.main.localizations).subtracting(["Base"]).map { l in
        let own = Locale(identifier: l)
        return (Voice.locale(of: l), own.localizedString(forLanguageCode: l)?.capitalized(with: own) ?? l)
    }.sorted { $0.1 < $1.1 }
    static let ownLanguage = Voice.locale(of: Bundle.main.preferredLocalizations.first ?? "en")
    /// iOS has the model from version 26.
    static var isOffered: Bool { if #available(iOS 26, *) { true } else { false } }

    private(set) var state = State.idle { didSet { UIApplication.shared.isIdleTimerDisabled = state == .listening } }
    /// How loud each moment was, the latest at the end.
    private(set) var levels: [Double] = []
    var isOpen: Bool { state == .listening || state == .finishing }
    /// Asks before downloading the language.
    var asksForModel = false
    var problem: String?
    /// The user said no to the microphone: only Settings can change it.
    private(set) var isDenied = false

    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var finish: (@Sendable () async -> Void)?
    @ObservationIgnored private var abandon: (@Sendable () async -> Void)?
    /// Changes with every dictation: what an old one still says is ignored.
    @ObservationIgnored private var turn = 0
    /// The microphones that are closing. The next one waits, or they would close it too.
    @ObservationIgnored private static var closing: Task<Void, Never>?

    private var language: String { UserDefaults.standard.string(forKey: Self.languageKey) ?? Self.ownLanguage }

    func toggle(_ text: Binding<String>) {
        switch state {
        case .idle: clear(); Task { await start(text) }
        case .listening: stop()
        case .starting: cancel()
        case .downloading, .finishing: break
        }
    }

    func download(_ text: Binding<String>) {
        guard state == .idle else { return }
        state = .downloading(0)
        turn += 1
        let mine = turn
        Task {
            do {
                try await Voice.install(language) { p in Task { @MainActor in if mine == self.turn, case .downloading = self.state { self.state = .downloading(p) } } }
                guard mine == turn else { return }
                state = .idle
                await start(text)
            } catch { if mine == turn { state = .idle; problem = String(localized: "The language was not downloaded: \(error.localizedDescription)") } }
        }
    }

    private func start(_ text: Binding<String>) async {
        turn += 1
        let mine = turn
        state = .starting
        let model = await Voice.model(for: language)
        guard mine == turn else { return }
        switch model {
        case .unavailable: state = .idle; problem = VoiceProblem.noLanguage.localizedDescription; return
        case .missing: state = .idle; asksForModel = true; return
        case .ready: break
        }
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard mine == turn, #available(iOS 26, *) else { return }
        guard allowed else { state = .idle; isDenied = true; problem = String(localized: "Dwarfshell cannot use the microphone."); return }
        do {
            let session = try await VoiceSession(language: language), mic = Microphone()
            await Self.closing?.value
            guard mine == turn else { await session.cancel(); return }
            let watch = watch(mic)
            defer { watch.forEach { $0.cancel() } }
            let level: @Sendable (Double) -> Void = { l in Task { @MainActor in if mine == self.turn { self.heard(l) } } }
            do { try await Task.detached { try mic.start({ session.hear($0) }, level: level) }.value } catch { await session.cancel(); throw error }
            // Stopped, or left, while the microphone was opening.
            guard mine == turn else { Self.close(mic); await session.cancel(); return }
            microphone = mic
            finish = { try? await session.finish() }
            abandon = { await session.cancel() }
            state = .listening
            var dictated = Dictated(after: text.wrappedValue)
            do {
                try await session.listen { h in
                    await MainActor.run {
                        guard mine == self.turn else { return }
                        text.wrappedValue = dictated.text(h, draft: text.wrappedValue)
                    }
                }
            } catch { if mine == turn { problem = String(localized: "Dictation stopped: \(error.localizedDescription)") } }
            if mine == turn { close() }
        } catch { if mine == turn { close(); problem = error.localizedDescription } }
    }

    /// A call ends the dictation, keeping what was heard. Headphones that come or go do not.
    private func watch(_ mic: Microphone) -> [Task<Void, Never>] {
        let all = NotificationCenter.default
        return [
            Task { [weak self] in
                let began = all.notifications(named: AVAudioSession.interruptionNotification).map {
                    $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
                }
                for await b in began where b { self?.stop() }
            },
            Task { [weak self] in
                for await _ in all.notifications(named: AVAudioSession.mediaServicesWereResetNotification).map({ _ in }) { self?.stop() }
            },
            Task { [weak self] in
                for await _ in all.notifications(named: .AVAudioEngineConfigurationChange).map({ _ in }) {
                    if await !Task.detached(operation: { mic.goOn() }).value { self?.stop() }
                }
            },
        ]
    }

    private func heard(_ level: Double) {
        guard state == .listening else { return }
        levels = levels.suffix(VoiceWave.most - 1) + [level]
    }

    /// The last words still arrive.
    func stop() {
        guard state == .listening else { return }
        state = .finishing
        closeMicrophone()
        let f = finish
        Task { await f?() }
    }

    /// Another app is in front, or the chat is closed: the microphone does not open there.
    func leave(closing: Bool) {
        if state == .listening, !closing { stop() } else if closing || state != .finishing { cancel(download: true) }
    }

    /// Whatever is still on its way is dropped: the message has gone.
    func cancel(download: Bool = false) {
        clear()
        guard state != .idle else { return }
        if case .downloading = state, !download { return }
        turn += 1
        let a = abandon
        close()
        Task { await a?() }
    }

    private func clear() { problem = nil; isDenied = false }

    private func close() {
        closeMicrophone()
        finish = nil; abandon = nil; levels = []
        state = .idle
    }

    private func closeMicrophone() {
        if let microphone { Self.close(microphone) }
        microphone = nil
    }

    private static func close(_ m: Microphone) {
        let before = closing
        closing = Task.detached { await before?.value; m.stop() }
    }
}

/// Inside the box of the message.
struct DictationButton: View {
    let dictation: Dictation
    @Binding var text: String

    var body: some View {
        @Bindable var d = dictation
        let on = d.state == .listening
        Button { d.toggle($text) } label: {
            ZStack {
                if d.isOpen { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.1)).frame(width: 30, height: 30) }
                switch d.state {
                case .idle: Image(jelly: .mic, plain: true, size: 22).foregroundStyle(.secondary)
                case .listening: RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.primary).frame(width: 12, height: 12)
                case .downloading(let p): ProgressView(value: p).progressViewStyle(.circular)
                case .starting, .finishing: ProgressView()
                }
            }
            .frame(width: 44, height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Stop dictation" : "Dictate the message")
        .contextMenu { if d.state == .idle { DictationLanguage().pickerStyle(.inline) } }
        .confirmationDialog("Download the speech model?", isPresented: $d.asksForModel, titleVisibility: .visible) {
            Button("Download") { d.download($text) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("iOS downloads it from Apple, only once, and every app can use it. After that, dictation works on this iPhone, even without Internet.") }
    }
}

struct DictationLanguage: View {
    @AppStorage(Dictation.languageKey) private var language = Dictation.ownLanguage

    var body: some View {
        Picker("Language of dictation", selection: $language) { ForEach(Dictation.languages, id: \.0) { Text(verbatim: $0.1).tag($0.0) } }
    }
}

/// Alone, because it changes many times a second.
struct DictationWave: View {
    let dictation: Dictation
    var body: some View { VoiceWave(dictation.levels) }
}

struct DictationProblem: View {
    let dictation: Dictation

    var body: some View {
        if let p = dictation.problem {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: p).foregroundStyle(.waiting)
                if dictation.isDenied { Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.borderless) }
            }
            .font(.footnote)
        }
    }
}
