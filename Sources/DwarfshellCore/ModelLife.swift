import Foundation
import Observation

/// The model in memory: with what it starts, when it must start again, when it
/// rests because nobody uses the app and when it comes back.
@MainActor @Observable
public final class ModelLife {
    @ObservationIgnored private let engine: ChatEngine
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let folders: EngineFolders
    /// Where ds4 keeps what it has already read of the chats.
    @ObservationIgnored private let cache: URL
    /// "Apply" was pressed while the agent worked: the model restarts when it has finished.
    public private(set) var appliesAtRest = false
    @ObservationIgnored private var applying: Task<Void, Never>?
    /// The model left the memory by itself, and comes back by itself.
    public private(set) var isResting = false
    @ObservationIgnored private var idle: IdleTimer
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// ds4 or its model is not there: nothing can start.
    @ObservationIgnored public var onMissing: (() -> Void)?
    /// Something uses the model without the engine knowing, such as dictation.
    @ObservationIgnored public var isBusyElsewhere: () -> Bool = { false }

    public init(engine: ChatEngine, preferences: Preferences, folders: EngineFolders, cache: URL) {
        self.engine = engine; self.preferences = preferences; self.folders = folders; self.cache = cache
        idle = IdleTimer(limit: Self.limit(preferences.unloadAfter))
    }

    public func start() {
        isResting = false
        idle.used()
        guard let config else { onMissing?(); return }
        engine.server.start(config)
    }

    /// What the model would start with now.
    private var config: ServerConfig? {
        let folder = preferences.folder
        guard let engineFolder = folders.engine(folder), !folders.lacksModel(folder) else { return nil }
        let library = ModelLibrary(folder: folders.model(folder), isOwn: false), weights = library.current
        let readsDisk = preferences.diskReading.isOn(bytes: library.currentInMemory, memory: Int(ProcessInfo.processInfo.physicalMemory))
        return ServerConfig(folder: folders.model(folder), engine: engineFolder, context: preferences.context, mtp: preferences.mtp && guessesAhead,
                            cache: cache, tuning: preferences.tuning.arguments(for: modelName), weights: weights?.path, readsDisk: readsDisk)
    }

    /// The model in the folder can guess the next words, which makes it faster.
    public var guessesAhead: Bool { ModelLibrary(folder: folders.model(preferences.folder), isOwn: false).current.map { ModelFacts.of($0).guessesAhead } ?? false }

    /// The file of the model, to remember which model it is.
    private var modelKey: String {
        let f = folders.model(preferences.folder).appending(path: "ds4flash.gguf").resolvingSymlinksInPath()
        return "\(f.path) \(ModelTuning.bytes(f.path) ?? 0)"
    }

    /// As ds4 names it. Nil until it has been loaded once.
    public var modelName: String? { preferences.knownModels[modelKey] }

    /// ds4 has loaded it and said which model it is.
    public func learnModel() {
        guard case .ready = engine.server.state, let name = engine.server.model, preferences.knownModels[modelKey] != name else { return }
        preferences.knownModels[modelKey] = name
    }

    /// The settings of the model differ from those it runs with.
    public var needsApply: Bool {
        guard let now = engine.server.config, engine.server.state != .stopped || isResting else { return false }
        return config.map { $0 != now } ?? false
    }

    /// Never stops the agent: the model restarts with the new settings as soon as nothing is under way.
    public func apply() {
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

    public func cancelApply() { applying?.cancel(); applying = nil; appliesAtRest = false }

    /// At once, stopping what is under way: for when the model does not answer.
    public func restart() {
        cancelApply()
        engine.stop()
        Task { await engine.server.stop(); start() }
    }

    private static func limit(_ minutes: Double) -> Duration? { minutes > 0 ? .seconds(minutes * 60) : nil }

    /// The user has chosen another time without use.
    public func unloadAfterChanged() { idle.limit = Self.limit(preferences.unloadAfter); idle.used() }

    /// Frees the memory when nobody uses the app. Runs as long as the app does.
    public func watchIdle() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: min(.seconds(15), (Self.limit(preferences.unloadAfter) ?? .seconds(60)) / 4), tolerance: .seconds(2))
            let busy = engine.activity != .idle || !engine.queue.isEmpty || !engine.recaps.isEmpty || isBusyElsewhere()
            guard case .ready = engine.server.state, idle.isOver(busy: busy) else { continue }
            isResting = true
            leaving = Task { await engine.server.stop() }
        }
    }

    /// The user is here: if the model was resting, it comes back.
    public func used() {
        idle.used()
        guard isResting else { return }
        isResting = false
        Task {
            await leaving?.value
            // Something else may have been asked in the meantime.
            if engine.server.state == .stopped { start() }
        }
    }

    public func unload() {
        isResting = false
        engine.stop()
        Task { await engine.server.stop() }
    }
}
