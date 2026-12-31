import Foundation

/// The tools as the model is told about them, at the head of every request. ds4 reuses
/// what it has already read only while they stay the same, byte for byte.
extension ToolCall {
    /// Chats older than sessions keep the only tool they know.
    /// Nor do those older than the tools for files get them.
    static func schemas(light: Bool, sessions: Bool, files: Bool = false, search: Bool = false, doors: [DoorTool] = []) -> [[String: Any]] {
        [schema(light: light)] + (sessions ? [sessionSchema(light: light)] : []) + (files ? fileSchemas + (search ? [searchSchema] : []) : []) + doors.map(\.json)
    }

    private static var fileSchemas: [[String: Any]] {
        func tool(_ name: FileUse.Action, _ description: String, _ required: [String], _ properties: [String: Any]) -> [String: Any] {
            ["type": "function", "function": ["name": name.rawValue, "description": description,
                                              "parameters": ["type": "object", "required": required, "properties": properties] as [String: Any]] as [String: Any]]
        }
        let path: [String: Any] = ["type": "string", "description": "The file, from the folder of the project."]
        return [
            tool(.read, "Read a text file of the project, \(FilePage.usual) lines at a time. Each line comes after its number and a tab, which are not in the file.", ["path"], [
                "path": path,
                "from": ["type": "integer", "description": "The first line to read. 1 if left out."],
                "lines": ["type": "integer", "description": "How many lines, at most \(FilePage.most)."],
            ]),
            tool(.edit, "Change a text file of the project: replace the passage \"old\" with \"new\". \"old\" must be in the file exactly once, copied exactly, without the line numbers. Returns the lines as they are afterwards.", ["path", "old", "new"], [
                "path": path,
                "old": ["type": "string", "description": "The lines to replace, exactly as they are in the file, with enough of them to be there only once."],
                "new": ["type": "string", "description": "What takes their place. Empty to delete them."],
            ]),
            tool(.write, "Make a new text file in the project, with its folders. It does not replace a file that is already there: for that use \(FileUse.Action.edit.rawValue).", ["path", "content"], [
                "path": path,
                "content": ["type": "string", "description": "The whole text of the file."],
            ]),
        ]
    }

    private static var searchSchema: [String: Any] {
        ["type": "function", "function": [
            "name": FileUse.searchName,
            "description": "Find a text in the files of the project. Returns each line that holds it as file:number:line, at most \(FileScript.mostFound) of them. The text is looked for exactly as written, capitals included; it is not a pattern.",
            "parameters": ["type": "object", "required": ["query"], "properties": [
                "query": ["type": "string", "description": "The text to look for, on one line."],
                "path": ["type": "string", "description": "A folder or a file of the project to look in. The whole project if left out."],
            ] as [String: Any]] as [String: Any],
        ] as [String: Any]]
    }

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
