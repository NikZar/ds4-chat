import AppKit
import DwarfshellCore
import DS4Link
import SwiftUI

/// A whole reply as one text, so that a selection can go from a paragraph to a
/// list, a table or some code. SwiftUI selects only inside a single Text.
struct MarkdownView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> ReplyTextView { ReplyTextView() }
    func updateNSView(_ v: ReplyTextView, context: Context) { v.show(text) }

    func sizeThatFits(_ p: ProposedViewSize, nsView: ReplyTextView, context: Context) -> CGSize? {
        nsView.show(text)
        guard let w = p.width, w.isFinite, w > 0 else { return CGSize(width: 400, height: nsView.height(for: 400)) }
        return CGSize(width: w, height: nsView.height(for: w))
    }
}

final class ReplyTextView: NSTextView, NSTextViewDelegate {
    private struct Piece { let block: MarkdownBlock; let isLast: Bool; let length: Int; let code: CodeBlock? }
    private var text: String?
    private var pieces: [Piece] = []
    private var heights: [CGFloat: CGFloat] = [:]
    private var buttons: [NSButton] = []

    init() {
        // The older layout is the one that can draw tables and boxes.
        let storage = NSTextStorage(), manager = NSLayoutManager(), box = NSTextContainer(size: NSSize(width: 400, height: ReplyStyle.endless))
        storage.addLayoutManager(manager)
        manager.addTextContainer(box)
        box.lineFragmentPadding = 0
        super.init(frame: .zero, textContainer: box)
        // While it grows, its new lines must not be drawn over what is below.
        clipsToBounds = true
        // Owned by the storage alone: the view must keep the storage.
        owned = storage
        isEditable = false; isSelectable = true; drawsBackground = false
        textContainerInset = .zero
        isVerticallyResizable = false; isHorizontallyResizable = false
        // The width comes from SwiftUI, also to measure: do not follow the frame.
        box.widthTracksTextView = false; box.heightTracksTextView = false
        box.size = NSSize(width: 400, height: ReplyStyle.endless)
        linkTextAttributes = [.foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        delegate = self
    }
    private var owned: NSTextStorage?
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override init(frame: NSRect, textContainer: NSTextContainer?) { super.init(frame: frame, textContainer: textContainer) }

    /// While a reply arrives only its end changes: what is before keeps its
    /// layout, and the selection too.
    func show(_ new: String) {
        guard new != text, let storage = textStorage else { return }
        text = new
        let blocks = MarkdownBlock.parse(new)
        var same = 0, start = 0
        while same < min(blocks.count, pieces.count), pieces[same].block == blocks[same], pieces[same].isLast == (same == blocks.count - 1) {
            start += pieces[same].length; same += 1
        }
        guard same < max(blocks.count, pieces.count) else { return }
        let tail = NSMutableAttributedString()
        pieces.removeSubrange(same...)
        for i in same..<blocks.count {
            let last = i == blocks.count - 1, (s, code) = ReplyStyle.text(blocks[i])
            if !last { s.append(NSAttributedString(string: "\n", attributes: s.length > 0 ? s.attributes(at: s.length - 1, effectiveRange: nil) : [:])) }
            if !last { s.append(ReplyStyle.space(after: blocks[i])) }
            pieces.append(Piece(block: blocks[i], isLast: last, length: s.length, code: code))
            tail.append(s)
        }
        storage.replaceCharacters(in: NSRange(location: start, length: storage.length - start), with: tail)
        heights = [:]
        needsLayout = true
    }

    func height(for width: CGFloat) -> CGFloat {
        if let h = heights[width] { return h }
        guard let box = textContainer, let manager = layoutManager else { return 0 }
        if box.size.width != width { box.size = NSSize(width: width, height: ReplyStyle.endless) }
        manager.ensureLayout(for: box)
        let h = ceil(manager.usedRect(for: box).maxY)
        heights[width] = h
        return h
    }

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        if let box = textContainer, s.width > 0, box.size.width != s.width { box.size = NSSize(width: s.width, height: ReplyStyle.endless) }
        needsLayout = true
    }

