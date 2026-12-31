import Foundation
import Observation

public enum Appearance: String, CaseIterable {
    case system, light, dark
    /// Up to version 0.1 the choice was saved in Italian.
    public init(saved s: String?) { self = Self(rawValue: s ?? "") ?? ["Chiaro": .light, "Scuro": .dark][s ?? ""] ?? .system }
    public var label: LocalizedStringResource {
        switch self {
        case .system: "Same as Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// What the user chose for the whole app, and what the window was showing when it closed.
/// It is kept in the preferences of macOS, under the names it has always had: who already
/// uses the app must find everything as they left it, so a name here never changes.
@MainActor @Observable
public final class Preferences {
    @ObservationIgnored public let defaults: UserDefaults

    // MARK: The model

    /// Where ds4 is. Empty for the one that comes with the app.
    public var folder: String { didSet { defaults.set(folder, forKey: "folder") } }
    /// False while the folder is only the one the app found by itself.
    public var hasChosenFolder: Bool { defaults.object(forKey: "folder") != nil }
    public var context: Int { didSet { defaults.set(context, forKey: "context") } }
    public var mtp: Bool { didSet { defaults.set(mtp, forKey: "mtp") } }
    /// When the model is read from the disk while it works.
    public var diskReading: DiskReading { didSet { defaults.set(diskReading.rawValue, forKey: "diskReading") } }
    public var tuning: ModelTuning { didSet { defaults.set(try? JSONEncoder().encode(tuning), forKey: "modelTuning") } }
    /// The model that each file turned out to be, once ds4 has loaded it: needed before the next start.
    public var knownModels: [String: String] { didSet { defaults.set(knownModels, forKey: "knownModels") } }
    /// Minutes without use before the model leaves the memory. 0: never.
    public var unloadAfter: Double { didSet { defaults.set(unloadAfter, forKey: "unloadAfter") } }

    // MARK: Chats and projects

    public var newEffort: Effort { didSet { defaults.set(newEffort.rawValue, forKey: "effort") } }
    public var newProject: ProjectStart { didSet { defaults.set(try? JSONEncoder().encode(newProject), forKey: "newProject") } }
    public var commandsPerRequest: Int { didSet { defaults.set(commandsPerRequest, forKey: "commandsPerRequest") } }

    // MARK: The app

    public var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    public var notifiesQuestions: Bool { didSet { defaults.set(notifiesQuestions, forKey: "notifiesQuestions") } }
    public var notifiesEnd: Bool { didSet { defaults.set(notifiesEnd, forKey: "notifiesEnd") } }
    public var allowsPhones: Bool { didSet { defaults.set(allowsPhones, forKey: "allowsPhones") } }
    public var notifiesPhones: Bool { didSet { defaults.set(notifiesPhones, forKey: "notifiesPhones") } }
    public var staysAwake: Bool { didSet { defaults.set(staysAwake, forKey: "staysAwake") } }

    // MARK: The window, as the user left it

    public var openChat: UUID? { didSet { defaults.set(openChat?.uuidString, forKey: "openChat") } }
    public var openProject: String? { didSet { defaults.set(openProject, forKey: "openProject") } }
    public var unread: Set<UUID> { didSet { defaults.set(unread.map(\.uuidString), forKey: "unread") } }
    /// The panel of the project. Its name is of when it only showed the activity.
    public var showsPanel: Bool { didSet { defaults.set(showsPanel, forKey: "showsActivity") } }
    public var panelSection: String { didSet { defaults.set(panelSection, forKey: "panelSection") } }
    /// Nil on a Mac that has never opened the app, or that used a version without the first steps.
    public var welcomed: Bool? { didSet { defaults.set(welcomed, forKey: "welcomed") } }

    /// `found` is the ds4 that the app sees on this Mac, for who has not chosen one.
    public init(defaults: UserDefaults = .standard, folder found: @autoclosure () -> String?) {
        self.defaults = defaults
        defaults.register(defaults: ["context": 32_768, "mtp": true, "newAllowsPackages": true, "commandsPerRequest": 25, "unloadAfter": 5, "notifiesQuestions": true, "notifiesEnd": true, "notifiesPhones": true])
        folder = defaults.string(forKey: "folder") ?? found() ?? ""
        context = defaults.integer(forKey: "context")
        mtp = defaults.bool(forKey: "mtp")
        diskReading = DiskReading(rawValue: defaults.string(forKey: "diskReading") ?? "") ?? .automatic
        tuning = defaults.data(forKey: "modelTuning").flatMap { try? JSONDecoder().decode(ModelTuning.self, from: $0) } ?? ModelTuning()
        knownModels = defaults.dictionary(forKey: "knownModels") as? [String: String] ?? [:]
        unloadAfter = defaults.double(forKey: "unloadAfter")
        newEffort = Effort(rawValue: defaults.string(forKey: "effort") ?? "") ?? .low
        if let d = defaults.data(forKey: "newProject"), let s = try? JSONDecoder().decode(ProjectStart.self, from: d) { newProject = s } else {
            // Up to version 0.15 there were only these two.
            var s = ProjectStart()
            s.confirmsEverything = defaults.bool(forKey: "newConfirmsEverything")
            s.allowsPackages = defaults.bool(forKey: "newAllowsPackages")
            newProject = s
        }
        commandsPerRequest = max(1, defaults.integer(forKey: "commandsPerRequest"))
        appearance = Appearance(saved: defaults.string(forKey: "appearance"))
        notifiesQuestions = defaults.bool(forKey: "notifiesQuestions")
        notifiesEnd = defaults.bool(forKey: "notifiesEnd")
        allowsPhones = defaults.bool(forKey: "allowsPhones")
        notifiesPhones = defaults.bool(forKey: "notifiesPhones")
        staysAwake = defaults.bool(forKey: "staysAwake")
        openChat = defaults.string(forKey: "openChat").flatMap(UUID.init)
        openProject = defaults.string(forKey: "openProject")
        unread = Set((defaults.stringArray(forKey: "unread") ?? []).compactMap(UUID.init))
        showsPanel = defaults.object(forKey: "showsActivity") as? Bool ?? true
        panelSection = defaults.string(forKey: "panelSection") ?? ""
        welcomed = defaults.object(forKey: "welcomed") == nil ? nil : defaults.bool(forKey: "welcomed")
    }
}
