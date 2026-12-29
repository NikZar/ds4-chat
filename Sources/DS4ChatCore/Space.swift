import Foundation
import Observation

/// Room for the projects, in GiB, as the user chooses it.
public struct SpaceSize: Sendable, Equatable {
    public var memory: Int
    public var disk: Int
    /// The image with the programs of every workshop. It lies on the disk.
    /// Nil when only the VM could tell, and it is off.
    public var programs: Int?
    public init(memory: Int, disk: Int, programs: Int?) { self.memory = memory; self.disk = disk; self.programs = programs }
}

/// The VM's memory and disks, read again every time: nothing is remembered.
public struct Space: Sendable, Equatable {
    public struct Use: Sendable, Equatable {
        public var used: Int
        public var total: Int
        public var share: Double { total > 0 ? min(Double(used) / Double(total), 1) : 0 }
        public init(free: Int, total: Int) { used = max(0, total - free); self.total = total }
    }
    static let gib = 1 << 30
    /// The same as in copies.py: with less, no version is saved.
    public static let forVersions = 3 * gib
    public static let versionsKept = 20
    /// Left to the Mac, however much the VM could grow.
    static let forTheMac = 5 * gib
    /// Above this the indicator turns orange.
    public static let high = 0.85

    public var size: SpaceSize
    public var isOn: Bool
    /// What the VM's disk already takes on the Mac. It grows only when used.
    public var occupied: Int
    public var macFree: Int
    public var macMemory: Int
    public var memory: Use?
    public var disk: Use?
    public var programs: Use?
    /// Saved versions, by project.
    public var versions: [String: Int] = [:]

    public init(size: SpaceSize, isOn: Bool, occupied: Int, macFree: Int, macMemory: Int) {
        self.size = size; self.isOn = isOn; self.occupied = occupied; self.macFree = macFree; self.macMemory = macMemory
    }

    /// The fullest of the three. The Mac's disk has a notice of its own.
    public var fullest: Double? { [memory, disk, programs].compactMap(\.?.share).max() }
    public var savesNoVersions: Bool { disk.map { $0.total - $0.used < Self.forVersions } ?? false }
    public var macIsLow: Bool { macFree < 10 * Self.gib }

    // MARK: What can be chosen

    /// Memory can also go back down.
    public var memoryChoices: [Int] {
        let most = macMemory / Self.gib / 2
        return Set([4, 6, 8, 12, 16, 24, 32].filter { $0 <= most } + [size.memory]).sorted()
    }

    /// Never smaller, and never more than the Mac could hold if it filled up.
    public var diskChoices: [Int] {
        let most = (occupied + macFree - Self.forTheMac) / Self.gib
        return [size.disk] + [30, 40, 50, 60, 80, 100, 150, 200, 300, 400].filter { $0 > size.disk && $0 <= most }
    }

    /// Never smaller. A full image must still leave room for the versions.
    public func programChoices(disk chosen: Int) -> [Int] {
        guard let now = size.programs, let disk, let programs else { return [] }
        let free = disk.total - disk.used + (chosen - size.disk) * Self.gib
        let most = (programs.used + free - Self.forVersions) / Self.gib
        return [now] + [12, 16, 20, 30, 40, 60, 80, 100].filter { $0 > now && $0 <= most }
    }

    public func allows(_ new: SpaceSize) -> Bool {
        memoryChoices.contains(new.memory) && diskChoices.contains(new.disk)
            && (new.programs == size.programs || new.programs.map(programChoices(disk: new.disk).contains) == true)
    }

    /// The model and macOS need the rest of the memory.
    public func leavesLittle(memory chosen: Int, model: Int) -> Bool { model > 0 && macMemory - chosen * Self.gib - model < 8 * Self.gib }
}

