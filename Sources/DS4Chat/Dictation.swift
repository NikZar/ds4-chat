import AVFoundation
import DS4ChatCore
import SwiftUI

/// Writes what the user says in the message. Sending stays theirs.
@MainActor @Observable
final class Dictation {
    enum State: Equatable { case idle, starting, downloading(Double), listening, finishing }
    /// Those of the app, each with its most common country: it_IT, en_US…
    static let languages = AppLanguage.all.map { l in
        let r = Locale.Language(identifier: Locale.Language(identifier: l).maximalIdentifier).region?.identifier
        return (r.map { "\(l)_\($0)" } ?? l, AppLanguage.name(l))
    }

    private(set) var state = State.idle
    private(set) var level = 0.0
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
            } catch { state = .idle; problem = String(localized: "La lingua non è stata scaricata: \(error.localizedDescription)") }
        }
    }

    private func start(_ model: AppModel) async {
        turn += 1
        let mine = turn
        state = .starting
        switch await Voice.model(for: language) {
        case .unavailable: state = .idle; problem = String(localized: "La dettatura richiede macOS 26 o successivo"); return
        case .missing: state = .idle; asksForModel = true; return
        case .ready: break
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            state = .idle
            problem = String(localized: "DS4 Chat non può usare il microfono. Lo consenti in Impostazioni di Sistema, Privacy e sicurezza, Microfono.")
            return
        }
        guard mine == turn, #available(macOS 26, *) else { return }
        do {
            let session = try await VoiceSession(language: language), mic = Microphone()
            guard mine == turn else { await session.cancel(); return }
            try mic.start({ session.hear($0) }, level: { l in Task { @MainActor in if mine == self.turn { self.level = l } } })
            microphone = mic
            finish = { try? await session.finish() }
            abandon = { await session.cancel() }
            state = .listening
            var before = model.draft, written = model.draft, skipped = 0
            do {
                try await session.listen { h in
                    await MainActor.run {
                        guard mine == self.turn else { return }
                        // The user has typed meanwhile: go on from there.
                        if model.draft != written { before = model.draft; skipped = h.settled.count }
                        var rest = h
                        rest.settled = String(h.settled.dropFirst(skipped))
                        written = rest.added(to: before)
                        model.draft = written
                    }
                }
            } catch { if mine == turn { problem = String(localized: "La dettatura si è fermata: \(error.localizedDescription)") } }
            if mine == turn { close() }
        } catch { if mine == turn { close(); problem = error.localizedDescription } }
    }

    func stop() {
        guard state == .listening else { return }
        state = .finishing
        microphone?.stop(); microphone = nil; level = 0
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
        finish = nil; abandon = nil; level = 0
        state = .idle
    }
}

struct DictationButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var d = model.dictation
        let on = d.state == .listening
        Button { d.toggle(model) } label: {
            ZStack {
                if on { Circle().fill(.tint.opacity(0.18)).frame(width: 20, height: 20).scaleEffect(1 + d.level * 0.7).animation(.easeOut(duration: 0.12), value: d.level) }
                switch d.state {
                case .idle, .listening: MovingIcon(jelly: .mic, plain: !on, size: 18, plays: on ? 1 : 0)
                case .downloading(let p): ProgressView(value: p).progressViewStyle(.circular).controlSize(.small)
                case .starting, .finishing: ProgressView().controlSize(.small)
                }
            }
            .frame(width: 28, height: 28).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("d", modifiers: [.command, .shift])
        .help(on ? "Ferma la dettatura (⇧⌘D)" : "Detta il messaggio (⇧⌘D). L'audio resta su questo Mac.")
        .accessibilityLabel(on ? "Ferma la dettatura" : "Detta il messaggio")
        .contextMenu {
            Picker("Lingua", selection: $d.language) { ForEach(Dictation.languages, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.inline)
        }
        .confirmationDialog("Scaricare il modello vocale?", isPresented: $d.asksForModel) {
            Button("Scarica") { d.download(model) }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Lo scarica macOS da Apple, una volta sola, e resta a disposizione di tutte le app. Poi la dettatura funziona su questo Mac, anche senza Internet.") }
    }
}
