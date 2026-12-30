import Foundation

/// The tools as the model is told about them, at the head of every request. ds4 reuses
/// what it has already read only while they stay the same, byte for byte.
extension ToolCall {
    /// Chats older than sessions keep the only tool they know.
    static func schemas(light: Bool, sessions: Bool, doors: [DoorTool] = []) -> [[String: Any]] { [schema(light: light)] + (sessions ? [sessionSchema(light: light)] : []) + doors.map(\.json) }

    private static func sessionSchema(light: Bool) -> [String: Any] {
        ["type": "function", "function": [
            "name": sessionName,
            "description": "Start, read or stop a program that stays on after the reply, such as a development server or a watcher. Starting and reading return what is new in its output."
                + (light ? " A server must listen on 127.0.0.1, on the port in the variable PORT." : ""),
            "parameters": ["type": "object", "required": ["action", "name"], "properties": [
                "action": ["type": "string", "enum": ["start", "read", "stop"]],
                "name": ["type": "string", "description": "A short name for the session, such as \"web\"."],
                "command": ["type": "string", "description": "Only for start: the exact Bash command, which must not go to the background."],
            ]] as [String: Any],
        ] as [String: Any]]
    }

    static func schema(light: Bool) -> [String: Any] {
        ["type": "function", "function": [
            "name": name,
            "description": light ? "Run a Bash command on macOS, in the folder of the project. Returns the exit code and the output."
                : "Run a Bash command in the isolated Ubuntu workshop, in /project. Returns the exit code and the output.",
            "parameters": ["type": "object", "required": ["command"], "properties": [
                "command": ["type": "string", "description": "The exact Bash command to run."],
            ]] as [String: Any],
        ] as [String: Any]]
    }
}

extension DoorTool {
    var json: [String: Any] {
        ["type": "function", "function": ["name": name, "description": detail,
                                          "parameters": (try? JSONSerialization.jsonObject(with: Data(schema.utf8))) ?? ["type": "object"]] as [String: Any]]
    }
}
