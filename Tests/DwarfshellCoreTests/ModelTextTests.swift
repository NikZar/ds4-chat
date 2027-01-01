import Foundation
import Testing
@testable import DwarfshellCore

/// What the model reads, word for word. The head of every request is built again
/// each time from these texts, and ds4 reuses what it has already read only while
/// they stay the same; a chat that has started also keeps reading its own first
/// version of them. So a change here is never a detail: `Tests/Pinned/model` holds
/// what the app writes today, and a test fails when it writes something else.
@Suite struct ModelTextTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    /// The time zone is the Mac's own, so the date is checked for its form only.
    private static func undated(_ prompt: String) -> String {
        prompt.replacing(#/session start: \d{4}-\d\d-\d\d \d\d:\d\d:\d\d \S+\. Use/#, with: "session start: <date>. Use")
    }

    @Test func theThreeSystemPrompts() throws {
        let chat = Conversation.defaultSystemPrompt(now: Self.start)
        #expect(chat.contains(#/session start: \d{4}-\d\d-\d\d \d\d:\d\d:\d\d \S+\. Use this only when date or time matters\.$/#))
        try Pinned.check(Self.undated(chat) + "\n", "model/system-chat.txt")
        try Pinned.check(Self.undated(Conversation.defaultSystemPrompt(project: "site", now: Self.start)) + "\n", "model/system-project.txt")
        try Pinned.check(Self.undated(Conversation.defaultSystemPrompt(project: "notes", folder: "/Users/someone/Notes", now: Self.start)) + "\n", "model/system-light.txt")
        // The chats that have the tools for files: the others keep the text above.
        try Pinned.check(Self.undated(Conversation.defaultSystemPrompt(project: "site", files: true, now: Self.start)) + "\n", "model/system-project-files.txt")
        try Pinned.check(Self.undated(Conversation.defaultSystemPrompt(project: "notes", folder: "/Users/someone/Notes", files: true, now: Self.start)) + "\n", "model/system-light-files.txt")
    }

    /// The chats of a light project whose folder moves find it in their prompt by the words around it.
    @Test func aMovedFolderIsFoundInThePrompt() {
        let old = Conversation.defaultSystemPrompt(project: "notes", folder: "/Users/someone/Notes", now: Self.start)
        let new = Conversation.defaultSystemPrompt(project: "notes", folder: "/Volumes/Disk/My Notes", now: Self.start)
        #expect(old != new && Conversation.systemPrompt(old, movedFrom: "/Users/someone/Notes", to: "/Volumes/Disk/My Notes") == new)
    }

    @Test func theToolsOfEveryKindOfChat() throws {
        let doors = try SavedFormatTests.chat().doorTools ?? []
        #expect(!doors.isEmpty)
        try Pinned.check(Pinned.tidy([
            "1 project": ToolCall.schemas(light: false, sessions: false),
            "2 project with sessions": ToolCall.schemas(light: false, sessions: true),
            "3 light project": ToolCall.schemas(light: true, sessions: false),
            "4 light project with sessions": ToolCall.schemas(light: true, sessions: true),
            "5 project with sessions and a service": ToolCall.schemas(light: false, sessions: true, doors: doors),
            "6 project with sessions and files": ToolCall.schemas(light: false, sessions: true, files: true),
            "7 light project with sessions, files and a service": ToolCall.schemas(light: true, sessions: true, files: true, doors: doors),
        ]), "model/tools.json")
    }

    /// A whole chat as the model gets it: the notes in place of the old messages, attached
    /// files and pictures, reasoning sent back, commands with their results, a correction,
    /// a reply stopped before its first word, a request that failed and a command without a result.
    @Test func aSavedChatAsTheModelReadsIt() throws {
        let c = try SavedFormatTests.chat(), wire = c.wireMessages()
        #expect(wire.count == 14 && wire.map(\.role).prefix(3) == ["system", "user", "user"])
        try Pinned.check(Pinned.tidy(wire.map(\.json)), "model/messages.json")
        // Up to a message, as when the chat is summarized: the same head.
        let head = c.wireMessages(upTo: 11)
        #expect(head == Array(wire.prefix(head.count)) && head.count == 6)
    }

    @Test @MainActor func theOtherTextsForTheModel() throws {
        let c = try SavedFormatTests.chat()
        var door = Door(id: "figma", title: "Figma", url: URL(string: "https://mcp.figma.com/mcp")!)
        door.actions = [DoorAction(name: "get_file", detail: "Returns a file.")]
        door.actions[0].isShown = true
        var other = door; other.id = "notion"; other.title = "Notion"
        var site = Site(host: "example.org", level: .read); site.subsites = true
        let sites = [site, Site(host: "pypi.org", level: .read), Site(host: "api.example.com", level: .send)]
        let request = try #require(c.messages.first { $0.recap != nil }?.id)
        let texts: [(String, String)] = [
            ("Asking for the notes that take the place of old messages", Compactor.prompt),
            ("The notes, as the model finds them", Compactor.wrap("- the notes")),
            ("The notes in the middle of a request", Compactor.wrap("- the notes", request: "Add a chart to the page.")),
            ("The same with the files used last, which only an experiment adds", Compactor.wrap("- the notes", files: FilePage.text("one\n", path: "a.txt", from: 1, lines: 1, room: .max), request: "Add a chart to the page.")),
            ("The notes with the files used last, which only an experiment adds", Compactor.wrap("- the notes", files: FilePage.text("one\ntwo\n", path: "a.txt", from: 1, lines: 2, room: .max))),
            ("After a reply that went in circles", LoopDetector.note),
            ("After a reply that came out empty", ReplyReader.emptyNote),
            ("To the model that tells the user what a request has led to", Recapper.instructions),
            ("What that model is given", Recapper.material(c, request: request, budget: 10_000) ?? "<nothing>"),
            ("The same with little room", Recapper.material(c, request: request, budget: 60) ?? "<nothing>"),
            ("Added to the system prompt of a chat with services", DoorTool.rules([door, other])),
            ("Sites: none chosen", Site.note([])),
            ("Sites: none chosen, light project", Site.note([], light: true)),
            ("Sites: some chosen", Site.note(sites)),
            ("Sites: some chosen, light project", Site.note(sites, light: true)),
            ("Sites: every site to read", Site.note(sites, mode: .read)),
            ("Sites: every site to read, none to send to", Site.note([site], mode: .read)),
            ("Sites: every site, also to send", Site.note(sites, mode: .open)),
            ("Sessions: none is on", Sessions(nil).note("site")),
            ("A project without the browser", AgentBrowser.missing),
        ]
        try Pinned.check(texts.map { "=== \($0.0) ===\n\($0.1)\n" }.joined(separator: "\n"), "model/notes.txt")
    }
}
