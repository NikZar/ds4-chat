import DwarfshellCore
import Foundation

/// Makes a VM of its own, changes its space for real, and deletes it. The one
/// of the projects is never touched, because what grows cannot shrink.
@MainActor func checkSpace(_ scripts: URL, _ check: @MainActor (String, Bool, String) -> Void) async {
    let vm = "ds4-test-space", p = "test-space", w = Workshop(vm: vm, scripts: scripts), setup = WorkshopSetup(w)
    func lima(_ a: String...) {
        let r = Process(); r.executableURL = URL(filePath: "/opt/homebrew/bin/limactl"); r.arguments = a
        r.standardInput = FileHandle.nullDevice; r.standardOutput = FileHandle.nullDevice; r.standardError = FileHandle.nullDevice
        try? r.run(); r.waitUntilExit()
    }
    do { _ = try await w.space(); check("no VM left from before", false, "delete \(vm) by hand"); return } catch is MissingVM {} catch { check("Lima answers", false, error.localizedDescription); return }
    defer { lima("delete", "--force", vm) }
    do {
        // Smaller than the real one, so that it can grow on a Mac with little room.
        lima("create", "--tty=false", "--name=\(vm)", "--cpus=4", "--memory=4", "--disk=18", "--containerd=none", "--mount-none", "template:ubuntu-26.04")
        try await w.prepare(p) { print("    \($0)") }
        await setup.refresh(p)
        _ = await w.run("echo kept > file", in: p, limit: 1000)
        let a = try await w.space()
        check("measured", a.memory != nil && a.disk != nil && a.programs != nil && a.size == SpaceSize(memory: 4, disk: 18, programs: 12), "\(a)")
        let start = ContinuousClock().now
        // Together, as the settings do: the programs grow right after the start.
        try await setup.hold { try await w.resize(to: SpaceSize(memory: 6, disk: 30, programs: 16)) { print("    \($0)") } }
        print("    restarted in \(ContinuousClock().now - start)")
        let ready = await setup.isReady(afterPreparing: p)
        check("the project comes back by itself", ready, "\(setup.state(p)) in \(ContinuousClock().now - start)")
        let b = try await w.space()
        check("everything grows", b.size == SpaceSize(memory: 6, disk: 30, programs: 16) && b.memory!.total - b.memory!.used > 4 << 30 && b.disk!.total - b.disk!.used > 20 << 30
              && b.programs!.total - b.programs!.used > a.programs!.total - a.programs!.used + 3 << 30, "\(b)")
        try await setup.hold { try await w.resize(to: SpaceSize(memory: 6, disk: 30, programs: 20)) { _ in } }
        check("programs grow without a restart", try await w.space().size.programs == 20, "")
        let r = await w.run("cat file", in: p, limit: 1000)
        check("the files are still there", r.output == "kept\n", r.output)
        let allowed = await w.run("curl -sS -m 20 -o /dev/null -w '%{http_code}' https://pypi.org/simple/pip/", in: p, limit: 1000)
        check("allowed sites still open", allowed.output == "200", allowed.output)
        // By address, because names are never found in a workshop.
        let net = await w.run("curl -sS -m 5 --noproxy '*' http://1.1.1.1", in: p, limit: 1000)
        check("still isolated", net.exitCode != 0, net.output)
    } catch { check("changing the space", false, error.localizedDescription) }
}
