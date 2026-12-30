import Foundation
import Observation

/// What the Mac remembers about its projects: the ones the user made, the settings
/// of each and the ones pinned. Nothing else writes them, and nothing else tells
/// `LightMode` where a light project lives: the two can never disagree.
///
/// It is kept in the preferences, under the names it has always had.
@MainActor @Observable
public final class ProjectStore {
    /// Projects made by the user. One that only a chat names is a project too: the app adds those.
    public private(set) var added: [String] { didSet { defaults.set(added, forKey: "projects") } }
    public private(set) var all: [String: ProjectSettings] {
        didSet { defaults.set(try? JSONEncoder().encode(all), forKey: "projectSettings") }
    }
    /// On top of the sidebar, in the order the user gave them.
    public private(set) var pinned: [String] { didSet { defaults.set(pinned, forKey: "pinned") } }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let light: LightMode?

    public init(defaults: UserDefaults = .standard, light: LightMode? = nil) {
        self.defaults = defaults
        self.light = light
        added = defaults.stringArray(forKey: "projects") ?? []
        let saved = defaults.data(forKey: "projectSettings").flatMap { try? JSONDecoder().decode([String: ProjectSettings].self, from: $0) } ?? [:]
        all = saved
        // Versions before 0.9 kept a date in each pinned project.
        pinned = defaults.stringArray(forKey: "pinned")
            ?? saved.compactMap { p, s in s.favoriteSince.map { (p, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
        for (p, s) in saved { light?.set(s.lightFolder, for: p) }
    }

    /// The starting ones, for a project the store has never heard of.
    public func settings(_ project: String) -> ProjectSettings { all[project] ?? ProjectSettings() }
    public func title(_ project: String) -> String { settings(project).title ?? project }
    public func isLight(_ project: String) -> Bool { settings(project).lightFolder != nil }

    public func change(_ project: String, _ f: (inout ProjectSettings) -> Void) {
        var s = settings(project)
        let folder = s.lightFolder
        f(&s)
        all[project] = s
        if s.lightFolder != folder { light?.set(s.lightFolder, for: project) }
    }

    /// Does nothing when the door is as it was.
    public func changeDoor(_ door: String, of project: String, _ f: (inout Door) -> Void) {
        guard var d = settings(project).doors.first(where: { $0.id == door }) else { return }
        let old = d
        f(&d)
        if d != old { change(project) { s in if let i = s.doors.firstIndex(where: { $0.id == door }) { s.doors[i] = d } } }
    }

    public func add(_ project: String) { if !added.contains(project) { added.append(project) } }

    /// A light project starts by asking for every command and every site.
    public func addLight(_ project: String, folder: String) {
        all[project] = .light(folder)
        light?.set(folder, for: project)
        added.append(project)
    }

    /// Everything the store has of a project.
    public func forget(_ project: String) {
        added.removeAll { $0 == project }
        all[project] = nil
        light?.set(nil, for: project)
        pin(project, false)
    }

    public func pin(_ project: String, _ on: Bool) {
        pinned.removeAll { $0 == project }
        if on { pinned.append(project) }
    }
    public func pin(_ project: String, at i: Int) { pinned.move(project, to: i) }
    /// Also one that is not pinned yet.
    public func pin(_ project: String, droppedAt i: Int) { pinned.place(project, at: i) }

    /// The folders of the other light projects, each with its project.
    public func lightFolders(except project: String? = nil) -> [String: String] {
        Dictionary(all.compactMap { p, s in p == project ? nil : s.lightFolder.map { ($0, p) } }) { a, _ in a }
    }
}
