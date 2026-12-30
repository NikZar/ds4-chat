import DwarfshellCore
import Foundation
import Observation

/// The model in memory: with what it starts, when it must start again, when it
/// rests because nobody uses the app and when it comes back.
@MainActor @Observable
final class ModelLife {
    @ObservationIgnored private let engine: ChatEngine
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let folders: EngineFolders
    /// Where ds4 keeps what it has already read of the chats.
    @ObservationIgnored private let cache: URL
    /// "Apply" was pressed while the agent worked: the model restarts when it has finished.
    private(set) var appliesAtRest = false
    @ObservationIgnored private var applying: Task<Void, Never>?
    /// The model left the memory by itself, and comes back by itself.
    private(set) var isResting = false
    @ObservationIgnored private var idle: IdleTimer
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// ds4 or its model is not there: nothing can start.
    @ObservationIgnored var onMissing: (() -> Void)?
    /// Something uses the model without the engine knowing, such as dictation.
    @ObservationIgnored var isBusyElsewhere: () -> Bool = { false }

    init(engine: ChatEngine, preferences: Preferences, folders: EngineFolders, cache: URL) {
        self.engine = engine; self.preferences = preferences; self.folders = folders; self.cache = cache
        idle = IdleTimer(limit: Self.limit(preferences.unloadAfter))
    }

    func start() {
        isResting = false
        idle.used()
        guard let config else { onMissing?(); return }
        engine.server.start(config)
    }

    /// What the model would start with now.
    private var config: ServerConfig? {
        let folder = preferences.folder
        guard let engineFolder = folders.engine(folder), !folders.lacksModel(folder) else { return nil }
        return ServerConfig(folder: folders.model(folder), engine: engineFolder, context: preferences.context, mtp: preferences.mtp,
                            cache: cache, tuning: preferences.tuning.arguments(for: modelName))
    }

    /// The file of the model, to remember which model it is.
    private var modelKey: String {
        let f = folders.model(preferences.folder).appending(path: "ds4flash.gguf").resolvingSymlinksInPath()
        return "\(f.path) \(ModelTuning.bytes(f.path) ?? 0)"
    }

    /// As ds4 names it. Nil until it has been loaded once.
    var modelName: String? { preferences.knownModels[modelKey] }

    /// ds4 has loaded it and said which model it is.
    func learnModel() {
        guard case .ready = engine.server.state, let name = engine.server.model, preferences.knownModels[modelKey] != name else { return }
        preferences.knownModels[modelKey] = name
    }

    /// The settings of the model differ from those it runs with.
    var needsApply: Bool {
        guard let now = engine.server.config, engine.server.state != .stopped || isResting else { return false }
        return config.map { $0 != now } ?? false
    }

    /// Never stops the agent: the model restarts with the new settings as soon as nothing is under way.
    func apply() {
        guard applying == nil else { return }
        applying = Task {
            while !Task.isCancelled, !(engine.isAtRest && engine.recaps.isEmpty && engine.activity == .idle) {
                appliesAtRest = true
                try? await Task.sleep(for: .milliseconds(300))
            }
            appliesAtRest = false; applying = nil
            guard !Task.isCancelled else { return }
            await engine.server.stop()
            start()
        }
    }

    func cancelApply() { applying?.cancel(); applying = nil; appliesAtRest = false }

    /// At once, stopping what is under way: for when the model does not answer.
    func restart() {
        cancelApply()
        engine.stop()
        Task { await engine.server.stop(); start() }
    }

    private static func limit(_ minutes: Double) -> Duration? { minutes > 0 ? .seconds(minutes * 60) : nil }

    /// The user has chosen another time without use.
    func unloadAfterChanged() { idle.limit = Self.limit(preferences.unloadAfter); idle.used() }

    /// Frees the memory when nobody uses the app. Runs as long as the app does.
    func watchIdle() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: min(.seconds(15), (Self.limit(preferences.unloadAfter) ?? .seconds(60)) / 4), tolerance: .seconds(2))
            let busy = engine.activity != .idle || !engine.queue.isEmpty || !engine.recaps.isEmpty || isBusyElsewhere()
            guard case .ready = engine.server.state, idle.isOver(busy: busy) else { continue }
            isResting = true
            leaving = Task { await engine.server.stop() }
        }
    }

    /// The user is here: if the model was resting, it comes back.
    func used() {
        idle.used()
        guard isResting else { return }
        isResting = false
        Task {
            await leaving?.value
            // Something else may have been asked in the meantime.
            if engine.server.state == .stopped { start() }
        }
    }

    func unload() {
        isResting = false
        engine.stop()
        Task { await engine.server.stop() }
    }
}
