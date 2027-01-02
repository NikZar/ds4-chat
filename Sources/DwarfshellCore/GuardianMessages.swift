import Foundation

/// What the app asks of control.py, the door of the guardian in the VM: one line of
/// JSON for each request. The names are the ones the script reads, and a VM prepared by
/// another version of the app reads them too: none of them may change here alone.
enum GuardianRequest {
    case list
    /// For every project, whatever the project it is asked from.
    case block(host: String, on: Bool)
    /// Without a level the site leaves the list. Without a word about the subsites, they stay as they are.
    /// `trust` goes only with a site the user adds by hand: true adds it although the public list calls it dangerous.
    case set(host: String, level: Site.Level?, subsites: Bool? = nil, trust: Bool? = nil)
    case web(WebMode)
    /// The browser has gone off.
    case closed
    case answer(SiteRequest, SiteRequest.Answer)
    /// What the project reached, and what it was refused.
    case log
    /// Stays open while a command runs: the guardian asks through it. Each key travels with what the command sees in its place.
    case listen(command: String, browser: Bool, keys: [Key])

    struct Key: Encodable { var host, placeholder, value, header: String }

    private enum Name: String, CodingKey { case op, project, host, on, level, subsites, trust, web, choice, page, command, browser, keys }

    private struct Line: Encodable {
        let request: GuardianRequest, project: String

        func encode(to e: Encoder) throws {
            var c = e.container(keyedBy: Name.self)
            try c.encode(project, forKey: .project)
            switch request {
            case .list: try c.encode("list", forKey: .op)
            case .block(let host, let on):
                try c.encode("block", forKey: .op)
                try c.encode(host, forKey: .host)
                try c.encode(on, forKey: .on)
            case .set(let host, let level, let subsites, let trust):
                try c.encode("set", forKey: .op)
                try c.encode(host, forKey: .host)
                // Said also when there is none: that is how a site is taken away.
                if let level { try c.encode(level.rawValue, forKey: .level) } else { try c.encodeNil(forKey: .level) }
                try c.encodeIfPresent(subsites, forKey: .subsites)
                try c.encodeIfPresent(trust, forKey: .trust)
            case .web(let mode):
                try c.encode("web", forKey: .op)
                try c.encode(mode.rawValue, forKey: .web)
            case .closed: try c.encode("closed", forKey: .op)
            case .answer(let r, let a):
                try c.encode("answer", forKey: .op)
                try c.encode(r.host, forKey: .host)
                try c.encode(r.level.rawValue, forKey: .level)
                try c.encode(a.rawValue, forKey: .choice)
                try c.encode(r.page != nil, forKey: .page)
            case .log: try c.encode("log", forKey: .op)
            case .listen(let command, let browser, let keys):
                try c.encode("listen", forKey: .op)
                try c.encode(command, forKey: .command)
                try c.encode(browser, forKey: .browser)
                try c.encode(keys, forKey: .keys)
            }
        }
    }

    /// The line to send, with its end.
    func line(for project: String) throws -> Data { try JSONEncoder().encode(Line(request: self, project: project)) + Data("\n".utf8) }
}

/// What control.py answers about the web of a project. Only the sites must be there: what
/// an older guardian does not say, or says in another way, has its usual value.
struct GuardianReply: Decodable {
    let rules: WebRules

    private enum Name: String, CodingKey { case sites, subsites, web, blocked, dangerous, updated, refused }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Name.self)
        let all = try c.decode([String: String].self, forKey: .sites)
        let subsites = (try? c.decode([String: Bool].self, forKey: .subsites)) ?? [:]
        var r = WebRules(mode: (try? c.decode(String.self, forKey: .web)).flatMap(WebMode.init) ?? .chosen,
                         sites: all.compactMap { h, l in Site.Level(rawValue: l).map { Site(host: h, level: $0, subsites: subsites[h]) } }.sorted { $0.host < $1.host })
        r.blocked = (try? c.decode([String].self, forKey: .blocked)) ?? []
        r.dangerous = (try? c.decode(Int.self, forKey: .dangerous)) ?? 0
        r.updated = (try? c.decode(Double.self, forKey: .updated)).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        r.refused = (try? c.decode(String.self, forKey: .refused)).flatMap(WebRules.Refusal.init)
        rules = r
    }

    init?(_ answer: String) {
        guard let r = try? JSONDecoder().decode(Self.self, from: Data(answer.utf8)) else { return nil }
        self = r
    }
}

/// What control.py says, a line at a time, to the app that listens while a command runs.
struct GuardianEvent: Decodable {
    /// It has started listening: the command may start.
    let isReady: Bool
    /// The question is taken back: the command that waited for the answer has gone.
    let isExpired: Bool
    /// The site it asks about, or takes the question back for.
    let host: String?
    let level: Site.Level?
    let method, path: String
    /// The full name of the site, when a page of the agent's browser asks.
    let page: String?

    private enum Name: String, CodingKey { case ready, host, expired, level, method, path, page }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Name.self)
        isReady = c.contains(.ready)
        isExpired = c.contains(.expired)
        host = try? c.decode(String.self, forKey: c.contains(.host) ? .host : .expired)
        level = (try? c.decode(String.self, forKey: .level)).flatMap(Site.Level.init)
        method = (try? c.decode(String.self, forKey: .method)) ?? ""
        path = (try? c.decode(String.self, forKey: .path)) ?? ""
        page = try? c.decode(String.self, forKey: .page)
    }

    init?(_ line: String) {
        guard let e = try? JSONDecoder().decode(Self.self, from: Data(line.utf8)) else { return nil }
        self = e
    }
}