    /// One "Copy" for each block of code, over its top right corner.
    override func layout() {
        super.layout()
        guard let manager = layoutManager, let box = textContainer else { return }
        var at = 0, n = 0
        for p in pieces {
            defer { at += p.length }
            guard let code = p.code else { continue }
            if n == buttons.count {
                let b = NSButton(title: String(localized: "Copy"), target: self, action: #selector(copyCode))
                b.isBordered = false; b.font = .preferredFont(forTextStyle: .caption1); b.contentTintColor = .secondaryLabelColor
                addSubview(b); buttons.append(b)
            }
            let b = buttons[n]; b.tag = n; n += 1
            manager.ensureLayout(for: box)
            let glyph = manager.glyphIndexForCharacter(at: at), r = manager.boundsRect(for: code, at: glyph, effectiveRange: nil)
            b.sizeToFit()
            b.setFrameOrigin(NSPoint(x: r.maxX - b.frame.width - 8, y: r.minY + 6))
        }
        while buttons.count > n { buttons.removeLast().removeFromSuperview() }
    }

    @objc private func copyCode(_ b: NSButton) {
        let all = pieces.compactMap { p in if case .code(_, let s) = p.block { s } else { nil } }
        if all.indices.contains(b.tag) { DwarfshellMac.copy(all[b.tag]) }
    }

    /// The model writes the links: open only what a link card would, and the text already shows where it leads.
    func textView(_: NSTextView, clickedOnLink link: Any, at _: Int) -> Bool {
        guard let u = link as? URL, ReplyPart.address(u.absoluteString, local: false) != nil else { return true }
        NSWorkspace.shared.open(u)
        return true
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string else { return super.writeSelection(to: board, type: type) }
        return board.setString(selectedPlainText, forType: .string)
    }

    /// The cells of a row stay on one line, as a spreadsheet wants them.
    var selectedPlainText: String {
        guard let storage = textStorage else { return "" }
        return selectedRanges.map(\.rangeValue).map { range in
            let part = NSMutableString(string: (storage.string as NSString).substring(with: range))
            for i in stride(from: part.length - 1, through: 0, by: -1) where part.character(at: i) == 10 {
                let style = storage.attribute(.paragraphStyle, at: range.location + i, effectiveRange: nil) as? NSParagraphStyle
                if let cell = style?.textBlocks.last as? NSTextTableBlock, cell.startingColumn < cell.table.numberOfColumns - 1 {
                    part.replaceCharacters(in: NSRange(location: i, length: 1), with: "\t")
                }
            }
            return part as String
        }.joined(separator: "\n")
    }
}

/// A box for several paragraphs. Only the cells of a table hold them together,
/// so each box is a table with one cell.
class BoxBlock: NSTextTableBlock {
    convenience init(_: Void = ()) {
        let t = NSTextTable()
        t.numberOfColumns = 1
        self.init(table: t, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
    }
}

/// The box around some code, with its language on top.
final class CodeBlock: BoxBlock {
    private var language = ""

    convenience init(language: String) {
        self.init(())
        self.language = language
        for e in [NSRectEdge.minX, .maxX, .maxY] { setWidth(10, type: .absoluteValueType, for: .padding, edge: e) }
        setWidth(30, type: .absoluteValueType, for: .padding, edge: .minY)
    }

    override func drawBackground(withFrame f: NSRect, in _: NSView?, characterRange _: NSRange, layoutManager _: NSLayoutManager) {
        let shape = NSBezierPath(roundedRect: f.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.labelColor.withAlphaComponent(0.04).setFill(); shape.fill()
        NSColor.separatorColor.setStroke(); shape.stroke()
        (language as NSString).draw(at: NSPoint(x: f.minX + 10, y: f.minY + 7),
                                    withAttributes: [.font: NSFont.preferredFont(forTextStyle: .caption1), .foregroundColor: NSColor.secondaryLabelColor])
    }
}

/// The line beside a quote, or a line across the reply.
final class LineBlock: BoxBlock {
    private var across = false

    convenience init(across: Bool) {
        self.init(())
        self.across = across
        if !across { setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX) }
    }

    override func drawBackground(withFrame f: NSRect, in _: NSView?, characterRange _: NSRange, layoutManager _: NSLayoutManager) {
        NSColor.separatorColor.setFill()
        (across ? NSRect(x: f.minX, y: f.midY, width: f.width, height: 1) : NSRect(x: f.minX, y: f.minY, width: 2, height: f.height)).fill()
    }
}

@MainActor enum ReplyStyle {
    nonisolated static let endless: CGFloat = 1e7
    /// Between one block and the next.
    nonisolated static let gap: CGFloat = 9
    private static var body: NSFont { .preferredFont(forTextStyle: .body) }

