import AppKit
import SwiftUI

/// The standard window with the version, and the credits from CREDITS.md.
@MainActor
enum About {
    static func show() {
        // The version alone: CFBundleVersion repeats it.
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: ""])
        NSApp.activate()
    }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    private static var credits: NSAttributedString {
        let out = NSMutableAttributedString()
        for line in CreditLine.all {
            let item = line.kind == .item
            let s = NSMutableAttributedString(item ? AttributedString("• ") + line.words : line.words)
            let all = NSRange(location: 0, length: s.length), style = NSMutableParagraphStyle()
            style.headIndent = item ? 9 : 0
            s.addAttributes([.font: line.kind == .heading ? NSFont.boldSystemFont(ofSize: 11) : .systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style], range: all)
            out.append(s)
            out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 11)]))
        }
        return out
    }
}

/// One line of CREDITS.md, the only place where the credits are written.
struct CreditLine {
    enum Kind { case heading, item, text }
    let kind: Kind, words: AttributedString

    init(_ line: Substring) {
        kind = line.hasPrefix("## ") ? .heading : line.hasPrefix("- ") ? .item : .text
        let words = String(line.dropFirst(kind == .heading ? 3 : kind == .item ? 2 : 0))
        self.words = (try? AttributedString(markdown: words)) ?? AttributedString(words)
    }

    static func read(_ text: String) -> [CreditLine] {
        // The first line is the title of the file.
        text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(2).map(CreditLine.init)
    }

    static var all: [CreditLine] {
        guard let file = Bundle.main.url(forResource: "CREDITS", withExtension: "md"), let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return read(text)
    }
}

/// A heading of the credits with its projects. The words before the first and after the last have none.
struct CreditGroup {
    var heading: AttributedString?
    var items: [AttributedString] = []

    static func groups(_ lines: [CreditLine]) -> [CreditGroup] {
        var out: [CreditGroup] = []
        for line in lines where !line.words.characters.isEmpty {
            switch line.kind {
            case .heading: out.append(CreditGroup(heading: line.words))
            case .item where !out.isEmpty: out[out.count - 1].items.append(line.words)
            case .item, .text: out.append(CreditGroup(items: [line.words]))
            }
        }
        return out
    }
}

/// The version, and the projects of others that Dwarfshell stands on.
struct InfoSettings: View {
    var groups = CreditGroup.groups(CreditLine.all)

    var body: some View {
        // The words with no heading are notes, all under the name of the app. In a `ForEach` where only the last section
        // had a note under it, the form gave the rows and the notes to the wrong sections.
        let titled = groups.filter { $0.heading != nil }, notes = groups.filter { $0.heading == nil }.flatMap(\.items)
        Form {
            Section {
                PageSummary(title: Text(verbatim: "Dwarfshell")) {
                    Image(nsImage: NSApp.applicationIconImage).resizable()
                } detail: {
                    HStack(spacing: 4) { Text("Version"); Text(verbatim: About.version) }
                        .font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled).accessibilityElement(children: .combine)
                } action: {
                    Link("Dwarfshell on GitHub", destination: URL(string: "https://github.com/NikZar/dwarfshell")!)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) { ForEach(notes.indices, id: \.self) { GroupNote(Text(notes[$0])) } }
            }
            ForEach(titled.indices, id: \.self) { i in
                Section { rows(titled[i]) } header: { heading(titled[i]) }
            }
        }
        .settingsForm()
    }

    private func heading(_ group: CreditGroup) -> Text { group.heading.map { Text($0) } ?? Text(verbatim: "") }

    private func rows(_ group: CreditGroup) -> some View {
        ForEach(group.items.indices, id: \.self) { Text(group.items[$0]).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
    }
}
