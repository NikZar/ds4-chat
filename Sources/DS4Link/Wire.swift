import Foundation

public enum Link {
    public static let version = 1
    public static let service = "_dwarfshell._tcp"
    /// Always the same, so that an address written by hand keeps working.
    public static let port: UInt16 = 47_474
    /// What the Mac accepts from a phone, and a phone from its Mac.
    static let largestRequest = 512 * 1024, largestMessage = 32 * 1024 * 1024
    public static let longestText = 64 * 1024
}

/// All that a phone can ask. What is not here cannot be done from a phone:
/// keys, the settings of the app, deleting, sending code. For the settings of a
/// project see `ProjectChange`.
public enum PhoneRequest: Codable, Sendable, Equatable {
    /// Only while the Mac shows the code.
    case pair(Enrollment)
    case hello(device: UUID, signature: Data)
    /// The chat on the phone's screen.
    case open(UUID?)
    case ask(Ask)
    case stop(UUID)
    case answer(Answer)
    /// To see the settings of a project.
    case settings(String)
    case change(Change)

    public struct Ask: Codable, Sendable, Equatable {
        /// The same when the phone tries again, so that nothing is asked twice.
        public var id: UUID
        /// Nil starts a new chat.
        public var chat: UUID?
        /// For a new chat, one of the projects the Mac has.
        public var project: String?
        public var text: String
        /// Only for a new chat: the first message fixes it.
        public var reasoning: Reasoning?
        /// True to wait for the end of the work under way. Otherwise the agent reads it before its
        /// next step. Nil from a phone from before, and a Mac from before does not read it.
        public var later: Bool?
        public init(id: UUID = UUID(), chat: UUID?, project: String? = nil, text: String, reasoning: Reasoning? = nil, later: Bool? = nil) {
            self.id = id; self.chat = chat; self.project = project; self.text = text; self.reasoning = reasoning; self.later = later
        }
    }

    /// Always made after Face ID, also when it makes the project safer.
    public struct Change: Codable, Sendable, Equatable {
        public var id: UUID
        public var project: String
        public var change: ProjectChange
        public var signature: Data
        public init(id: UUID = UUID(), project: String, change: ProjectChange, signature: Data) {
            self.id = id; self.project = project; self.change = change; self.signature = signature
        }
    }

    public struct Answer: Codable, Sendable, Equatable {
        public var question: UUID
        public var allows: Bool
        /// Made after Face ID. Needed only to allow.
        public var signature: Data?
        /// Only with a no to a command: what to do instead, which the agent reads right after.
        /// It never goes with a yes. A Mac from before does not read it.
        public var correction: String?
        public init(question: UUID, allows: Bool, signature: Data? = nil, correction: String? = nil) {
            self.question = question; self.allows = allows; self.signature = signature; self.correction = correction
        }
    }
}

public enum MacMessage: Codable, Sendable, Equatable {
    /// The first message: what the phone has to sign.
    case challenge(Data, mac: UUID, version: Int)
    case paired(Membership)
    case welcome
    case refused(Refusal)
    case state(MacState)
    case chat(ChatPage)
    case live(Live)
    /// The message with this id is in the chat.
    case received(UUID, chat: UUID)
    case rejected(UUID)
    /// Only to a phone that asked: one from before does not know these.
    case settings(ProjectPage)
    case changed(UUID, problem: ChangeProblem?)

    public enum Refusal: String, Codable, Sendable { case version, unknown, pairing }
}

/// What a phone keeps to come back.
public struct Membership: Codable, Sendable, Equatable {
    public var device: UUID
    public var key: Data
    public init(device: UUID, key: Data) { self.device = device; self.key = key }
}

public struct MacState: Codable, Sendable, Equatable {
    public enum Model: Codable, Sendable, Equatable { case off, loading, ready, failed(String) }
    public enum Activity: String, Codable, Sendable { case idle, reading, thinking, answering, compacting, confirming, saving, running, restoring }

