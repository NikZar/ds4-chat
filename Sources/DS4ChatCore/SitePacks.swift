import Foundation

/// Sites that go together, to add in one go and only to read. Chosen because
/// they are useful and answer to programs: not a promise that they are safe.
public enum SitePack: String, CaseIterable, Identifiable, Sendable, Codable {
    case programming, encyclopedias, travel, research, data, design
    public var id: Self { self }

    public var hosts: [String] {
        switch self {
        case .programming: ["github.com", "raw.githubusercontent.com", "release-assets.githubusercontent.com", "developer.mozilla.org", "docs.python.org", "nodejs.org", "docs.rs"]
        case .encyclopedias: ["wikipedia.org", "wikimedia.org", "wikidata.org", "wiktionary.org", "treccani.it"]
        case .travel: ["wikivoyage.org", "openstreetmap.org", "open-meteo.com", "viaggiaresicuri.it", "seat61.com"]
        case .research: ["arxiv.org", "ncbi.nlm.nih.gov", "doi.org", "crossref.org", "api.openalex.org", "semanticscholar.org"]
        case .data: ["europa.eu", "worldbank.org", "istat.it", "who.int", "ourworldindata.org"]
        case .design: ["w3.org", "fonts.google.com", "fonts.googleapis.com", "fonts.gstatic.com", "developer.apple.com", "m3.material.io", "nngroup.com", "a11yproject.com"]
        }
    }

    public func missing(from sites: [Site]) -> [String] { hosts.filter { h in !sites.contains { $0.host == h } } }

    /// What removing the pack takes away. A site that may also receive data was
    /// chosen on its own: it stays.
    public func removable(from sites: [Site]) -> [String] { hosts.filter { h in sites.contains { $0.host == h && $0.level == .read } } }
}

extension Workshop {
    /// Adds what is missing. The second value are the sites that a block keeps out.
    public func add(_ pack: SitePack, in project: String) async throws -> (WebRules, refused: [String]) {
        var rules = try await web(in: project), refused: [String] = []
        for h in pack.missing(from: rules.sites) {
            rules = try await add(h, in: project)
            if rules.refused != nil { refused.append(h) }
        }
        return (rules, refused)
    }

    public func remove(_ pack: SitePack, in project: String) async throws -> WebRules {
        for h in pack.removable(from: try await web(in: project).sites) { _ = try await setSite(h, nil, in: project) }
        return try await web(in: project)
    }
}
