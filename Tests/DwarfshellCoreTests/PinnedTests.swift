import CoreGraphics
import DwarfshellCore
import Testing

@Suite struct PinnedTests {
    @Test func everyCenterIsInItsOwnSlot() {
        let l = PinnedLayout(width: 250)
        for i in 0..<9 { #expect(l.slot(at: l.center(i), count: 9) == i) }
        // Outside, or on the button for a new project, counts as the nearest.
        #expect(l.slot(at: CGPoint(x: -50, y: -50), count: 9) == 0)
        #expect(l.slot(at: CGPoint(x: 900, y: 900), count: 9) == 8)
        #expect(l.slot(at: l.center(5), count: 5) == 4)
        #expect(l.slot(at: .zero, count: 0) == 0)
    }

    @Test func movingKeepsTheOthersInOrder() {
        var a = ["a", "b", "c", "d"]
        a.move("a", to: 2); #expect(a == ["b", "c", "a", "d"])
        a.move("d", to: 0); #expect(a == ["d", "b", "c", "a"])
        a.move("x", to: 0); a.move("a", to: 9); #expect(a == ["d", "b", "c", "a"])
    }

    @Test func placingAddsOrMoves() {
        var a: [String] = []
        a.place("a", at: 3); #expect(a == ["a"])
        a.place("b", at: 0); a.place("c", at: 1); #expect(a == ["b", "c", "a"])
        a.place("b", at: 9); a.place("c", at: -1); #expect(a == ["c", "a", "b"])
    }
}
