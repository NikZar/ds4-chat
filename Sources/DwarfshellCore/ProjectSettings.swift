import Foundation

/// What the Mac remembers about a project. It never enters the workshop, so
/// the agent cannot change it.
public struct ProjectSettings: Codable, Sendable, Equatable {
    /// Otherwise the app asks only when something crosses the project's borders.
    public var confirmsEverything = false
    /// Only to read what versions before 0.9 saved: the app now keeps the pinned projects in a list.
    public var favoriteSince: Date?
    /// What the user calls it. Without one, its slug is shown.
    public var title: String?
    public var emoji: String?
    public var color: String?
    public var repository: RepositoryLink?
    /// Names and sites only: the values are in the Keychain.
    public var keys: [ProjectKey] = []
    /// The project must lose its access to the package sites before its first
    /// command. True until the guardian has done it.
    public var closesPackages = false
    /// The services the agent may use through the app. The tokens are in the Keychain.
    public var doors: [Door] = []
    /// What a new project still has to receive from the guardian. Unlike the
    /// line above it only gives access, so commands do not wait for it.
    public var startsReading = false
    public var startingPacks: [SitePack] = []
    /// The sites the user keeps allowing once, only to read.
    public var habits: [String: SiteHabit] = [:]
    /// The folder of the Mac where a light project lives and its commands run, in a
    /// fence. Nil for a project in the VM. It never changes from one to the other.
    public var lightFolder: String?
    public init() {}

    /// Learns from an answer. `message` is what the user had asked: a command that
    /// asks again and again for the same message counts once, so the agent cannot
    /// make a habit on its own.
    public mutating func learn(_ r: SiteRequest, _ a: SiteRequest.Answer, message: UUID?) {
        guard r.level == .read else { return }
        guard a == .once || a == .page else { habits[r.host] = nil; return }
        guard let message, habits[r.host]?.last != message else { return }
        habits[r.host] = SiteHabit(times: (habits[r.host]?.times ?? 0) + 1, last: message)
    }

    /// How many times, when they are enough to suggest “always”. Never for
    /// sending: that is to be weighed every time.
    public func suggestion(for r: SiteRequest) -> Int? {
        guard r.level == .read, let n = habits[r.host]?.times, n >= SiteHabit.enough else { return nil }
        return n
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        confirmsEverything = try c.decodeIfPresent(Bool.self, forKey: .confirmsEverything) ?? false
        closesPackages = try c.decodeIfPresent(Bool.self, forKey: .closesPackages) ?? false
        startsReading = try c.decodeIfPresent(Bool.self, forKey: .startsReading) ?? false
        startingPacks = try c.decodeIfPresent([String].self, forKey: .startingPacks)?.compactMap(SitePack.init) ?? []
        favoriteSince = try c.decodeIfPresent(Date.self, forKey: .favoriteSince)
        repository = try c.decodeIfPresent(RepositoryLink.self, forKey: .repository)
        keys = try c.decodeIfPresent([ProjectKey].self, forKey: .keys) ?? []
        doors = try c.decodeIfPresent([Door].self, forKey: .doors) ?? []
        title = try c.decodeIfPresent(String.self, forKey: .title)
        color = try c.decodeIfPresent(String.self, forKey: .color)
        lightFolder = try c.decodeIfPresent(String.self, forKey: .lightFolder)
        habits = try c.decodeIfPresent([String: SiteHabit].self, forKey: .habits) ?? [:]
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji)
    }
}

/// How new projects start. The ones that exist keep their own settings.
public struct ProjectStart: Codable, Sendable, Equatable {
    public var confirmsEverything = false
    public var allowsPackages = true
    /// Reading the whole web. Sending to it without asking is never a starting
    /// value: it is chosen project by project, after its warning.
    public var readsWeb = false
    public var packs: [SitePack] = []
    public var pins = true
    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), usual = ProjectStart()
        confirmsEverything = try c.decodeIfPresent(Bool.self, forKey: .confirmsEverything) ?? usual.confirmsEverything
        allowsPackages = try c.decodeIfPresent(Bool.self, forKey: .allowsPackages) ?? usual.allowsPackages
        readsWeb = try c.decodeIfPresent(Bool.self, forKey: .readsWeb) ?? usual.readsWeb
        packs = try c.decodeIfPresent([String].self, forKey: .packs)?.compactMap(SitePack.init) ?? usual.packs
        pins = try c.decodeIfPresent(Bool.self, forKey: .pins) ?? usual.pins
    }
}

extension ProjectSettings {
    /// The starting values are for the VM. A light project starts by asking for
    /// every command and every site, whatever they say.
    public static func light(_ folder: String) -> ProjectSettings {
        var s = ProjectSettings()
        s.lightFolder = folder
        s.confirmsEverything = true
        return s
    }

    public mutating func take(_ s: ProjectStart) {
        confirmsEverything = s.confirmsEverything
        closesPackages = !s.allowsPackages
        startsReading = s.readsWeb
        startingPacks = s.packs
    }
}

/// For how many messages of the user a site was allowed once, and the last one.
public struct SiteHabit: Codable, Sendable, Equatable {
    public static let enough = 3
    public var times: Int
    public var last: UUID
    public init(times: Int, last: UUID) { self.times = times; self.last = last }
}
