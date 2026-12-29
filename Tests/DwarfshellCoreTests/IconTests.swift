import CoreGraphics
import Foundation
import Testing
@testable import DwarfshellCore

struct IconTests {
    private func state(_ s: ServerController.State, _ a: ChatEngine.Activity = .idle, waiting: Bool = false, unread: Bool = false) -> IconState {
        IconState(server: s, activity: a, waiting: waiting, unread: unread)
    }

    @Test func fireFollowsTheEngine() {
        let ready = ServerController.State.ready(context: 1)
        for s in [ServerController.State.stopped, .stopping, .failed("x")] { #expect(state(s, .answering).fire == .off) }
        #expect(state(.starting).fire == .loading && state(ready).fire == .ready)
        for a in [ChatEngine.Activity.reading, .thinking, .answering, .compacting] { #expect(state(ready, a).fire == .inference) }
        for a in [ChatEngine.Activity.saving, .running, .restoring] { #expect(state(ready, a).fire == .command) }
        #expect(state(ready, .running, waiting: true).fire == .ready)
    }

    @Test func waitingComesBeforeUnread() {
        #expect(state(.stopped).light == .off && state(.stopped, unread: true).light == .unread)
        #expect(state(.stopped, waiting: true, unread: true).light == .waiting)
    }

    private func run(_ p: inout IconPose, _ s: IconState, _ seconds: Double) {
        for _ in 0..<Int(seconds * 12) { p.advance(to: s, by: 1.0 / 12) }
    }

    @Test func everyStateSettles() {
        var p = IconPose()
        for fire in [IconState.Fire.loading, .ready, .inference, .command, .off, .inference, .loading] {
            for light in [IconState.Light.off, .unread, .waiting, .unread] {
                let s = IconState(fire: fire, light: light)
                run(&p, s, 30)
                #expect(p.hasReached(s), "\(s)")
            }
        }
    }

    @Test func loadingNeverLooksReady() {
        var p = IconPose()
        run(&p, IconState(fire: .loading), 600)
        #expect(p.heat < 0.7)
        run(&p, IconState(fire: .ready), 2)
        #expect(p.heat == 1 && !p.moves)
    }

    /// The front of the monolith once came out with a hole along its border.
    @Test func monolithIsSolid() throws {
        for dark in [true, false] {
            let i = try #require(IconArt.image(IconPose(IconState(fire: .off)), dark: dark, pixels: 1024))
            let d = try #require(i.dataProvider?.data as Data?)
            for (x, y) in [(475, 300), (560, 770), (640, 700), (550, 262), (550, 500)] {
                let o = y * i.bytesPerRow + x * 4
                #expect(d[o] == 255 && d[o + 1] == 255 && d[o + 2] == 255, "\(x) \(y)")
            }
        }
    }
}
