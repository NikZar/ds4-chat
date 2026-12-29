import AppKit

/// The standard window with the version, and the credits from CREDITS.md.
@MainActor
enum About {
    static func show() {
        // The version alone: CFBundleVersion repeats it.
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: ""])
        NSApp.activate()
    }

    static var credits: NSAttributedString {
        let out = NSMutableAttributedString()
        guard let file = Bundle.main.url(forResource: "CREDITS", withExtension: "md"), let text = try? String(contentsOf: file, encoding: .utf8) else { return out }
        // The first line is the title of the file.
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(2) {
            let heading = line.hasPrefix("## "), item = line.hasPrefix("- ")
            let words = String(line.dropFirst(heading ? 3 : item ? 2 : 0))
            let s = NSMutableAttributedString((try? AttributedString(markdown: (item ? "• " : "") + words)) ?? AttributedString(words))
            let all = NSRange(location: 0, length: s.length), style = NSMutableParagraphStyle()
            style.headIndent = item ? 9 : 0
            s.addAttributes([.font: heading ? NSFont.boldSystemFont(ofSize: 11) : .systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style], range: all)
            out.append(s)
            out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 11)]))
        }
        return out
    }
}
