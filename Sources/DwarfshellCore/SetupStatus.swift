import Foundation

/// What the app needs and what this Mac already has. It only looks: the user installs.
public struct SetupStatus: Equatable, Sendable {
    public enum Engine: Sendable { case missing, source, ready }
    public static let gib = 1_073_741_824

    public var memory = 0
    public var freeDisk = 0
    public var engine = Engine.missing
    /// Bytes of the model that ds4 opens by default, or 0.
    public var model = 0
    public var hasLima = false

    public init() {}

    /// Chats need nothing more. Projects also need Lima.
    public var canChat: Bool { engine == .ready && model > 0 }

    public static func read(folder: URL?, model: URL? = nil, limactl: String) -> Self {
        let files = FileManager.default
        var s = Self()
        s.memory = Int(ProcessInfo.processInfo.physicalMemory)
        s.freeDisk = Int((try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0)
        s.hasLima = files.isExecutableFile(atPath: limactl)
        guard let folder else { return s }
        if files.isExecutableFile(atPath: folder.appending(path: "ds4-server").path) { s.engine = .ready }
        else if files.fileExists(atPath: folder.appending(path: "ds4_server.c").path) { s.engine = .source }
        s.model = modelBytes(in: model ?? folder)
        return s
    }

    /// The download makes this link only at the end, so half a model does not count.
    public static func modelBytes(in folder: URL) -> Int {
        let f = folder.appending(path: "ds4flash.gguf").resolvingSymlinksInPath()
        // Of a broken link, macOS would give the size of the link itself.
        guard FileManager.default.fileExists(atPath: f.path) else { return 0 }
        return (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// A path as one word for the shell.
    public static func quoted(_ path: String) -> String {
        path.wholeMatch(of: #/[A-Za-z0-9_\/.\-]+/#) != nil ? path : "'" + path.replacing("'", with: #"'\''"#) + "'"
    }
}

/// The versions of Mistral 5 Nano that the README suggests, with the sizes that ds4 gives.
public enum ModelVersion: String, CaseIterable, Sendable {
    case small = "mistral5-nano-tq2", balanced = "mistral5-nano-balanced", best = "mistral5-nano-best"

    /// GiB of the file, rounded up.
    public var size: Int {
        switch self {
        case .small: 34
        case .balanced: 46
        case .best: 55
        }
    }

    public static func suggested(memory: Int) -> Self {
        switch memory / SetupStatus.gib {
        case 128...: .best
        case 64...: .balanced
        default: .small
        }
    }
}
