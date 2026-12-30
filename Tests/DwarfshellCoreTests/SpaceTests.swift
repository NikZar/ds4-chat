import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct SpaceTests {
    private let gib = 1 << 30

    private func space(disk: Int = 30, diskFree: Int = 23, programsFree: Int = 10, macFree: Int = 41, occupied: Int = 6) -> Space {
        var s = Space(size: SpaceSize(memory: 4, disk: disk, programs: 12), isOn: true, occupied: occupied * gib, macFree: macFree * gib, macMemory: 48 * gib)
        s.memory = .init(free: 2 * gib, total: 4 * gib)
        s.disk = .init(free: diskFree * gib, total: disk * gib)
        s.programs = .init(free: programsFree * gib, total: 12 * gib)
        return s
    }

    @Test func theFullestLeads() {
        #expect(space().fullest == 0.5)
        #expect(space(diskFree: 3).fullest == 0.9 && !space(diskFree: 3).savesNoVersions)
        #expect(space(diskFree: 2).savesNoVersions)
        // The Mac's disk never changes the ring.
        #expect(space(macFree: 1).fullest == 0.5 && space(macFree: 1).macIsLow)
        #expect(Space.Use(free: 9, total: 4).share == 0 && Space.Use(free: 0, total: 0).share == 0)
    }

    @Test func offersOnlyWhatFits() {
        let s = space()
        #expect(s.memoryChoices == [4, 6, 8, 12, 16, 24])
        // 6 taken and 41 free, 5 of which stay to the Mac.
        #expect(s.diskChoices == [30, 40])
        #expect(space(macFree: 2).diskChoices == [30])
        // 2 used and 23 free, 3 of which stay to the versions.
        #expect(s.programChoices(disk: 30) == [12, 16, 20] && s.programChoices(disk: 40) == [12, 16, 20, 30])
        #expect(s.allows(SpaceSize(memory: 8, disk: 40, programs: 30)) && s.allows(s.size))
        for bad in [SpaceSize(memory: 4, disk: 20, programs: 12), SpaceSize(memory: 4, disk: 400, programs: 12), SpaceSize(memory: 40, disk: 30, programs: 12),
                    SpaceSize(memory: 4, disk: 30, programs: 5), SpaceSize(memory: 4, disk: 30, programs: 30)] { #expect(!s.allows(bad), "\(bad)") }
        #expect(!s.leavesLittle(memory: 4, model: 34 * gib) && s.leavesLittle(memory: 8, model: 34 * gib) && !s.leavesLittle(memory: 16, model: 0))
    }

    @Test func limitsMatchTheCopies() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../workshop/copies.py").standardized
        let m = try #require(String(contentsOf: file, encoding: .utf8).firstMatch(of: #/LIMIT, KEEP, TOTAL, FREE = 1 << 30, (\d+), \d+ << 30, (\d+) << 30/#))
        #expect(Int(m.1) == Space.versionsKept && Int(m.2)! << 30 == Space.forVersions)
    }

    /// Keeps the VM's state in files, and a list of what it was asked.
    private static let fake = #"""
        #!/bin/bash
        d=$(dirname "$0")
        case "$1" in
            list) cat "$d/other"; echo "dwarfshell-linux $(cat "$d/status") $(cat "$d/memory") $(cat "$d/disk") $d"; exit ;;
            shell) case "$*" in
                *"python3 -I -") cat >/dev/null; cat "$d/use"; exit ;;
                esac ;;
            stop) [ -e "$d/stuck" ] || echo Stopped > "$d/status" ;;
            start) echo Running > "$d/status" ;;
        esac
        echo "$*" >> "$d/asked"
        [ ! -e "$d/fails-$1" ]
        """#

    private func make(_ files: [String: String] = [:]) throws -> (Workshop, () -> [String]) {
        let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let use = #"{"memoryFree": \#(2 * gib), "diskFree": \#(23 * gib), "programs": {"size": \#(12 * gib), "free": \#(10 * gib)}, "copies": {"a": 3}}"#
        for (n, t) in ["limactl": Self.fake, "status": "Running", "memory": "\(4 * gib)", "disk": "\(30 * gib)", "other": "lab2 Stopped 1 1 /x\n", "use": use, "usage.py": "#"].merging(files, uniquingKeysWith: { $1 }) {
            try t.write(to: d.appending(path: n), atomically: true, encoding: .utf8)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.appending(path: "limactl").path)
        return (Workshop(limactl: d.appending(path: "limactl").path, scripts: d), {
            ((try? String(contentsOf: d.appending(path: "asked"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        })
    }

    @Test func measuresWithoutStartingAnything() async throws {
        let (w, asked) = try make()
        let s = try await w.space()
        #expect(s.size == SpaceSize(memory: 4, disk: 30, programs: 12) && s.versions == ["a": 3] && s.memory?.used == 2 * gib)
        let (off, askedOff) = try make(["status": "Stopped"])
        let o = try await off.space()
        #expect(!o.isOn && o.size == SpaceSize(memory: 4, disk: 30, programs: nil) && o.fullest == nil)
        #expect(asked().isEmpty && askedOff().isEmpty)
        await #expect(throws: (any Error).self) { try await make(["use": "oops"]).0.space() }
    }

    @Test func restartsOnlyWhenNeeded() async throws {
        let edit = "edit --tty=false --memory=6 --disk=30 dwarfshell-linux", stop = "stop --tty=false dwarfshell-linux", start = "start --tty=false dwarfshell-linux"
        let (w, asked) = try make()
        try await w.resize(to: SpaceSize(memory: 6, disk: 30, programs: 12)) { _ in }
        #expect(asked() == [stop, edit, start])

        let (w2, asked2) = try make()
        try await w2.resize(to: SpaceSize(memory: 4, disk: 30, programs: 16)) { _ in }
        #expect(asked2() == ["shell --start=false --workdir / dwarfshell-linux sudo -n /snap/bin/lxc storage set workshop size=16GiB"])

        // A VM that was off stays off.
        let (w3, asked3) = try make(["status": "Stopped"])
        try await w3.resize(to: SpaceSize(memory: 6, disk: 30, programs: nil)) { _ in }
        #expect(asked3() == [edit])
    }

    @Test func aFailureLeavesTheVMAsItWas() async throws {
        let new = SpaceSize(memory: 6, disk: 30, programs: 12)
        // Refused by Lima: it goes back on.
        let (w, asked) = try make(["fails-edit": ""])
        await #expect(throws: ChatError.self) { try await w.resize(to: new) { _ in } }
        #expect(asked().count == 3 && asked().last?.hasPrefix("start") == true)
        // It does not stop: never forced, never changed.
        let (w2, asked2) = try make(["stuck": ""])
        await #expect(throws: ChatError.self) { try await w2.resize(to: new) { _ in } }
        #expect(asked2() == ["stop --tty=false dwarfshell-linux"])
        // A choice that cannot be undone, or does not fit, asks for nothing.
        let (w3, asked3) = try make()
        await #expect(throws: ChatError.self) { try await w3.resize(to: SpaceSize(memory: 4, disk: 20, programs: 12)) { _ in } }
        #expect(asked3().isEmpty)
    }
}
