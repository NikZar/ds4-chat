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
        // A model that already runs does not start again: the way back stays where it was.
        if engine.server.config == config { started = Choices(preferences) }
    }

    /// What the user chooses that only a new start of the model puts in use.
    private struct Choices: Equatable {
        var folder: String, context: Int, mtp: Bool, diskReading: DiskReading, tuning: ModelTuning
        @MainActor init(_ p: Preferences) { folder = p.folder; context = p.context; mtp = p.mtp; diskReading = p.diskReading; tuning = p.tuning }
    }
    /// Those of the last start, to go back to them.
    private var started: Choices?

    /// What the model would start with now.
    private var config: ServerConfig? { config(Choices(preferences), weights: library(preferences.folder).current) }

    private func library(_ folder: String) -> ModelLibrary { ModelLibrary(folder: folders.model(folder), isOwn: false) }

    private func config(_ c: Choices, weights: URL?) -> ServerConfig? {
        guard let engineFolder = folders.engine(c.folder), !folders.lacksModel(c.folder) else { return nil }
        let readsDisk = c.diskReading.isOn(bytes: ModelLibrary.inMemory(weights), memory: Int(ProcessInfo.processInfo.physicalMemory))
        let guesses = weights.map { ModelFacts.of($0).guessesAhead } ?? false
        return ServerConfig(folder: folders.model(c.folder), engine: engineFolder, context: c.context, mtp: c.mtp && guesses,
                            cache: cache, tuning: c.tuning.arguments(for: preferences.knownModels[modelKey(c.folder, weights)]), weights: weights?.path, readsDisk: readsDisk)
    }

    /// The model in the folder can guess the next words, which makes it faster.
    public var guessesAhead: Bool { library(preferences.folder).current.map { ModelFacts.of($0).guessesAhead } ?? false }

    /// The file of the model, to remember which model it is.
    private func modelKey(_ folder: String, _ weights: URL?) -> String {
        let f = weights ?? library(folder).link.resolvingSymlinksInPath()
        return "\(f.path) \(ModelTuning.bytes(f.path) ?? 0)"
    }
    private var modelKey: String { modelKey(preferences.folder, library(preferences.folder).current) }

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

    /// The way back to what the model runs with: the choices of its start and, if another model was chosen since, that model.
    /// Nil when going back would not be enough, for example because the file is no longer there.
    private var wayBack: (choices: Choices, model: ModelFile?)? {
        guard needsApply, let started, let now = engine.server.config else { return nil }
        let weights = now.weights.map { URL(filePath: $0) }, library = library(started.folder)
        guard config(started, weights: weights) == now else { return nil }
        if library.current == weights { return (started, nil) }
        guard let f = ModelVersion.allCases.map(\.file).first(where: { library.isInstalled($0) && library.place($0).resolvingSymlinksInPath() == weights }) else { return nil }
        return (started, f)
    }
    public var canUndo: Bool { wayBack != nil }

    /// The choices that wait for a restart are as they were when the model started.
    public func undo() throws {
        guard let (c, model) = wayBack else { return }
        cancelApply()
        if let model { try library(c.folder).use(model) }
        preferences.folder = c.folder; preferences.context = c.context; preferences.mtp = c.mtp
        preferences.diskReading = c.diskReading; preferences.tuning = c.tuning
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
