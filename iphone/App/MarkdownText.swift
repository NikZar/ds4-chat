import DS4Link
import SwiftUI

/// The replies, with the same blocks as on the Mac.
struct MarkdownText: View {
    let text: String

    var body: some View {
        // Blocks have no identity but their place, and only grow at the end.
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, b in BlockView(block: b) }
        }
        .textSelection(.enabled)
    }
}

private struct BlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .paragraph(let s): Text(Self.inline(s))
        case .heading(let n, let s): Text(Self.inline(s)).font(n == 1 ? .title2.bold() : n == 2 ? .title3.bold() : .headline)
        case .item(let marker, let indent, let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text(verbatim: marker); Text(Self.inline(s)) }.padding(.leading, Double(indent) * 14)
        case .quote(let s): Text(Self.inline(s)).foregroundStyle(.secondary).padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) }
        case .code(_, let s): CodeText(text: s)
        case .table(let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        GridRow { ForEach(Array(r.enumerated()), id: \.offset) { _, c in Text(Self.inline(c)).fontWeight(i == 0 ? .semibold : .regular) } }
                    }
                }
                .font(.footnote)
            }
        case .rule: Divider()
        }
    }

    /// Links show their address when tapped only if they are of the web.
    private static func inline(_ s: String) -> AttributedString {
        var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        for r in a.runs where r.link != nil && !["http", "https"].contains(r.link?.scheme?.lowercased() ?? "") { a[r.range].link = nil }
        return a
    }
}
