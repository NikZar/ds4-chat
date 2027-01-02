import Foundation

/// When ds4 reads part of the model from the disk while it works, instead of keeping all of it in memory.
public enum DiskReading: String, CaseIterable, Sendable {
    case automatic, always, never

    /// By itself, only for a model that would leave less than 15% of the memory to everything else.
    /// The models that ds4 suggests for a Mac of 48, 64, 96 or 128 GB stay whole in memory.
    public static func isNeeded(bytes: Int, memory: Int) -> Bool { memory > 0 && Double(bytes) > Double(memory) * 0.85 }

    public func isOn(bytes: Int, memory: Int) -> Bool {
        switch self {
        case .automatic: Self.isNeeded(bytes: bytes, memory: memory)
        case .always: true
        case .never: false
        }
    }
}

/// The models in a folder, and the one that ds4 opens: as ds4 does, a link named "ds4flash.gguf" points to it.
public struct ModelLibrary: Sendable {
    public let folder: URL
    /// The folder is the app's own. In a ds4 of the user the app deletes nothing.
    public let isOwn: Bool

    public init(folder: URL, isOwn: Bool) { self.folder = folder; self.isOwn = isOwn }

    var link: URL { folder.appending(path: "ds4flash.gguf") }
    func place(_ f: ModelFile) -> URL { folder.appending(path: "gguf/\(f.name)") }

    /// The file that ds4 opens, or nil when it is not there.
    public var current: URL? {
        let f = link.resolvingSymlinksInPath()
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    /// Bytes of the model in use that must be in memory, when nothing more is left on the disk. 0 without a model.
    public var currentInMemory: Int { Self.inMemory(current) }

    /// The size of any file in the folder that must be in memory, as above.
    static func inMemory(_ f: URL?) -> Int { f.map { ModelDownloader.size($0) - ModelFacts.of($0).onDisk } ?? 0 }

    public func isInstalled(_ f: ModelFile) -> Bool { ModelDownloader.size(place(f)) == f.bytes }
    public func isCurrent(_ f: ModelFile) -> Bool { current.map { $0 == place(f).resolvingSymlinksInPath() } ?? false }

    /// From the next start of ds4. A file in the place of the link is a model of the user: it is never replaced.
    public func use(_ f: ModelFile) throws {
        let files = FileManager.default
        guard isInstalled(f) else { throw Problem(String(localized: "This model is not on the Mac any more. Download it again.")) }
        if let kind = try? files.attributesOfItem(atPath: link.path)[.type] as? FileAttributeType, kind != .typeSymbolicLink {
            throw Problem(String(localized: "“ds4flash.gguf” in the ds4 folder is a model and not a link. Move it elsewhere, then try again."))
        }
        // The new link takes the place of the old one in one step: there is always a model to open.
        let new = folder.appending(path: ".ds4flash-\(UUID().uuidString)")
        try files.createSymbolicLink(atPath: new.path, withDestinationPath: "gguf/\(f.name)")
        guard rename(new.path, link.path) == 0 else {
            try? files.removeItem(at: new)
            throw Problem(String(cString: strerror(errno)))
        }
    }

    /// The model, or what a stopped download left of it. Never the one in use.
    public func delete(_ f: ModelFile) throws {
        guard isOwn, !isCurrent(f) else { throw Problem(String(localized: "This model cannot be deleted from here.")) }
        for u in [place(f), ModelDownloader.part(f, in: folder)] where FileManager.default.fileExists(atPath: u.path) {
            try FileManager.default.removeItem(at: u)
        }
    }
}
