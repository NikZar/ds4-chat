import AppKit
@testable import DwarfshellMac
import Testing

@MainActor struct ReplyTextTests {
    let reply = """
    ## Title
    A paragraph with **bold** text, long enough to need more than one line when the window is narrow.

    - First
    - Second

    ```sh
    npm install
    npm run build
    ```

    | A | B |
    |---|---|
    | 1 | 2 |

    > Quote

    ---

    End
    """

    @Test func oneSelectionCoversEveryKindOfBlock() {
        let v = ReplyTextView()
        v.show(reply); v.selectAll(nil)
        let s = v.selectedPlainText
        #expect(s.hasPrefix("Title\nA paragraph with bold text") && s.hasSuffix("End"))
        #expect(s.contains("•\tFirst\n•\tSecond\nnpm install\nnpm run build\n") && s.contains("A\tB\n1\t2\n") && s.contains("Quote"))
    }

    @Test func aGrowingReplyEndsLikeAWholeOne() {
        let whole = ReplyTextView(), growing = ReplyTextView()
        whole.show(reply)
        for n in stride(from: 1, through: reply.count, by: 7) { growing.show(String(reply.prefix(n))); _ = growing.height(for: 300) }
        growing.show(reply)
        #expect(growing.string == whole.string)
        #expect(growing.height(for: 300) == whole.height(for: 300) && whole.height(for: 300) > whole.height(for: 900))
    }

    @Test func growthKeepsTheSelection() {
        let v = ReplyTextView()
        v.show("First paragraph\n\nSecond")
        v.setSelectedRange(NSRange(location: 0, length: 5))
        v.show("First paragraph\n\nSecond one, longer\n\nThird")
        #expect(v.selectedPlainText == "First")
    }
}
