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

/// The models that the app can download, one version of each except Nano. The names are those of the
/// download script of ds4.
public enum ModelVersion: String, CaseIterable, Sendable {
    case small = "mistral5-nano-tq2", balanced = "mistral5-nano-balanced", best = "mistral5-nano-best"
    case qwen4 = "qwen4-35b-q4k", deepseek4 = "ds4f-q2", glm = "glm53-q2", mistralFlash = "mistral5-flash-tq2", deepseek41 = "ds41f-tq2"

    /// GiB of the file, rounded up.
    public var size: Int { (file.bytes + SetupStatus.gib - 1) / SetupStatus.gib }

    /// Bytes that must be in memory, when nothing more is left on the disk. As `ModelFacts` reads them in the file.
    public var inMemory: Int {
        switch self {
        case .qwen4: file.bytes - 40_960_917_504
        case .deepseek41: file.bytes - 202_758_032_400
        default: file.bytes
        }
    }

    /// GB of memory of the Macs that the guide of ds4 names for it. Nil for the one tried on 48 GB, which has less.
    public var suitsMemory: Int? {
        switch self {
        case .small: nil
        case .balanced, .qwen4: 64
        case .deepseek4: 96
        case .best, .glm, .mistralFlash, .deepseek41: 128
        }
    }

    /// Seen at work by who makes the app. Only these, for now.
    public var isTested: Bool { self == .small }

    /// Always a Nano: the others wait to be tried.
    public static func suggested(memory: Int) -> Self {
        switch memory / SetupStatus.gib {
        case 128...: .best
        case 64...: .balanced
        default: .small
        }
    }
}
