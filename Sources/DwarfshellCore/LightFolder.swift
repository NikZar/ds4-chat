import Foundation

/// Which folders of the Mac may become a light project. Its agent can read,
/// change and delete everything in there.
public struct LightFolder: Sendable, Equatable {
    /// The real path, without links.
    public let path: String
    /// Files and folders at its top, without the hidden ones.
    public let items: Int
    /// macOS asks the user before an app reads here.
    public let isGuarded: Bool

    /// `kept` are places the app itself depends on, `others` the folders of the other light projects.
    public init(_ url: URL, userHome: URL = .homeDirectory, kept: [URL] = [], others: [String] = []) throws {
        guard let p = RealPath.of(url), (try? URL(filePath: p).resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
            throw ChatError("The folder is not there, or macOS does not let Dwarfshell read it")
        }
        guard let home = RealPath.of(userHome) else { throw ChatError("The folder is not there, or macOS does not let Dwarfshell read it") }
        let parts = p.lowercased().split(separator: "/").map(String.init), own = home.lowercased().split(separator: "/").map(String.init)
        if parts.starts(with: own) {
            let rest = Array(parts.dropFirst(own.count))
            // The user's own places, whole. A folder inside them is fine.
            if rest.isEmpty || rest.count == 1 && ["desktop", "documents", "downloads", "library", "movies", "music", "pictures", "public", "applications"].contains(rest[0]) {
                throw ChatError("This folder is too wide: choose or create one inside it")
            }
            // Settings, keys and what starts by itself: a way out of the fence.
            if rest[0].hasPrefix(".") || rest[0] == "applications" || rest[0] == "library" && !["mobile documents", "cloudstorage"].contains(rest[1]) || rest[0] == "library" && rest.count < 4 {
                throw ChatError("macOS and your apps keep their settings here: choose another folder")
            }
        } else {
            let shared = parts.first == "users" && parts.dropFirst().first == "shared", disk = parts.first == "volumes"
            guard shared || disk else { throw ChatError("This folder belongs to macOS or to somebody else: choose one of yours") }
            guard parts.count > 2 else { throw ChatError("This folder is too wide: choose or create one inside it") }
        }
        func overlaps(_ a: String) -> Bool {
            let o = a.lowercased().split(separator: "/").map(String.init)
            return o.starts(with: parts) || parts.starts(with: o)
        }
        if kept.contains(where: { overlaps(RealPath.of($0) ?? $0.path) }) { throw ChatError("Dwarfshell itself, or its model, is in this folder: choose another one") }
        if others.contains(where: overlaps) { throw ChatError("Another light project already uses this folder, or one inside it") }
        guard access(p, W_OK) == 0 else { throw ChatError("Dwarfshell cannot write in this folder") }
        path = p
        let rest = parts.starts(with: own) ? Array(parts.dropFirst(own.count)) : []
        isGuarded = parts.first == "volumes" || ["desktop", "documents", "downloads", "library"].contains(rest.first ?? "")
        items = (try? FileManager.default.contentsOfDirectory(at: URL(filePath: p), includingPropertiesForKeys: nil, options: .skipsHiddenFiles).count) ?? 0
    }
}
