import AppKit
import DwarfshellCore
import Observation

enum Appearance: String, CaseIterable {
    case system, light, dark
    /// Up to version 0.1 the choice was saved in Italian.
    init(saved s: String?) { self = Self(rawValue: s ?? "") ?? ["Chiaro": .light, "Scuro": .dark][s ?? ""] ?? .system }
    var label: LocalizedStringResource {
        switch self {
        case .system: "Same as Mac"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// What the user chose for the whole app, and what the window was showing when it closed.
/// It is kept in the preferences of macOS, under the names it has always had: who already
/// uses the app must find everything as they left it, so a name here never changes.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored let defaults: UserDefaults

    // MARK: The model

    /// Where ds4 is. Empty for the one that comes with the app.
    var folder: String { didSet { defaults.set(folder, forKey: "folder") } }
    /// False while the folder is only the one the app found by itself.
    var hasChosenFolder: Bool { defaults.object(forKey: "folder") != nil }
    var context: Int { didSet { defaults.set(context, forKey: "context") } }
    var mtp: Bool { didSet { defaults.set(mtp, forKey: "mtp") } }
    var tuning: ModelTuning { didSet { defaults.set(try? JSONEncoder().encode(tuning), forKey: "modelTuning") } }
    /// The model that each file turned out to be, once ds4 has loaded it: needed before the next start.
    var knownModels: [String: String] { didSet { defaults.set(knownModels, forKey: "knownModels") } }
    /// Minutes without use before the model leaves the memory. 0: never.
    var unloadAfter: Double { didSet { defaults.set(unloadAfter, forKey: "unloadAfter") } }

    // MARK: Chats and projects

    var newEffort: Effort { didSet { defaults.set(newEffort.rawValue, forKey: "effort") } }
    var newProject: ProjectStart { didSet { defaults.set(try? JSONEncoder().encode(newProject), forKey: "newProject") } }
    var commandsPerRequest: Int { didSet { defaults.set(commandsPerRequest, forKey: "commandsPerRequest") } }

    // MARK: The app

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var notifiesQuestions: Bool { didSet { defaults.set(notifiesQuestions, forKey: "notifiesQuestions") } }
    var notifiesEnd: Bool { didSet { defaults.set(notifiesEnd, forKey: "notifiesEnd") } }
    var allowsPhones: Bool { didSet { defaults.set(allowsPhones, forKey: "allowsPhones") } }
    var notifiesPhones: Bool { didSet { defaults.set(notifiesPhones, forKey: "notifiesPhones") } }
    var staysAwake: Bool { didSet { defaults.set(staysAwake, forKey: "staysAwake") } }

    // MARK: The window, as the user left it

    var openChat: UUID? { didSet { defaults.set(openChat?.uuidString, forKey: "openChat") } }
    var openProject: String? { didSet { defaults.set(openProject, forKey: "openProject") } }
    var unread: Set<UUID> { didSet { defaults.set(unread.map(\.uuidString), forKey: "unread") } }
    /// The panel of the project. Its name is of when it only showed the activity.
    var showsPanel: Bool { didSet { defaults.set(showsPanel, forKey: "showsActivity") } }
    var panelSection: String { didSet { defaults.set(panelSection, forKey: "panelSection") } }
    /// Nil on a Mac that has never opened the app, or that used a version without the first steps.
    var welcomed: Bool? { didSet { defaults.set(welcomed, forKey: "welcomed") } }

    /// `found` is the ds4 that the app sees on this Mac, for who has not chosen one.
    init(defaults: UserDefaults = .standard, folder found: @autoclosure () -> String?) {
        self.defaults = defaults
        defaults.register(defaults: ["context": 32_768, "mtp": true, "newAllowsPackages": true, "commandsPerRequest": 25, "unloadAfter": 5, "notifiesQuestions": true, "notifiesEnd": true, "notifiesPhones": true])
        folder = defaults.string(forKey: "folder") ?? found() ?? ""
        context = defaults.integer(forKey: "context")
        mtp = defaults.bool(forKey: "mtp")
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
