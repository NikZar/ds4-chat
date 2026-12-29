import DwarfshellCore
import Foundation

/// Makes the project "test-delete" in the real VM, then deletes it.
@MainActor func checkDelete(_ w: Workshop, _ check: @MainActor (String, Bool, String) -> Void) async {
    let p = "test-delete"
    func problem(_ f: () async throws -> Void) async -> String? { do { try await f(); return nil } catch { return error.localizedDescription } }
    do {
        try await w.prepare(p) { _ in }
        // The agent's links lead out of the project, and must not be followed.
        let r = await w.run("mkdir -p a/b; echo x > a/b/f; ln -s / root; ln -s ../test-git other; sudo touch owned; ls | wc -l", in: p, limit: 1000)
        check("a project with files and links", r.output.trimmingCharacters(in: .whitespacesAndNewlines) == "4", r.output)
        _ = try await w.snapshot(p)
        _ = try await w.setSite("example.com", .read, in: p)
        let start = ContinuousClock().now
        try await w.delete(p)
        check("deleted", true, "in \(ContinuousClock().now - start)")
    } catch { check("deleted", false, error.localizedDescription) }
    let gone = await problem { try await w.check(p) }
    check("nothing is left to run in", gone?.contains("prepared") == true, gone ?? "still there")
    let again = await problem { try await w.delete(p) }
    check("deleting twice is harmless", again == nil, again ?? "")
    do {
        try await w.prepare(p) { _ in }
        let copies = try await w.snapshots(of: p), sites = try await w.sites(in: p)
        let files = await w.run("ls", in: p, limit: 1000)
        check("a new one with the same name starts from nothing", copies.isEmpty && !sites.contains { $0.host == "example.com" } && files.output.isEmpty, "\(copies) \(sites) \(files.output)")
        try await w.delete(p)
    } catch { check("a new one with the same name starts from nothing", false, error.localizedDescription) }
}
