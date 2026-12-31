import AVFoundation
import DS4Link
import SwiftUI

/// Writes what the user says in the message. Sending stays theirs.
@MainActor @Observable
final class Dictation {
    enum State: Equatable { case idle, starting, downloading(Double), listening, finishing }
    /// Those of the app, each with its most common country: it_IT, en_US…
    static let languages = AppLanguage.all.map { (Voice.locale(of: $0), AppLanguage.name($0)) }

    private(set) var state = State.idle
    /// How loud each moment was, the latest at the end.
    private(set) var levels: [Double] = []
    /// The message bar shows the voice instead of the usual buttons.
    var isOpen: Bool { state == .listening || state == .finishing }
    /// Asks before downloading the language.
    var asksForModel = false
    var problem: String?
    var language = UserDefaults.standard.string(forKey: "voiceLanguage") ?? languages.first { $0.0.hasPrefix(AppLanguage.running) }?.0 ?? "en_US" {
        didSet { UserDefaults.standard.set(language, forKey: "voiceLanguage"); cancel() }
    }

    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var finish: (@Sendable () async -> Void)?
    @ObservationIgnored private var abandon: (@Sendable () async -> Void)?
    /// Changes with every dictation: what an old one still says is ignored.
    @ObservationIgnored private var turn = 0

    func toggle(_ model: AppModel) {
        switch state {
        case .idle: problem = nil; Task { await start(model) }
        case .listening: stop()
        case .starting: cancel()
        case .downloading, .finishing: break
        }
    }

    func download(_ model: AppModel) {
        guard state == .idle else { return }
        state = .downloading(0)
        Task {
            do {
                try await Voice.install(language) { p in Task { @MainActor in if case .downloading = self.state { self.state = .downloading(p) } } }
                state = .idle
                await start(model)
            } catch { state = .idle; problem = String(localized: "The language was not downloaded: \(error.localizedDescription)") }
        }
    }

    private func start(_ model: AppModel) async {
        turn += 1
        let mine = turn
        state = .starting
        switch await Voice.model(for: language) {
        case .unavailable: state = .idle; problem = String(localized: "Dictation requires macOS 26 or later"); return
        case .missing: state = .idle; asksForModel = true; return
        case .ready: break
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            state = .idle
            problem = String(localized: "Dwarfshell cannot use the microphone. Allow it in System Settings, Privacy & Security, Microphone.")
            return
        }
        guard mine == turn, #available(macOS 26, *) else { return }
        do {
            let session = try await VoiceSession(language: language), mic = Microphone()
            guard mine == turn else { await session.cancel(); return }
            try mic.start({ session.hear($0) }, level: { l in Task { @MainActor in if mine == self.turn { self.heard(l) } } })
            microphone = mic
            finish = { try? await session.finish() }
            abandon = { await session.cancel() }
            state = .listening
            var dictated = Dictated(after: model.draft)
            do {
                try await session.listen { h in
                    await MainActor.run {
                        guard mine == self.turn else { return }
                        model.draft = dictated.text(h, draft: model.draft)
                    }
                }
            } catch { if mine == turn { problem = String(localized: "Dictation stopped: \(error.localizedDescription)") } }
            if mine == turn { close() }
        } catch { if mine == turn { close(); problem = error.localizedDescription } }
    }

    private func heard(_ level: Double) {
        guard state == .listening else { return }
        levels = levels.suffix(VoiceWave.most - 1) + [level]
    }

    func stop() {
        guard state == .listening else { return }
        state = .finishing
        microphone?.stop(); microphone = nil
        let f = finish
        Task { await f?() }
    }

    /// Whatever is still on its way is dropped: the message has gone.
    func cancel() {
        guard state != .idle else { return }
        if case .downloading = state { return }
        turn += 1
        let a = abandon
        close()
        Task { await a?() }
    }

    private func close() {
        microphone?.stop(); microphone = nil
        finish = nil; abandon = nil; levels = []
        state = .idle
    }
}

struct DictationButton: View {
    @Environment(AppModel.self) private var model
    @State private var plays = 0
    @State private var isOver = false

    var body: some View {
        @Bindable var d = model.dictation
        let on = d.state == .listening
        Button { d.toggle(model) } label: {
            ZStack {
                if d.isOpen { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.1)) }
                switch d.state {
                case .idle: MovingIcon(jelly: .mic, plain: true, size: 18, plays: plays, isOver: isOver)
                case .listening: RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(.primary).frame(width: 11, height: 11)
                case .downloading(let p): ProgressView(value: p).progressViewStyle(.circular).controlSize(.small)
                case .starting, .finishing: ProgressView().controlSize(.small)
                }
            }
            .frame(width: 28, height: 28).contentShape(.rect)
        }
        .buttonStyle(.jelly)
        .onHover { isOver = $0; if $0 { plays += 1 } }
        .keyboardShortcut("d", modifiers: [.command, .shift])
        .help(on ? "Stop dictation (⇧⌘D)" : "Dictate the message (⇧⌘D). The audio stays on this Mac.")
        .accessibilityLabel(on ? "Stop dictation" : "Dictate the message")
        .contextMenu {
            Picker("Language", selection: $d.language) { ForEach(Dictation.languages, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline)
        }
        .confirmationDialog("Download the speech model?", isPresented: $d.asksForModel) {
            Button("Download") { d.download(model) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("macOS downloads it from Apple, only once, and every app can use it. After that, dictation works on this Mac, even without Internet.") }
    }
}

/// Alone, because it changes many times a second.
struct DictationWave: View {
    @Environment(AppModel.self) private var model
    var body: some View { VoiceWave(model.dictation.levels) }
}
