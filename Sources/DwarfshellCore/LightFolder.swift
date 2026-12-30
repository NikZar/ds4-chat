import Foundation

/// Why a folder cannot become a light project, and what to do about it.
public enum LightFolderProblem: Error, Equatable {
    case missing, tooWide, settings, notYours, app, readOnly
    /// By another light project: two agents would work on the same files.
    case used(by: String, Overlap)

    /// Where the refused folder is, compared to the one of the other project.
    public enum Overlap: Sendable { case same, inside, around }

    /// `name` is how the user calls a project.
    public func title(_ name: (String) -> String) -> String {
        switch self {
        case .missing: String(localized: "This folder cannot be opened")
        case .tooWide: String(localized: "This folder is too wide")
        case .settings: String(localized: "macOS and your apps keep their settings here")
        case .notYours: String(localized: "This folder is not yours")
        case .app: String(localized: "Dwarfshell itself needs this folder")
        case .readOnly: String(localized: "This folder cannot be changed")
        case .used(let p, .same): String(localized: "The project “\(name(p))” already uses this folder")
        case .used(let p, .inside): String(localized: "This folder is inside the one of the project “\(name(p))”")
        case .used(let p, .around): String(localized: "The folder of the project “\(name(p))” is inside this one")
        }
    }
    public var why: String {
        switch self {
        case .missing: String(localized: "It is no longer there, or macOS does not let Dwarfshell read it.")
        case .tooWide: String(localized: "It holds much more than one project, and the agent could change and delete all of it.")
        case .settings: String(localized: "A wrong change could break your apps, or let the agent out of the project.")
        case .notYours: String(localized: "It belongs to macOS or to another person who uses this Mac.")
        case .app: String(localized: "The app or its model is in here, and the agent could damage it.")
        case .readOnly: String(localized: "Its permissions let you read it but not write in it, so the agent could not work there.")
        case .used: String(localized: "Two agents would change the same files, and going back to an earlier version in one project would also undo the work of the other.")
        }
    }
    public var advice: String {
        switch self {
        case .missing: String(localized: "Choose another folder. If this one is there, allow it in System Settings, under Privacy & Security.")
        case .tooWide: String(localized: "Choose a folder inside it, or create a new one there.")
        case .settings, .notYours: String(localized: "Choose one of your folders, for example inside Documents.")
        case .app: String(localized: "Choose another folder.")
        case .readOnly: String(localized: "Choose another folder, or change the permissions of this one in the Finder.")
        case .used: String(localized: "To go on with those files, open that project. For a new job, choose another folder.")
        }
    }
}

/// Which folders of the Mac may become a light project. Its agent can read,
/// change and delete everything in there.
public struct LightFolder: Sendable, Equatable {
    /// The real path, without links.
    public let path: String
    /// Files and folders at its top, without the hidden ones.
    public let items: Int
    /// macOS asks the user before an app reads here.
    public let isGuarded: Bool

    /// `kept` are places the app itself depends on, `others` the folders of the other light projects, each with its project.
    public init(_ url: URL, userHome: URL = .homeDirectory, kept: [URL] = [], others: [String: String] = [:]) throws {
        guard let p = RealPath.of(url), (try? URL(filePath: p).resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
            throw LightFolderProblem.missing
        }
        guard let home = RealPath.of(userHome) else { throw LightFolderProblem.missing }
        let parts = p.lowercased().split(separator: "/").map(String.init), own = home.lowercased().split(separator: "/").map(String.init)
        if parts.starts(with: own) {
            let rest = Array(parts.dropFirst(own.count))
            // The user's own places, whole. A folder inside them is fine.
            if rest.isEmpty || rest.count == 1 && ["desktop", "documents", "downloads", "library", "movies", "music", "pictures", "public", "applications"].contains(rest[0]) {
                throw LightFolderProblem.tooWide
            }
            // Settings, keys and what starts by itself: a way out of the fence.
            if rest[0].hasPrefix(".") || rest[0] == "applications" || rest[0] == "library" && !["mobile documents", "cloudstorage"].contains(rest[1]) || rest[0] == "library" && rest.count < 4 {
                throw LightFolderProblem.settings
            }
        } else {
            let shared = parts.first == "users" && parts.dropFirst().first == "shared", disk = parts.first == "volumes"
            guard shared || disk else { throw LightFolderProblem.notYours }
            guard parts.count > 2 else { throw LightFolderProblem.tooWide }
        }
        func overlap(_ a: String) -> LightFolderProblem.Overlap? {
            let o = a.lowercased().split(separator: "/").map(String.init)
            return o == parts ? .same : parts.starts(with: o) ? .inside : o.starts(with: parts) ? .around : nil
        }
        if kept.contains(where: { overlap(RealPath.of($0) ?? $0.path) != nil }) { throw LightFolderProblem.app }
        for (f, p) in others.sorted(by: { $0.key < $1.key }) { if let o = overlap(f) { throw LightFolderProblem.used(by: p, o) } }
        guard access(p, W_OK) == 0 else { throw LightFolderProblem.readOnly }
        path = p
        let rest = parts.starts(with: own) ? Array(parts.dropFirst(own.count)) : []
        isGuarded = parts.first == "volumes" || ["desktop", "documents", "downloads", "library"].contains(rest.first ?? "")
        items = (try? FileManager.default.contentsOfDirectory(at: URL(filePath: p), includingPropertiesForKeys: nil, options: .skipsHiddenFiles).count) ?? 0
    }
}
