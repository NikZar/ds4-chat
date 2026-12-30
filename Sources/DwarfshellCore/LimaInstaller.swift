import Foundation
import Observation

/// Installs the official Lima next to the app's data, for who does not have it.
/// Nothing else on the Mac changes, and deleting the folder removes it.
@MainActor @Observable
public final class LimaInstaller {
    public enum State: Equatable, Sendable { case idle, working, failed(String) }
    public private(set) var state = State.idle

    /// The release that this version of the app was tried with.
    static let release = ModelFile(name: "lima-2.3.2-Darwin-arm64.tar.gz", bytes: 53_190_364,
                                   sha256: "40fcf4757d218735382c25ac69b82eb6cff87e85f55eb476352372080d92cf51",
                                   url: URL(string: "https://github.com/lima-vm/lima/releases/download/v2.3.2/lima-2.3.2-Darwin-arm64.tar.gz")!)

    /// The official programs are built for macOS 26. Homebrew has them for older ones.
    public nonisolated static var isSupported: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 26, minorVersion: 0, patchVersion: 0)) }

    /// Homebrew's comes first: who has it keeps it up to date.
    public nonisolated static func places(in support: URL) -> [String] {
        ["/opt/homebrew/bin/limactl", support.appending(path: "Lima/bin/limactl").path]
    }

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let file: ModelFile
    @ObservationIgnored private let configuration: URLSessionConfiguration
    @ObservationIgnored private var work: Task<Void, Never>?

    public convenience init(support: URL) { self.init(folder: support.appending(path: "Lima"), file: Self.release, configuration: .ephemeral) }
    init(folder: URL, file: ModelFile, configuration: URLSessionConfiguration) { self.folder = folder; self.file = file; self.configuration = configuration }

    /// Who asks meanwhile waits for the same installation.
    public func install() async {
        if let work { return await work.value }
        state = .working
        let t = Task {
            do { try await run(); state = .idle } catch { state = .failed(error.localizedDescription) }
        }
        work = t
        await t.value
        work = nil
    }

    private func run() async throws {
        let files = FileManager.default, new = folder.deletingLastPathComponent().appending(path: "Lima.new")
        let archive = new.appending(path: file.name)
        try? files.removeItem(at: new)
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: new) }

        try await Transfer(file, archive, configuration) { _ in }.run()
        guard try await ModelDownloader.digest(of: archive) == file.sha256 else {
            throw ChatError(String(localized: "The downloaded file is damaged and was deleted. Download it again."))
        }
        let tar = await Subprocess("/usr/bin/tar", ["-xzf", archive.path, "-C", new.path]).finish(within: .seconds(120))
        try? files.removeItem(at: archive)
        // It must run here before it takes its place.
        let version = await Subprocess(new.appending(path: "bin/limactl").path, ["--version"]).finish(within: .seconds(60))
        guard tar.status == 0, version.status == 0 else { throw ChatError(String(localized: "Lima was downloaded, but it does not start on this Mac.")) }
        try? files.removeItem(at: folder)
        try files.moveItem(at: new, to: folder)
    }
}