    static func text(_ block: MarkdownBlock) -> (NSMutableAttributedString, CodeBlock?) {
        switch block {
        case .paragraph(let s): return (lines(inline(s)), nil)
        case .heading(let n, let s):
            let f: NSFont = .preferredFont(forTextStyle: n == 1 ? .title2 : n == 2 ? .title3 : .headline)
            return (lines(inline(s, NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask))), nil)
        case .item(let marker, let indent, let s):
            let left = CGFloat(indent) * 18, p = NSMutableParagraphStyle()
            let mark = NSAttributedString(string: marker + "\t", attributes: [.font: body, .foregroundColor: NSColor.secondaryLabelColor])
            // The text starts after the marker, on every line.
            let stop = left + ceil((marker as NSString).size(withAttributes: [.font: body]).width) + 7
            p.firstLineHeadIndent = left; p.headIndent = stop
            p.tabStops = [NSTextTab(textAlignment: .left, location: stop)]
            let t = NSMutableAttributedString(attributedString: mark)
            t.append(inline(s))
            return (lines(t, p), nil)
        case .quote(let s):
            let p = NSMutableParagraphStyle(), t = inline(s)
            p.textBlocks = [LineBlock(across: false)]
            t.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: NSRange(location: 0, length: t.length))
            t.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: t.length))
            return (t, nil)
        case .code(let language, let s):
            let p = NSMutableParagraphStyle(), box = CodeBlock(language: language.isEmpty ? String(localized: "Code") : language)
            p.textBlocks = [box]
            let f = NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
            return (NSMutableAttributedString(string: s.isEmpty ? " " : s, attributes: [.font: f, .foregroundColor: NSColor.labelColor, .paragraphStyle: p]), box)
        case .table(let rows): return (table(rows), nil)
        case .rule:
            let p = NSMutableParagraphStyle()
            p.textBlocks = [LineBlock(across: true)]
            return (NSMutableAttributedString(string: " ", attributes: [.font: NSFont.systemFont(ofSize: 9), .paragraphStyle: p]), nil)
        }
    }

    /// Two boxes in a row need a line between them: with margins instead,
    /// macOS lays them out differently from one time to the next.
    static func space(after block: MarkdownBlock) -> NSAttributedString {
        switch block {
        case .paragraph, .heading, .item: return NSAttributedString()
        case .quote, .code, .table, .rule:
            let p = NSMutableParagraphStyle()
            p.minimumLineHeight = gap; p.maximumLineHeight = gap
            return NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6), .paragraphStyle: p])
        }
    }

    private static func table(_ rows: [[String]]) -> NSMutableAttributedString {
        let t = NSTextTable(), out = NSMutableAttributedString()
        t.numberOfColumns = max(1, rows.map(\.count).max() ?? 1)
        // Wide columns get more room, but none takes it all.
        let plain = { (s: String) in (s as NSString).size(withAttributes: [.font: body]).width + 18 }
        let widths = (0..<t.numberOfColumns).map { c in min(420, max(50, rows.map { c < $0.count ? plain($0[c]) : 0 }.max() ?? 0)) }
        let whole = widths.reduce(0, +)
        for (r, row) in rows.enumerated() {
            for c in 0..<t.numberOfColumns {
                let cell = NSTextTableBlock(table: t, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
                cell.setWidth(3, type: .absoluteValueType, for: .padding, edge: .minY)
                cell.setWidth(3, type: .absoluteValueType, for: .padding, edge: .maxY)
                cell.setWidth(c == t.numberOfColumns - 1 ? 0 : 18, type: .absoluteValueType, for: .padding, edge: .maxX)
                if r == 0 {
                    cell.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
                    cell.setBorderColor(.separatorColor)
                }
                cell.setContentWidth(widths[c] / whole * 100, type: .percentageValueType)
                let p = NSMutableParagraphStyle()
                p.textBlocks = [cell]
                let s = inline(c < row.count ? row[c] : "", r == 0 ? NSFontManager.shared.convert(body, toHaveTrait: .boldFontMask) : body)
                // Every cell is a paragraph. The last one ends with the block.
                if r < rows.count - 1 || c < t.numberOfColumns - 1 { s.append(NSAttributedString(string: "\n", attributes: [.font: body])) }
                else if s.length == 0 { s.append(NSAttributedString(string: " ", attributes: [.font: body])) }
                s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
                out.append(s)
            }
        }
        return out
    }

    /// The space comes after the last line, not between the lines of a block.
    private static func lines(_ s: NSMutableAttributedString, _ style: NSMutableParagraphStyle = NSMutableParagraphStyle()) -> NSMutableAttributedString {
        s.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: s.length))
        let end = style.mutableCopy() as! NSMutableParagraphStyle
        end.paragraphSpacing = gap
        let last = (s.string as NSString).range(of: "\n", options: .backwards)
        let from = last.location == NSNotFound ? 0 : last.location + 1
        s.addAttribute(.paragraphStyle, value: end, range: NSRange(location: from, length: s.length - from))
        return s
    }

    private static func inline(_ s: String, _ font: NSFont? = nil) -> NSMutableAttributedString {
        let font = font ?? body, out = NSMutableAttributedString()
        let o = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let parsed = (try? AttributedString(markdown: s, options: o)) ?? AttributedString(s)
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            var f = font
            if intent.contains(.code) { f = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular) }
            if intent.contains(.stronglyEmphasized) { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
            if intent.contains(.emphasized) { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
            var a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: NSColor.labelColor]
            if intent.contains(.strikethrough) { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            var words = String(parsed[run.range].characters)
            if let u = run.link {
                let w = ReplyPart.written(words, to: u)
                words = w.shown
                if let o = w.opens { a[.link] = o }
            }
            out.append(NSAttributedString(string: words, attributes: a))
        }
        return out
    }
}