    public struct Chat: Codable, Sendable, Equatable, Identifiable {
        public var id: UUID, title: String, project: String?, updatedAt: Date, reasoning: Reasoning?
        public init(id: UUID, title: String, project: String?, updatedAt: Date, reasoning: Reasoning? = nil) {
            self.id = id; self.title = title; self.project = project; self.updatedAt = updatedAt; self.reasoning = reasoning
        }
    }
    public struct Project: Codable, Sendable, Equatable, Identifiable {
        public var id: String, title: String, emoji: String?, color: String?
        /// "jelly:" and the name of an icon, instead of an emoji.
        public var icon: String?
        /// Pinned ones come first, in the user's order. Nil on a Mac from before.
        public var pinned: Bool?
        public init(id: String, title: String, emoji: String? = nil, color: String? = nil, icon: String? = nil, pinned: Bool? = nil) {
            self.id = id; self.title = title; self.emoji = emoji; self.color = color; self.icon = icon; self.pinned = pinned
        }
    }
    public struct Waiting: Codable, Sendable, Equatable, Identifiable {
        public var id: UUID, chat: UUID, text: String
        /// True when the agent reads it before its next step, false when it waits for the end of
        /// the work. Nil on a Mac from before.
        public var entersAtNextStep: Bool?
        public init(id: UUID, chat: UUID, text: String, entersAtNextStep: Bool? = nil) { self.id = id; self.chat = chat; self.text = text; self.entersAtNextStep = entersAtNextStep }
    }

    public var name = ""
    public var model = Model.off
    public var activity = Activity.idle
    /// The chat the model is working on.
    public var active: UUID?
    public var chats: [Chat] = []
    public var projects: [Project] = []
    public var waiting: [Waiting] = []
    public var question: MacQuestion?
    /// Where the Mac can be reached now, for the next time.
    public var hosts: [String] = []
    /// How new chats start. Nil on a Mac from before, which has no settings for a phone.
    public var newReasoning: Reasoning?
    /// The user in iCloud, only for this app, when the Mac sends notices there.
    public var cloudUser: String?
    /// The Mac reads `later` of a message and `correction` of an answer. Nil on a Mac from before.
    public var corrects: Bool?
    public init() {}
}

/// What the Mac is asking, exactly as it will be done.
public struct MacQuestion: Codable, Sendable, Equatable, Identifiable {
    public enum Subject: Codable, Sendable, Equatable {
        case command(String, warning: String?)
        case site(host: String, sends: Bool, method: String, path: String)
    }
    public var id: UUID
    /// Random and used once, so that an old approval is worth nothing.
    public var challenge: Data
    public var chat: UUID
    public var project: String
    public var subject: Subject
    public init(id: UUID = UUID(), challenge: Data = .random(32), chat: UUID, project: String, subject: Subject) {
        self.id = id; self.challenge = challenge; self.chat = chat; self.project = project; self.subject = subject
    }
}

public struct ChatMessage: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case user, model, command }
    public enum Outcome: String, Codable, Sendable { case finished, refused, stopped, timedOut, notRun }
    public var id: UUID
    public var kind: Kind
    /// For a command, its result.
    public var text: String
    public var files: [String] = []
    public var command: String?
    public var outcome: Outcome?
    public var exitCode: Int?
    public var error: String?
    public var interrupted = false
    public var truncated = false
    /// For a user's message: the agent read it while it worked. Nil on a Mac from before.
    public var correction: Bool?
    /// For a command: it did not start because of a correction. Its outcome is `notRun`, which a phone from before knows.
    public var skippedForCorrection: Bool?
    public init(id: UUID = UUID(), kind: Kind, text: String) { self.id = id; self.kind = kind; self.text = text }
}

/// The end of a chat. After the first time, only what is new.
public struct ChatPage: Codable, Sendable, Equatable {
    public var chat: UUID
    /// All the messages to show.
    public var order: [UUID]
    public var changed: [ChatMessage]
    /// Earlier messages are only on the Mac.
    public var hasEarlier: Bool
    public init(chat: UUID, order: [UUID], changed: [ChatMessage], hasEarlier: Bool) {
        self.chat = chat; self.order = order; self.changed = changed; self.hasEarlier = hasEarlier
    }
}

/// The reply that is being written.
public struct Live: Codable, Sendable, Equatable {
    public var chat: UUID
    public var text: String
    public init(chat: UUID, text: String) { self.chat = chat; self.text = text }
}

public enum VisibleText {
    /// Shows characters that could make a command look different from what it is.
    public static func of(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u.properties.generalCategory {
            case .control where u != "\n" && u != "\t", .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned:
                out += "⟨U+\(String(u.value, radix: 16, uppercase: true))⟩"
            case .spaceSeparator where u != " ":
                out += "⟨U+\(String(u.value, radix: 16, uppercase: true))⟩"
            default: out.unicodeScalars.append(u)
            }
        }
        return out
    }
}
