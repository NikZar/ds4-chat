import DS4Link
import Foundation

/// A copy of a project's files, kept outside its workshop.
public struct Snapshot: Decodable, Identifiable, Sendable, Equatable {
    public var id: String
    public var bytes: Int
    public var date: Date { Date(timeIntervalSince1970: (Double(id.prefix(13)) ?? 0) / 1000) }
}

extension Workshop {
    /// Returns the last copy when nothing changed since.
    public func snapshot(_ project: String) async throws -> String {
        struct A: Decodable { var id: String }
        return try await copies(A.self, "create", project).id
    }

    /// Newest first.
    public func snapshots(of project: String) async throws -> [Snapshot] {
        struct A: Decodable { var copies: [Snapshot] }
        return try await copies(A.self, "list", project).copies.reversed()
    }

    /// Puts the files back. Returns the copy made just before, to undo this too.
    public func restore(_ id: String, in project: String) async throws -> String {
        struct A: Decodable { var id: String }
        return try await copies(A.self, "restore", project, [id]).id
    }

    func copies<T: Decodable>(_: T.Type, _ op: String, _ project: String, _ more: [String] = []) async throws -> T {
        _ = try await folder(of: project)
        let script = try Data(contentsOf: scripts.appending(path: "copies.py"))
        let r = await Subprocess(limactl, inVM + ["python3", "-I", "-", op, project] + more, input: script).finish(within: .seconds(400))
        let last = r.output.split(separator: "\n").last.map(String.init) ?? ""
        guard r.status == 0 else { throw ChatError("Safety copy: \(ScriptText.shown(VisibleText.of(String(last.prefix(200)))))") }
        return try JSONDecoder().decode(T.self, from: Data(last.utf8))
    }
}