extension Workshop {
    /// Never starts the VM. Throws `MissingVM` when there is none.
    public func space() async throws -> Space {
        guard FileManager.default.isExecutableFile(atPath: limactl) else { throw ChatError("Lima is not installed (\(limactl) is missing)") }
        let list = await Subprocess(limactl, ["list", "--format", "{{.Name}} {{.Status}} {{.Memory}} {{.Disk}} {{.Dir}}"]).finish(within: .seconds(15))
        guard list.status == 0 else { throw ChatError("Lima does not answer") }
        let rows = list.output.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 4).map(String.init) }
        guard let row = rows.first(where: { $0.first == vm }) else { throw MissingVM(name: vm) }
        guard row.count == 5, let memory = Int(row[2]), let disk = Int(row[3]) else { throw ChatError("Lima does not answer") }
        let image = URL(filePath: row[4]).appending(path: "disk")
        let occupied = try? image.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize
        let free = try? URL(filePath: row[4]).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        var s = Space(size: SpaceSize(memory: memory / Space.gib, disk: disk / Space.gib, programs: nil), isOn: row[1] == "Running",
                      occupied: occupied ?? 0, macFree: free ?? 0, macMemory: Int(ProcessInfo.processInfo.physicalMemory))
        guard s.isOn else { return s }
        struct Answer: Decodable {
            struct Programs: Decodable { var size: Int; var free: Int }
            var memoryFree: Int; var diskFree: Int; var programs: Programs?; var copies: [String: Int]
        }
        let script = try Data(contentsOf: scripts.appending(path: "usage.py"))
        let r = await Subprocess(limactl, inVM + ["python3", "-I", "-"], input: script).finish(within: .seconds(30))
        guard r.status == 0, let line = r.output.split(separator: "\n").last,
              let a = try? JSONDecoder().decode(Answer.self, from: Data(line.utf8)) else { throw ChatError("The virtual machine \(vm) does not answer") }
        s.memory = .init(free: a.memoryFree, total: memory)
        s.disk = .init(free: a.diskFree, total: disk)
        if let p = a.programs { s.programs = .init(free: p.free, total: p.size); s.size.programs = p.size / Space.gib }
        s.versions = a.copies
        return s
    }

    /// Waits a moment for what the app is doing in the VM: commands, copies of
    /// files, checks. False when something is still running.
    public static func isQuiet(within d: Duration = .seconds(8)) async -> Bool {
        let clock = ContinuousClock(), end = clock.now + d
        while Subprocess.isInsideVM {
            if clock.now > end { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    public enum ResizeStep: Sendable { case stopping, changing, starting }

    /// Memory and disk need the VM off: if it was on, it is started again even
    /// when the change fails. It is never forced to stop.
    public func resize(to new: SpaceSize, progress: @escaping @Sendable (ResizeStep) -> Void) async throws {
        let now = try await space()
        guard now.allows(new) else { throw ChatError("There is no longer enough room for this choice: try again") }
        if new.memory != now.size.memory || new.disk != now.size.disk {
            if now.isOn {
                progress(.stopping)
                let r = await Subprocess(limactl, ["stop", "--tty=false", vm]).finish(within: .seconds(240))
                guard r.status == 0, try await !space().isOn else { throw ChatError("The virtual machine does not stop: nothing has changed") }
            }
            progress(.changing)
            let edit = await Subprocess(limactl, ["edit", "--tty=false", "--memory=\(new.memory)", "--disk=\(new.disk)", vm]).finish(within: .seconds(60))
            if now.isOn {
                progress(.starting)
                let r = await Subprocess(limactl, ["start", "--tty=false", vm]).finish(within: .seconds(660))
                guard r.status == 0 else { throw ChatError("The virtual machine does not start again. Try “Prepare the environment” in a project") }
            }
            guard edit.status == 0 else { throw ChatError("Lima did not accept the change: nothing has changed") }
        }
        if let p = new.programs, p != now.size.programs {
            progress(.changing)
            let r = await Subprocess(limactl, inVM + ["sudo", "-n", "/snap/bin/lxc", "storage", "set", "workshop", "size=\(p)GiB"]).finish(within: .seconds(120))
            guard r.status == 0 else { throw ChatError("The space for programs did not grow") }
        }
    }
}

/// What the window shows about the room for the projects.
@MainActor @Observable
public final class SpaceMonitor {
    public private(set) var space: Space?
    public private(set) var isMissing = false
    public private(set) var problem: String?
    /// What a change is doing now.
    public private(set) var step: Workshop.ResizeStep?
    @ObservationIgnored private let workshop: Workshop
    @ObservationIgnored private var measuring: Task<Void, Never>?

    public init(_ w: Workshop) { workshop = w }

    /// Takes about a second. Who asks meanwhile gets the same answer.
    public func measure() async {
        if step != nil { return }
        if let measuring { return await measuring.value }
        let t = Task {
            do { space = try await workshop.space(); problem = nil; isMissing = false } catch {
                isMissing = error is MissingVM
                problem = isMissing ? nil : error.localizedDescription
                space = nil
            }
        }
        measuring = t
        await t.value
        measuring = nil
    }

    public func resize(to new: SpaceSize) async throws {
        guard step == nil else { return }
        step = .changing
        defer { step = nil }
        try await workshop.resize(to: new) { s in Task { @MainActor in if self.step != nil { self.step = s } } }
    }
}
