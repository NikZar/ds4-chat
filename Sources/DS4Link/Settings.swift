import Foundation

/// How much a chat reasons. The same names as on the Mac.
public enum Reasoning: String, Codable, Sendable, CaseIterable { case low, high, max }

/// The settings of a project that a phone may see. No keys, no repository.
public struct ProjectPage: Codable, Sendable, Equatable {
    public enum Web: String, Codable, Sendable, CaseIterable { case chosen, read, open }
    public struct Site: Codable, Sendable, Equatable, Identifiable {
        public var host: String, sends: Bool
        public var id: String { host }
        public init(host: String, sends: Bool) { self.host = host; self.sends = sends }
    }
    public var project: String
    /// Random and used once: a change must be signed over the page it was made on.
    public var challenge: Data
    public var asksEverything: Bool
    /// Nil while the project's environment is off: the guardian in it keeps these.
    public var web: Web?
    public var sites: [Site] = []
    public init(project: String, challenge: Data = .random(32), asksEverything: Bool, web: Web? = nil, sites: [Site] = []) {
        self.project = project; self.challenge = challenge; self.asksEverything = asksEverything; self.web = web; self.sites = sites
    }
}

/// All that a phone can change in a project. Opening the whole web, letting a
/// site receive data, keys, repository and deleting are not here on purpose.
public enum ProjectChange: Codable, Sendable, Equatable {
    case asksEverything(Bool)
    case web(ProjectPage.Web)
    /// Only to read.
    case allow(String)
    case remove(String)

    /// Checked on the Mac too, whatever the phone shows.
    public var isAllowed: Bool {
        switch self {
        case .asksEverything: true
        case .web(let w): w != .open
        case .allow(let h), .remove(let h): SiteName.from(h) == h
        }
    }

    var parts: [Data] {
        let (kind, value): (String, String) = switch self {
        case .asksEverything(let b): ("confirmations", b ? "always" : "borders")
        case .web(let w): ("web", w.rawValue)
        case .allow(let h): ("allow to read", h)
        case .remove(let h): ("remove", h)
        }
        return [Data(kind.utf8), Data(value.utf8)]
    }
}

public enum ChangeProblem: String, Codable, Sendable {
    /// The signature or the page is not good any more.
    case refused
    /// Blocked by the user on the Mac.
    case blocked
    /// On the public list of dangerous sites.
    case dangerous
    /// The project's environment did not answer.
    case unavailable
}

public enum SiteName {
    /// The host in what the user typed or pasted, or nil if it cannot be a public site.
    public static func from(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let h = URL(string: t.contains("://") ? t : "https://" + t)?.host()?.lowercased(),
              h.count <= 253, h.wholeMatch(of: #/([a-z0-9_]([a-z0-9_\-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9\-]*[a-z0-9]/#) != nil else { return nil }
        return h
    }
}
