import Testing
@testable import DwarfshellCore

struct IdleTimerTests {
    private let start = SuspendingClock.now

    @Test func waitsForTheWholeTime() {
        var t = IdleTimer(limit: .seconds(60), now: start)
        let r1 = t.isOver(busy: false, now: start + .seconds(59))
        #expect(!r1)
        let r2 = t.isOver(busy: false, now: start + .seconds(60))
        #expect(r2)
        t.used(now: start + .seconds(60))
        let r3 = t.isOver(busy: false, now: start + .seconds(119))
        #expect(!r3)
        let r4 = t.isOver(busy: false, now: start + .seconds(120))
        #expect(r4)
    }

    @Test func workInProgressNeverEndsIt() {
        var t = IdleTimer(limit: .seconds(60), now: start)
        let r5 = t.isOver(busy: true, now: start + .seconds(500))
        #expect(!r5)
        let r6 = t.isOver(busy: false, now: start + .seconds(559))
        #expect(!r6)
        let r7 = t.isOver(busy: false, now: start + .seconds(560))
        #expect(r7)
    }

    @Test func withoutALimitItNeverEnds() {
        var t = IdleTimer(limit: nil, now: start)
        let r8 = t.isOver(busy: false, now: start + .seconds(1_000_000))
        #expect(!r8)
    }
}
