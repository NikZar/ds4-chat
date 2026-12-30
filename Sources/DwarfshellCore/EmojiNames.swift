import Foundation

/// Finds emojis by name. macOS has the names in every language of the app; if it
/// ever keeps them elsewhere, the English ones of Unicode still work.
public struct EmojiNames: Sendable {
    private struct Entry: Sendable { let emoji: String, name: [String], other: [String], order: Int }
    private let all: [Entry]

    static let ofMacOS = URL(filePath: "/System/Library/PrivateFrameworks/CoreEmoji.framework/Resources")

    /// Reads files: not on the main thread. English is always understood too.
    public init(language: String) { self.init(language: language, folder: Self.ofMacOS) }

    init(language: String, folder: URL) {
        func read(_ l: String, _ file: String) -> [String: String] {
            (try? Data(contentsOf: folder.appending(path: "\(l).lproj/\(file).strings")))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: String] } ?? [:]
        }
        var unicode: [String: String] = [:]
        for v in UInt32(0x203C)...0x1FAFF {
            // The parts of flags and the colours of the skin are not emojis by themselves.
            guard let u = Unicode.Scalar(v), u.properties.isEmoji, !u.properties.isEmojiModifier, !(0x1F1E6...0x1F1FF).contains(v), let n = u.properties.name else { continue }
            unicode[u.properties.isEmojiPresentation ? String(u) : String(u) + "\u{FE0F}"] = n
        }
        let own = read(language, "AppleName"), english = language == "en" ? own : read("en", "AppleName")
        let names = own.isEmpty ? english.isEmpty ? unicode : english : own
        all = names.filter { $0.key.count == 1 && $0.key.first!.isEmoji }
            .sorted { $0.key.unicodeScalars.lexicographicallyPrecedes($1.key.unicodeScalars) }.enumerated()
            .map { Entry(emoji: $1.key, name: Self.words($1.value), other: Self.words((english[$1.key] ?? "") + " " + (unicode[$1.key] ?? "")), order: $0) }
    }

    /// The best first: those whose name is the word itself, then the shortest names.
    /// An emoji typed or pasted finds itself.
    public func find(_ text: String, most: Int = 96) -> [String] {
        if let e = text.last(where: \.isEmoji) { return [String(e)] }
        let wanted = Self.words(text)
        guard !wanted.isEmpty else { return [] }
        func score(_ names: [String]) -> Int? {
            var n = names.count
            for w in wanted {
                if names.contains(w) { continue }
                guard names.contains(where: { $0.hasPrefix(w) }) else { return nil }
                n += 10
            }
            return n
        }
        return all.compactMap { e in (score(e.name) ?? score(e.other).map { $0 + 100 }).map { (e, $0) } }
            .sorted { ($0.1, $0.0.order) < ($1.1, $1.0.order) }.prefix(most).map(\.0.emoji)
    }

    private static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension Character {
    /// Digits and # are emojis too, for Unicode, until something follows them.
    public var isEmoji: Bool {
        guard let first = unicodeScalars.first, first.properties.isEmoji else { return false }
        return first.properties.isEmojiPresentation || unicodeScalars.count > 1
    }
}
